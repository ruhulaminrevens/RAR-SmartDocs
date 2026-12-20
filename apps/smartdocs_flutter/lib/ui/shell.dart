import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'widgets/document_search.dart';

import '../cloud/cloud_account.dart';
import '../data/local_vault.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import 'screens/command_center.dart';
import 'screens/members.dart';
import 'screens/review.dart';
import 'screens/setup.dart';
import 'screens/vault.dart';
import 'widgets/common.dart';

enum AppSection { commandCenter, review, vault, setup, members, audit }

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
  _NavEntry(AppSection.setup, 'Sources & storage', Icons.devices_outlined),
  _NavEntry(AppSection.members, 'Members', Icons.group_outlined),
  _NavEntry(AppSection.audit, 'Audit log', Icons.verified_user_outlined),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.live, required this.demo, required this.cloud, this.startInDemo = false});

  final DocumentRepository live;
  final DocumentRepository demo;
  final CloudAccount cloud;
  final bool startInDemo;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppSection _section = AppSection.commandCenter;
  late bool _demoMode = widget.startInDemo;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  String? _target;
  int _navigation = 0;
  bool _searchOpen = false;

  void _setDemo(bool value) {
    final live = widget.live;
    if (live is LiveRepository) live.allowDrops = !value;
    setState(() {
      _demoMode = value;
      _target = null;
      _section = AppSection.commandCenter;
    });
  }

  Future<void> _search() async {
    if (_searchOpen || ModalRoute.of(context)?.isCurrent != true) return;
    _searchOpen = true;
    try {
      final hit = await showDialog<DocumentHit>(
        context: context, builder: (_) => DocumentSearch(repository: _repo));
      if (mounted && hit != null) _open(hit.id, hit.review);
    } finally {
      _searchOpen = false;
    }
  }

  void _open(String id, bool review) {
    _go(review ? AppSection.review : AppSection.vault, target: id.isEmpty ? null : id);
  }

  DocumentRepository get _repo => _demoMode ? widget.demo : widget.live;

  @override
  void initState() {
    super.initState();
    final live = widget.live;
    if (live is LiveRepository) live.allowDrops = !_demoMode;
    widget.live.notice.addListener(_onNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final m = await widget.cloud.start();
      if (m == null) return;
      _toast(m);
      if (mounted && widget.cloud.hasPendingInvite) setState(() => _section = AppSection.members);
    });
  }

  @override
  void dispose() {
    widget.live.notice.removeListener(_onNotice);
    super.dispose();
  }

  void _onNotice() {
    final m = widget.live.notice.value;
    if (m != null) _toast(m);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.panelRaised,
        duration: const Duration(seconds: 6),
      ));
  }

  Future<void> _run(Future<String?> Function() action) async {
    try {
      final m = await action();
      if (m != null) _toast(m);
    } catch (e) {
      _toast('কাজটা হয়নি: $e');
    }
  }

  void _go(AppSection section, {String? target}) {
    if (_demoMode && (section == AppSection.members || section == AppSection.audit)) {
      _setDemo(false);
    }
    setState(() {
      _target = target;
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
    final key = ValueKey('$_demoMode-$_section-$_navigation');
    return switch (_section) {
      AppSection.commandCenter => CommandCenterScreen(
          key: key,
          repository: repo,
          onOpenReview: () => _go(AppSection.review),
          onOpenVault: () => _go(AppSection.vault),
          onDocument: _open,
          onSetup: () => _go(AppSection.setup),
          run: _run,
        ),
      AppSection.review => ReviewScreen(key: key, target: _target, repository: repo, run: _run),
      AppSection.vault => VaultScreen(key: key, target: _target, repository: repo, run: _run),
      AppSection.setup => SetupScreen(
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
      listenable: Listenable.merge([widget.live, widget.demo]),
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
        backgroundColor: AppColors.background,
        drawer: wide ? null : Drawer(backgroundColor: AppColors.panel, child: SafeArea(child: sidebar)),
        body: AppBackground(
          child: SafeArea(
            child: Column(
              children: [
                _TopBar(
                  repository: repo,
                  demo: _demoMode,
                  onDemo: _setDemo,
                  compact: constraints.maxWidth < 760,
                  full: constraints.maxWidth >= 1280,
                  onMenu: wide ? null : () => _scaffoldKey.currentState?.openDrawer(),
                  onWorkspace: () => _go(AppSection.setup),
                  onSearch: _search,
                ),
                if (repo.busyMessage != null) _BusyBar(message: repo.busyMessage!),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) SizedBox(width: 232, child: sidebar),
                      Expanded(child: _content()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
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
    required this.onWorkspace,
    required this.onSearch,
  });

  final DocumentRepository repository;
  final bool demo;
  final void Function(bool) onDemo;
  final bool compact;
  final bool full;
  final VoidCallback? onMenu;
  final VoidCallback onWorkspace;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final ws = repository.workspace;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 24, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xB8060A14),
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          if (onMenu != null) ...[
            IconButton(
              tooltip: 'Open menu',
              onPressed: onMenu,
              icon: const Icon(Icons.menu_rounded, color: AppColors.text),
            ),
            const SizedBox(width: 4),
          ],
          _Brand(compact: compact),
          SizedBox(width: compact ? 8 : 20),
          if (full) ...[
            _WorkspaceButton(
              name: ws.name,
              detail: '${ws.kind == 'personal' ? 'Personal' : 'Company'} · ${demo ? 'Demo' : 'Local vault'}',
              onTap: onWorkspace,
            ),
            const SizedBox(width: 14),
          ],
          Expanded(child: compact ? Align(alignment: Alignment.centerRight,
            child: IconButton(tooltip: 'Search documents', icon: const Icon(Icons.search_rounded), onPressed: onSearch))
              : _SearchField(onTap: onSearch)),
          const SizedBox(width: 10),
          _ModeSwitch(demo: demo, onChanged: onDemo, compact: compact),
          if (full) ...[
            const SizedBox(width: 10),
            _SyncPill(storage: repository.storage(), sample: repository.isSample),
          ],
          if (!compact) ...[
            const SizedBox(width: 10),
            IconButton(tooltip: 'Workspace settings', onPressed: onWorkspace,
              icon: _Avatar(initials: _initials(ws.name), label: ws.name)),
          ],
        ],
      ),
    );
  }
}

String _initials(String name) {
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty && RegExp(r'[A-Za-z\u0980-\u09FF]').hasMatch(w[0])).toList();
  if (words.isEmpty) return 'SD';
  final first = String.fromCharCode(words.first.runes.first);
  final second = words.length > 1 ? String.fromCharCode(words[1].runes.first) : '';
  return (first + second).toUpperCase();
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.demo, required this.onChanged, required this.compact});

  final bool demo;
  final void Function(bool) onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        backgroundColor: AppColors.wash,
        selectedBackgroundColor: const Color(0x386D35FF),
        foregroundColor: AppColors.muted,
        selectedForegroundColor: AppColors.text,
        side: const BorderSide(color: AppColors.line),
        minimumSize: const Size(44, 44),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      segments: [
        ButtonSegment(value: false, label: Text(compact ? 'Mine' : 'My vault')),
        const ButtonSegment(value: true, label: Text('Demo')),
      ],
      selected: {demo},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

class _BusyBar extends StatelessWidget {
  const _BusyBar({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        color: const Color(0x1A5DD8FF),
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFFCFF4FF))),
            const SizedBox(height: 6),
            const LinearProgressIndicator(minHeight: 2, color: AppColors.cyan, backgroundColor: Colors.transparent),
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
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.violetDeep, AppColors.cyan],
        ),
        boxShadow: const [BoxShadow(color: Color(0x736D35FF), blurRadius: 24)],
      ),
      child: const Icon(Icons.layers_rounded, color: Colors.white, size: 24),
    );
    if (compact) return Semantics(label: 'SmartDocs', child: mark);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('SmartDocs', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('RAR  /  VAULT', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _WorkspaceButton extends StatelessWidget {
  const _WorkspaceButton({required this.name, required this.detail, required this.onTap});

  final String name;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.wash,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0x2E8B6CFF), borderRadius: BorderRadius.circular(8)),
                child: Text(_initials(name).substring(0, 1), style: const TextStyle(fontFamily: AppFonts.display, fontWeight: FontWeight.w700, color: Color(0xFFC9BCFF))),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 150, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                  Text(detail, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ],
              ),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more_rounded, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.wash,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 44, padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            const Icon(Icons.search_rounded, color: AppColors.cyan),
            const SizedBox(width: 10),
            const Expanded(child: Text('Search documents', overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.muted))),
            Text('Ctrl K', style: monoStyle),
          ]),
        ),
      ),
    );
  }
}

class _SyncPill extends StatelessWidget {
  const _SyncPill({required this.storage, required this.sample});

  final StorageStatus storage;
  final bool sample;

  @override
  Widget build(BuildContext context) {
    final text = sample
        ? 'Sample workspace'
        : storage.connected
            ? (storage.waitingForCloud == 0 ? 'Drive · all verified' : 'Drive · ${storage.waitingForCloud} waiting')
            : (storage.configured ? 'Drive not connected' : 'Saved in this browser');
    final good = sample || (storage.connected && storage.waitingForCloud == 0);
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0x0F3DDC97),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x403DDC97)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (good) const LiveDot() else const Icon(Icons.cloud_queue_outlined, size: 16, color: AppColors.muted),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: good ? const Color(0xFFBFF5DC) : AppColors.muted, fontSize: 13)),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.initials, required this.label});

  final String initials;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Container(
        width: 42,
        height: 42,
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [AppColors.violetDeep, AppColors.cyan]),
        ),
        child: Container(
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AppColors.panel, shape: BoxShape.circle),
          child: Text(initials, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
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
      decoration: const BoxDecoration(
        color: Color(0x8C060A14),
        border: Border(right: BorderSide(color: AppColors.line)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 20),
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text('DOCUMENTS', style: t.labelSmall)),
          for (final e in _primaryNav)
            _NavTile(
              entry: e,
              selected: e.section == current,
              badge: e.section == AppSection.review && reviewCount > 0 ? '$reviewCount' : null,
              onTap: () => onSelect(e.section),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 18, 12, 8), child: Text('ADMINISTRATION', style: t.labelSmall)),
          for (final e in _manageNav)
            _NavTile(
              entry: e,
              selected: e.section == current,
              onTap: () => onSelect(e.section),
            ),
          const SizedBox(height: 18),
          _StorageMeter(storage: storage),
        ],
      ),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: selected
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: const LinearGradient(colors: [Color(0x386D35FF), Color(0x0F5DD8FF)]),
                      border: Border.all(color: const Color(0x598B6CFF)),
                    )
                  : null,
              child: Row(
                children: [
                  Icon(entry.icon, size: 19, color: selected ? AppColors.cyan : AppColors.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      entry.label,
                      style: TextStyle(
                        color: selected ? AppColors.text : AppColors.muted,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0x26F5B849), borderRadius: BorderRadius.circular(99)),
                      child: Text(badge!, style: monoStyle.copyWith(color: AppColors.amber, fontSize: 11)),
                    ),
                ],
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
        color: AppColors.wash,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_outlined, size: 16, color: AppColors.cyan),
              const SizedBox(width: 8),
              Expanded(child: Text(storage.provider, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
              Text('$pct%', style: monoStyle.copyWith(fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct / 100, minHeight: 6, color: AppColors.cyan,
              backgroundColor: AppColors.line,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            storage.connected || storage.inCloud > 0
                ? '${storage.inCloud} of ${storage.filesInVault} files আপনার নিজের Drive-এ যাচাই করা'
                : '${storage.filesInVault} files · ${formatSize(storage.bytesInVault)} · Drive এখনো যুক্ত হয়নি',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
