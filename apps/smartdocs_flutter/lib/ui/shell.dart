import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'widgets/assistant_panel.dart';
import 'widgets/aurora.dart';
import 'widgets/common.dart';
import 'widgets/document_search.dart';
import 'widgets/motion.dart';
import 'widgets/pictures.dart';
import 'widgets/smart_folders.dart';
import 'widgets/whats_new.dart';

import '../cloud/cloud_account.dart';
import '../data/local_vault.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../domain/releases.dart';
import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import 'screens/command_center.dart';
import 'screens/members.dart';
import 'screens/review.dart';
import 'screens/setup.dart';
import 'screens/vault.dart';

enum AppSection { commandCenter, review, vault, setup, members, audit, settings }

class _NavEntry {
  const _NavEntry(this.section, this.label, this.icon);

  final AppSection section;
  final String label;
  final IconData icon;
}

const _primaryNav = [
  _NavEntry(AppSection.commandCenter, 'Command center', Icons.space_dashboard_outlined),
  _NavEntry(AppSection.review, 'Review queue', Icons.fact_check_outlined),
  _NavEntry(AppSection.vault, 'Vault', Icons.folder_copy_outlined),
];

const _manageNav = [
  _NavEntry(AppSection.setup, 'Sources & storage', Icons.cloud_outlined),
  _NavEntry(AppSection.members, 'Members', Icons.group_outlined),
  _NavEntry(AppSection.audit, 'Audit log', Icons.verified_user_outlined),
  _NavEntry(AppSection.settings, 'Settings', Icons.settings_outlined),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.live, required this.mode, required this.onTheme, required this.demo, required this.cloud, this.startInDemo = false});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onTheme;
  final LiveRepository live;
  final DocumentRepository demo;
  final CloudAccount cloud;
  final bool startInDemo;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppSection _section = AppSection.commandCenter;
  bool get _signedIn => widget.cloud.state == CloudState.signedIn;
  late bool _demoMode = widget.startInDemo && !_signedIn;
  String? _actor;
  late final StreamSubscription<void> _sessions;
  late final StreamSubscription<String> _updates;
  String? _pendingUpdateVersion;
  bool _updateDismissed = false;
  String _settingsTab = 'Profile';

  void _accountChanged() {
    if (!mounted || widget.live.busyMessage != null) return;
    final next = _signedIn ? widget.cloud.userId : null;
    if (next == _actor && !(_signedIn && _demoMode)) return;
    _actor = next;
    widget.live.activateAccount(next);
    _setDemo(false);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _settings(String tab) {
    _settingsTab = tab;
    _go(AppSection.settings);
  }

  void _accountMenu(String action) {
    if (action.startsWith('space/')) {
      // Stay on the same page, now showing the other company.
      widget.live.switchSpace(action.substring(6));
      _go(_section);
    } else if (action == 'Members') {
      _go(AppSection.members);
    } else if (action == 'Sign out') {
      _run(widget.cloud.signOut);
    } else if (action == 'Demo') {
      _setDemo(true);
    } else if (action == 'Settings') {
      _go(AppSection.settings);
    } else {
      _settings(action);
    }
  }

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  String? _target;
  SmartFolder? _collection;

  /// The vault folder to open first, such as one company's documents.
  String? _folder;
  int _navigation = 0;
  bool _searchOpen = false;

  void _setDemo(bool value) {
    if (value && (_signedIn || widget.live.busyMessage != null)) return;
    widget.live.allowDrops = !value;
    setState(() {
      _demoMode = value;
      _target = null;
      _collection = null;
      _folder = null;
      _section = AppSection.commandCenter;
    });
  }

  Future<void> _search() async {
    if (_searchOpen || ModalRoute.of(context)?.isCurrent != true) return;
    _searchOpen = true;
    try {
      final hit = await showGlideDialog<DocumentHit>(
        context: context, builder: (_) => DocumentSearch(repository: _repo));
      if (mounted && hit != null) _open(hit.id, hit.review);
    } finally {
      _searchOpen = false;
    }
  }

  bool _assistantOpen = false;

  /// The vault's assistant (lib/domain/assistant.dart): answers on this device from the open vault's lists.
  Future<void> _assistant() async {
    if (_assistantOpen || ModalRoute.of(context)?.isCurrent != true) return;
    _assistantOpen = true;
    try {
      final hit = await showGlideDialog<DocumentHit>(
        context: context, builder: (_) => AssistantPanel(repository: _repo));
      if (mounted && hit != null) _open(hit.id, hit.review);
    } finally {
      _assistantOpen = false;
    }
  }

  void _open(String id, bool review) {
    _go(review ? AppSection.review : AppSection.vault, target: id.isEmpty ? null : id);
  }

  DocumentRepository get _repo => _demoMode ? widget.demo : widget.live;

  void _maybeShowWhatsNew() {
    if (!mounted) return;
    final b = widget.live.bridge;
    final pending = b.readSetting('whats_new.pending') == '1';
    final seen = b.readSetting('whats_new.seen');
    final upgraded = seen != null && seen != currentAppVersion;
    final existingBeforeTracking = seen == null && !widget.live.isEmpty;
    if (pending || upgraded || existingBeforeTracking) {
      b.writeSetting('whats_new.seen', currentAppVersion);
      if (pending) b.writeSetting('whats_new.pending', '');
      unawaited(showWhatsNewDialog(context, highlightVersion: currentAppVersion));
    } else if (seen == null) {
      b.writeSetting('whats_new.seen', currentAppVersion);
    }
  }

  @override
  void initState() {
    super.initState();
    _actor = _signedIn ? widget.cloud.userId : null;
    widget.live.activateAccount(_actor);
    widget.live.allowDrops = !_demoMode;
    _sessions = widget.live.bridge.sessionChanges.listen((_) => widget.cloud.readBrowserSession());
    _updates = widget.live.bridge.updates.listen((version) {
      if (!mounted) return;
      setState(() {
        _pendingUpdateVersion = version;
        _updateDismissed = false;
      });
    });
    widget.cloud.addListener(_accountChanged);
    widget.live.addListener(_accountChanged);
    widget.live.notice.addListener(_onNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final m = await widget.cloud.start();
      if (m != null) {
        _toast(m);
        if (mounted && widget.cloud.hasPendingInvite) setState(() => _section = AppSection.members);
      }
      _maybeShowWhatsNew();
    });
  }

  @override
  void dispose() {
    _sessions.cancel();
    _updates.cancel();
    widget.cloud.removeListener(_accountChanged);
    widget.live.removeListener(_accountChanged);
    widget.live.notice.removeListener(_onNotice);
    _closeToast();
    super.dispose();
  }

  void _onNotice() {
    final m = widget.live.notice.value;
    if (m != null) _toast(m);
  }

  OverlayEntry? _toastEntry;
  Timer? _toastTimer;

  void _toast(String message) {
    if (!mounted) return;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final p = Palette.of(context);
    if (screenWidth >= 720) {
      // Wide screens: the notice sits at the top right, out of the way of the
      // page and its buttons.
      _closeToast();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final entry = OverlayEntry(
        builder: (_) => Positioned(
          top: 84,
          right: 24,
          width: 420,
          child: _CornerToast(key: const ValueKey('toast'), message: message, onClose: _closeToast),
        ),
      );
      _toastEntry = entry;
      Overlay.of(context).insert(entry);
      _toastTimer = Timer(const Duration(seconds: 6), _closeToast);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        showCloseIcon: true,
        closeIconColor: p.muted,
        dismissDirection: DismissDirection.horizontal,
        elevation: 6,
        backgroundColor: p.panelRaised,
        duration: const Duration(seconds: 6),
      ));
  }

  void _closeToast() {
    _toastTimer?.cancel();
    _toastTimer = null;
    _toastEntry?.remove();
    _toastEntry = null;
  }

  Future<void> _run(Future<String?> Function() action) async {
    try {
      final m = await action();
      if (m != null) _toast(m);
    } catch (e) {
      _toast('কাজটা হয়নি: $e');
    }
  }

  void _go(AppSection section, {String? target, SmartFolder? collection, String? folder}) {
    if (_demoMode && _manageNav.any((e) => e.section == section)) {
      _setDemo(false);
    }
    setState(() {
      _target = target;
      _collection = collection;
      _folder = folder;
      _section = section;
      _navigation++;
    });
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    }
  }

  Widget _content() {
    final repo = _repo;
    final key = ValueKey('$_actor-${widget.live.activeId}-$_demoMode-$_section-$_navigation');
    return switch (_section) {
      AppSection.commandCenter => CommandCenterScreen(
          key: key,
          repository: repo,
          onOpenReview: () => _go(AppSection.review),
          onOpenVault: () => _go(AppSection.vault, target: ''),
          onDocument: _open,
          onGroupDocument: (space, id) async {
            await widget.live.openCompany(space);
            if (mounted) _open(id, false);
          },
          onFolder: (folder) => _go(AppSection.vault, collection: folder),
          onCompany: (space) => _go(AppSection.vault, folder: '@$space'),
          onSetup: () => _settings('Workspace'),
          onStorage: () => _go(AppSection.setup),
          onBackup: () => _settings('Backup'),
          run: _run,
        ),
      AppSection.review => ReviewScreen(key: key, target: _target, repository: repo, run: _run),
      AppSection.vault => VaultScreen(key: key, target: _target, collection: _collection, folder: _folder, repository: repo, run: _run),
      AppSection.setup || AppSection.settings => SetupScreen(
          onTab: (tab) {
            if (_section == AppSection.settings) _settingsTab = tab;
          },
          preferences: _section == AppSection.settings,
          initialTab: _section == AppSection.settings ? _settingsTab : 'Storage',
          mode: widget.mode, onTheme: widget.onTheme,
          key: key,
          repository: repo,
          run: _run,
          cloud: widget.cloud,
          onOpenMembers: () => _go(AppSection.members),
        ),
      AppSection.members => MembersScreen(key: key, cloud: widget.cloud, repository: widget.live, run: _run),
      AppSection.audit => AuditScreen(key: key, cloud: widget.cloud, onOpenMembers: () => _go(AppSection.members)),
    };
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _search,
      },
      child: Focus(autofocus: true, child: ListenableBuilder(
      listenable: Listenable.merge([widget.live, widget.demo, widget.cloud]),
      builder: (context, _) => _build(context),
      )),
    );
  }

  Widget _build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1024;
      final repo = _repo;
      final sidebar = _Sidebar(
        current: _section,
        reviewCount: repo.waitingCount,
        storage: repo.storage(),
        onSelect: _go,
      );
      return Scaffold(
        key: _scaffoldKey,
        backgroundColor: Palette.of(context).background,
        drawer: wide ? null : Drawer(backgroundColor: Palette.of(context).panel, child: SafeArea(child: sidebar)),
        body: AuroraBackdrop(child: Material(type: MaterialType.transparency,
          child: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _TopBar(
                      repository: repo,
                      demo: _demoMode,
                      onDemo: _setDemo,
                      compact: constraints.maxWidth < 760,
                      full: constraints.maxWidth >= 1280,
                      onMenu: wide ? null : () => _scaffoldKey.currentState?.openDrawer(),
                      live: widget.live,
                      cloud: widget.cloud,
                      onAction: _accountMenu,
                      onSearch: _search,
                    ),
                    if (repo.busyMessage != null)
                      _BusyBar(
                        message: repo.busyMessage!,
                        progress: repo.busyProgress,
                        onCancel: repo.canCancelBusy ? repo.cancelBusy : null,
                      ),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (wide) SizedBox(width: 232, child: sidebar),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 420),
                              switchInCurve: kGlide,
                              transitionBuilder: sectionTransition,
                              // The old screen leaves at once; only the new one glides in,
                              // so two screens never overlap or share taps.
                              layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
                              child: _content(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (constraints.maxWidth < 760 && constraints.maxHeight > 450 &&
                        MediaQuery.viewInsetsOf(context).bottom == 0)
                      _Dock(section: _section, select: _go, reviewCount: repo.waitingCount,
                        menu: () => _scaffoldKey.currentState?.openDrawer()),
                  ],
                ),
                Positioned(
                  right: constraints.maxWidth < 760 ? 12 : 20,
                  bottom: (constraints.maxWidth < 760 && constraints.maxHeight > 450 ? 74 : 20) +
                      (_pendingUpdateVersion != null && !_updateDismissed ? 76 : 0),
                  child: FloatingActionButton.small(
                    heroTag: 'assistant',
                    tooltip: 'Assistant',
                    onPressed: _assistant,
                    child: const Icon(Icons.auto_awesome_rounded),
                  ),
                ),
                if (_pendingUpdateVersion != null && !_updateDismissed)
                  Positioned(
                    right: constraints.maxWidth < 760 ? 12 : 20,
                    left: constraints.maxWidth < 760 ? 12 : null,
                    bottom: constraints.maxWidth < 760 ? 74 : 20,
                    child: Align(
                      alignment: constraints.maxWidth < 760 ? Alignment.bottomCenter : Alignment.bottomRight,
                      child: UpdateAvailableBanner(
                        version: _pendingUpdateVersion!,
                        onReload: () => unawaited(widget.live.bridge.clearCacheAndReload()),
                        onDismiss: () => setState(() => _updateDismissed = true),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        )),
      );
    });
  }
}

class _Dock extends StatelessWidget {
  const _Dock({required this.section, required this.select, required this.reviewCount, required this.menu});
  final AppSection section;
  final ValueChanged<AppSection> select;
  final int reviewCount;
  final VoidCallback menu;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget item(String label, IconData icon, AppSection? dest) {
      final active = dest == null ? _manageNav.any((e) => e.section == section) : section == dest;
      final ink = active ? p.accent : p.dim;
      final glyph = Icon(icon, size: 21, color: ink);
      return Expanded(child: Semantics(selected: active, button: true, child: InkWell(
        onTap: dest == null ? menu : () => select(dest),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                gradient: active ? LinearGradient(colors: [p.accent.withAlpha(56), p.secondary.withAlpha(30)]) : null,
                borderRadius: BorderRadius.circular(14)),
              child: dest == AppSection.review && reviewCount > 0
                ? Badge(label: Text(reviewCount > 99 ? '99+' : '$reviewCount'), child: glyph)
                : glyph,
            ),
            Text(label, style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 11)),
          ]),
        ),
      )));
    }
    return Material(color: p.glass, child: DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.edge.last.withAlpha(90)))),
      child: Row(children: [
        item('Home', Icons.dashboard_rounded, AppSection.commandCenter),
        item('Review', Icons.fact_check_outlined, AppSection.review),
        item('Files', Icons.folder_copy_outlined, AppSection.vault),
        item('More', Icons.grid_view_rounded, null),
      ]),
    ));
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.repository,
    required this.demo,
    required this.onDemo,
    required this.compact,
    required this.full,
    required this.onMenu,
    required this.live, required this.cloud, required this.onAction,
    required this.onSearch,
  });

  final DocumentRepository repository;
  final bool demo;
  final void Function(bool) onDemo;
  final bool compact;
  final bool full;
  final VoidCallback? onMenu;
  final LiveRepository live;
  final CloudAccount cloud;
  final ValueChanged<String> onAction;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final signed = cloud.state == CloudState.signedIn;
    final name = live.displayName.isNotEmpty ? live.displayName : cloud.email?.split('@').first ?? 'My profile';
    final busy = live.busyMessage != null || cloud.busy;
    PopupMenuItem<String> action(IconData icon, String label, String value) => PopupMenuItem(
      value: value, child: Row(children: [
        Icon(icon,size:19),const SizedBox(width:12),
        Expanded(child: Text(label,maxLines:2,overflow:TextOverflow.ellipsis)),
      ]),
    );
    return Container(
      key: const ValueKey('workspace-header'),
      padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 20, vertical: compact ? 3 : 8),
      decoration: BoxDecoration(
        color: Palette.of(context).glass,
        border: Border(bottom: BorderSide(color: Palette.of(context).line)),
      ),
      foregroundDecoration: BoxDecoration(
        // A thin brand light line under the header.
        border: Border(bottom: BorderSide(color: Palette.of(context).accent.withAlpha(70), width: 0.5)),
      ),
      child: Row(
        children: [
          if (onMenu != null) ...[
            IconButton(
              tooltip: 'Open menu',
              onPressed: onMenu,
              icon: Icon(Icons.menu_rounded, color: Palette.of(context).text),
            ),
            const SizedBox(width: 4),
          ],
          if (!compact || MediaQuery.sizeOf(context).width >= 360)
            _Brand(compact: compact),
          SizedBox(width: compact ? 6 : (onMenu == null ? 76 : 20)),
          if (compact) ...[
            Expanded(child: demo
              ? Text('Demo', maxLines:1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)
              : _SpaceSwitcher(live: live, enabled: !busy, onAction: onAction, look: _SwitcherLook.phone)),
            IconButton(tooltip: 'Search documents', icon: const Icon(Icons.search_rounded), onPressed: onSearch),
          ] else Expanded(child: _SearchField(onTap: onSearch)),
          if (!compact) const SizedBox(width: 10),
          if (demo && compact)
            TextButton(onPressed: () => onDemo(false),child: const Text('Exit'))
          else if (demo)
            TextButton.icon(onPressed: () => onDemo(false), icon: const Icon(Icons.close_rounded), label: const Text('My vault'))
          else ...[
            if (!signed && !busy)
              TextButton(onPressed: () => onAction('Members'), child: const Text('Sign in')),
            if (!compact) ...[
              const SizedBox(width: 12),
              _SpaceSwitcher(live: live, enabled: !busy, onAction: onAction,
                look: full ? _SwitcherLook.full : _SwitcherLook.logo),
            ],
          ],
          if (!compact) const SizedBox(width: 6),
          PopupMenuButton<String>(
            enabled: !busy,
            tooltip: 'Account',
            position: PopupMenuPosition.under,
            constraints: const BoxConstraints(minWidth: 240,maxWidth: 300),
            onSelected: onAction,
            itemBuilder: (context) => [
              PopupMenuItem(value: 'Profile', height: 64, child: Row(children: [
                ProfileAvatar(name: name, repository: demo ? null : live, size: 40),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text(signed ? cloud.email ?? '' : 'Guest · this browser', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Palette.of(context).muted, fontSize: 12)),
                ])),
              ])),
              if (!demo) ...[
                const PopupMenuDivider(),
                action(Icons.badge_outlined, 'Profile & companies', 'Profile'),
                action(Icons.group_outlined, signed ? 'Members & teams' : 'Sign in & members', 'Members'),
                action(Icons.settings_outlined, 'Settings', 'Settings'),
                if (!signed && !live.storage().connected) action(Icons.visibility_outlined, 'Demo', 'Demo'),
                if (signed) ...[
                  const PopupMenuDivider(),
                  action(Icons.logout, 'Sign out', 'Sign out'),
                ],
              ],
            ],
            icon: ProfileAvatar(name: demo ? 'Demo' : name, repository: demo ? null : live),
          ),
        ],
      ),
    );
  }
}

class _BusyBar extends StatelessWidget {
  const _BusyBar({required this.message, this.progress, this.onCancel});

  final String message;
  final double? progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final pct = progress == null ? null : '${(progress!.clamp(0.0, 1.0) * 100).round()}%';
    return Semantics(
      liveRegion: true,
      child: Container(
        color: p.selection,
        padding: const EdgeInsets.fromLTRB(24, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.accent),
                  ),
                ),
                if (pct != null) ...[
                  const SizedBox(width: 8),
                  Text(pct, style: monoStyle(context).copyWith(fontSize: 12, color: p.accent, fontWeight: FontWeight.w600)),
                ],
                if (onCancel != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onCancel,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 30),
                      foregroundColor: p.amber,
                    ),
                    child: const Text('Cancel'),
                  ),
                ],
              ],
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Screen চালু থাকবে · থামলেও ফিরে এলে নিজে চলবে',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
              ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: progress?.clamp(0.0, 1.0),
              minHeight: 3,
              color: p.accent,
              backgroundColor: p.line,
            ),
          ],
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final mark = Container(
      width: compact ? 28 : 36,
      height: compact ? 28 : 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: AppGradients.brand,
        boxShadow: [BoxShadow(color: AppColors.action.withAlpha(110), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Icon(Icons.layers_rounded, color: Colors.white, size: compact ? 18 : 24),
    );
    if (compact) return Semantics(label: 'SmartDocs', child: mark);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 12),
        Flexible(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('SmartDocs', maxLines: 1, overflow: TextOverflow.fade, softWrap: false,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('RAR · AI VAULT', maxLines: 1, overflow: TextOverflow.fade, softWrap: false,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Palette.of(context).secondary)),
          ],
        )),
      ],
    );
  }
}

/// The open company in the header. Tapping it lists the others, to switch
/// right there without going through Settings.
class _SpaceSwitcher extends StatelessWidget {
  const _SpaceSwitcher({required this.live, required this.enabled, required this.onAction, required this.look});

  final LiveRepository live;
  final bool enabled;
  final ValueChanged<String> onAction;
  final _SwitcherLook look;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final spaces = live.spaces;
    // The first Personal vault shows every company's documents too.
    final head = spaces.where((s) => !s.team && s.kind == 'personal').firstOrNull?.id;
    final active = spaces.where((s) => s.id == live.activeId).firstOrNull ??
        VaultSpace(live.activeId, live.workspace.name, live.workspace.kind);
    PopupMenuItem<String> row(String value, Widget leading, String title, {String? note, bool here = false}) => PopupMenuItem(
          value: value,
          height: 52,
          child: Semantics(
            selected: here,
            child: Row(children: [
              SizedBox(width: 32, child: Center(child: leading)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: here ? p.accent : p.text)),
                  if (note != null) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12)),
                ]),
              ),
              if (here) Icon(Icons.check_circle_rounded, size: 20, color: p.accent),
            ]),
          ),
        );
    const chevron = Icon(Icons.expand_more_rounded, size: 18);
    final name = Text(active.name, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: look == _SwitcherLook.phone
            ? Theme.of(context).textTheme.titleMedium
            : const TextStyle(fontWeight: FontWeight.w600, fontSize: 13));
    return PopupMenuButton<String>(
      key: const ValueKey('space-switcher'),
      enabled: enabled,
      tooltip: 'Switch company',
      position: PopupMenuPosition.under,
      borderRadius: BorderRadius.circular(12),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 320),
      onSelected: onAction,
      itemBuilder: (_) => [
        for (final s in spaces)
          row('space/${s.id}', SpaceLogo(repository: live, space: s), s.name,
              note: s.id == head && spaces.where((w) => !w.team).length > 1 ? 'সব company-র file একসাথে' : s.detail, here: s.id == live.activeId),
        const PopupMenuDivider(),
        row('Workspace', Icon(Icons.add_business_outlined, size: 20, color: p.accent), 'Add or manage'),
      ],
      child: look == _SwitcherLook.phone
          ? Container(
              alignment: Alignment.centerLeft,
              constraints: const BoxConstraints(minHeight: 46),
              child: Row(children: [Flexible(child: name), const SizedBox(width: 2), chevron]),
            )
          : Container(
              padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
              decoration: BoxDecoration(color: p.glass, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.line)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SpaceLogo(repository: live, space: active),
                if (look == _SwitcherLook.full) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 150,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      name,
                      Text(live.showsAll ? 'All companies' : active.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12)),
                    ]),
                  ),
                ],
                const SizedBox(width: 6),
                chevron,
              ]),
            ),
    );
  }
}

/// How much room the header has for the switcher: name only on a phone, logo
/// only on a tablet, both on a wide screen.
enum _SwitcherLook { phone, logo, full }

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Material(
      color: p.wash,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.line)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 44, padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 20, color: p.accent),
            const SizedBox(width: 10),
            Expanded(child: Text('Search documents', overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Palette.of(context).muted))),
            if (MediaQuery.sizeOf(context).width > 1100)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: p.glass,
                  borderRadius: BorderRadius.circular(7), border: Border.all(color: p.line)),
                child: Text('Ctrl K', style: monoStyle(context)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.current,
    required this.reviewCount,
    required this.storage,
    required this.onSelect,

  });

  final AppSection current;
  final int reviewCount;
  final StorageStatus storage;
  final void Function(AppSection) onSelect;


  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: Palette.of(context).glass,
        border: Border(right: BorderSide(color: Palette.of(context).line)),
      ),
      child: Column(children: [
        if (MediaQuery.sizeOf(context).width < 1024)
          Padding(padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
            child: Row(children: [
              const Expanded(child: Align(alignment: Alignment.centerLeft, child: _Brand(compact: false))),
              IconButton(tooltip: 'Close menu', onPressed: () => Scaffold.of(context).closeDrawer(),
                icon: const Icon(Icons.close_rounded)),
            ])),
        Expanded(child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text('DOCUMENTS', style: t.labelSmall)),
          for (final e in _primaryNav)
            _NavTile(
              entry: e,
              selected: e.section == current,
              badge: e.section == AppSection.review && reviewCount > 0 ? '$reviewCount' : null,
              onTap: () => onSelect(e.section),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 18, 12, 8), child: Text('WORKSPACE', style: t.labelSmall)),
          for (final e in _manageNav)
            _NavTile(
              entry: e,
              selected: e.section == current,
              onTap: () => onSelect(e.section),
            ),
        ],
        )),
        if (MediaQuery.sizeOf(context).height > 370)
          Padding(padding: const EdgeInsets.all(14), child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onSelect(AppSection.setup),
            child: _StorageMeter(storage: storage),
          )),
      ]),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.entry, required this.selected, required this.onTap, this.badge});

  final _NavEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadii.control),
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.control),
                gradient: selected
                    ? LinearGradient(colors: [p.accent.withAlpha(p.light ? 34 : 60), p.secondary.withAlpha(p.light ? 10 : 18)])
                    : null,
                border: selected ? Border.all(color: p.accent.withAlpha(p.light ? 70 : 90)) : null,
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Icon(entry.icon, size: 19, color: selected ? p.accent : p.muted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        entry.label,
                        style: TextStyle(
                          color: selected ? p.text : p.muted,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                        decoration: BoxDecoration(color: p.amber.withAlpha(36), borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: p.amber.withAlpha(80))),
                        child: Text(badge!, style: monoStyle(context).copyWith(color: p.amber, fontSize: 11, fontWeight: FontWeight.w600)),
                      ),
                    if (selected) ...[
                      const SizedBox(width: 8),
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: p.secondary, shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: p.secondary.withAlpha(170), blurRadius: 8)])),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StorageMeter extends StatelessWidget {
  const _StorageMeter({required this.storage});

  final StorageStatus storage;

  int get pct => storage.filesInVault == 0 ? 0 : (storage.inCloud * 100 / storage.filesInVault).round();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Palette.of(context).accent.withAlpha(30), Palette.of(context).secondary.withAlpha(14)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.of(context).accent.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_outlined, size: 16, color: Palette.of(context).accent),
              const SizedBox(width: 8),
              Expanded(child: Text(storage.provider, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
              if (storage.filesInVault > 0)
                Text('$pct%', style: monoStyle(context).copyWith(fontSize: 11))
              else
                const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
          if (storage.filesInVault > 0) ...[
          const SizedBox(height: 10),
          GradientBar(value: pct / 100),
          ],
          const SizedBox(height: 10),
          Text(
            storage.connected || storage.inCloud > 0
                ? '${storage.inCloud}/${storage.filesInVault} files Drive-এ যাচাই করা'
                : '${storage.filesInVault} ${storage.filesInVault == 1 ? 'file' : 'files'} · ${formatSize(storage.bytesInVault)} · Drive off',
            style: TextStyle(color: Palette.of(context).muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}


/// A notice in the top-right corner on wide screens; slides in, can be
/// closed or swiped away, and goes by itself after a few seconds.
class _CornerToast extends StatelessWidget {
  const _CornerToast({super.key, required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(24 * (1 - t), 0), child: child),
      ),
      child: Dismissible(
        key: const ValueKey('toast-swipe'),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => onClose(),
        child: Material(
          color: p.panelRaised,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: p.lineStrong),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: p.text, fontSize: 14, fontFamilyFallback: AppFonts.fallback),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(Icons.close, size: 18, color: p.muted),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
