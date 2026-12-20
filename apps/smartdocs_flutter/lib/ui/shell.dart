import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import 'screens/command_center.dart';
import 'screens/review.dart';
import 'screens/vault.dart';
import 'widgets/common.dart';

enum AppSection { commandCenter, review, vault }

class _NavEntry {
  const _NavEntry(this.section, this.label, this.icon);

  final AppSection? section;
  final String label;
  final IconData icon;
}

const _primaryNav = [
  _NavEntry(AppSection.commandCenter, 'Command center', Icons.space_dashboard_outlined),
  _NavEntry(AppSection.review, 'Review queue', Icons.fact_check_outlined),
  _NavEntry(AppSection.vault, 'Vault', Icons.folder_copy_outlined),
];

const _manageNav = [
  _NavEntry(null, 'Devices & scanner', Icons.devices_outlined),
  _NavEntry(null, 'Storage', Icons.cloud_outlined),
  _NavEntry(null, 'Renewals', Icons.schedule_outlined),
  _NavEntry(null, 'Members', Icons.group_outlined),
  _NavEntry(null, 'Audit log', Icons.verified_user_outlined),
  _NavEntry(null, 'Settings', Icons.settings_outlined),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.repository});

  final DocumentRepository repository;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppSection _section = AppSection.commandCenter;
  final Set<String> _approved = <String>{};
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _go(AppSection section) {
    setState(() => _section = section);
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      Navigator.of(context).pop();
    }
  }

  void _comingSoon(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('$what — পরের ধাপে আসছে'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.panelRaised,
      ));
  }

  Widget _content() {
    final repo = widget.repository;
    return switch (_section) {
      AppSection.commandCenter => CommandCenterScreen(
          repository: repo,
          onOpenReview: () => _go(AppSection.review),
          onOpenVault: () => _go(AppSection.vault),
          onNotReady: _comingSoon,
        ),
      AppSection.review => ReviewScreen(
          repository: repo,
          approvedIds: _approved,
          onApprove: (id) => setState(() => _approved.add(id)),
          onNotReady: _comingSoon,
        ),
      AppSection.vault => VaultScreen(repository: repo, onNotReady: _comingSoon),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1024;
      final pendingReview = widget.repository.reviewQueue().length - _approved.length;
      final sidebar = _Sidebar(
        current: _section,
        reviewCount: pendingReview,
        onSelect: _go,
        onNotReady: _comingSoon,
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
                  repository: widget.repository,
                  compact: constraints.maxWidth < 760,
                  full: constraints.maxWidth >= 1280,
                  onMenu: wide ? null : () => _scaffoldKey.currentState?.openDrawer(),
                  onNotReady: _comingSoon,
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) SizedBox(width: 256, child: sidebar),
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
    required this.compact,
    required this.full,
    required this.onMenu,
    required this.onNotReady,
  });

  final DocumentRepository repository;
  final bool compact;
  final bool full;
  final VoidCallback? onMenu;
  final void Function(String) onNotReady;

  @override
  Widget build(BuildContext context) {
    final ws = repository.workspace;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24, vertical: 12),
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
            _WorkspaceButton(name: ws.name, detail: 'Company · ${ws.activeSeats} / ${ws.seatLimit} seats', onTap: () => onNotReady('Workspace switch')),
            const SizedBox(width: 14),
          ],
          Expanded(child: _SearchField(compact: compact)),
          if (full) ...[
            const SizedBox(width: 14),
            const _SyncPill(),
          ],
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => onNotReady('Notifications'),
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              side: const BorderSide(color: AppColors.line),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Badge(
              smallSize: 8,
              backgroundColor: AppColors.amber,
              child: Icon(Icons.notifications_none_rounded, color: AppColors.text),
            ),
          ),
          const SizedBox(width: 10),
          const _Avatar(initials: 'RA', label: 'Ruhul Amin, Owner'),
        ],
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
      child: const Icon(Icons.description_outlined, color: Colors.white, size: 20),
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
            Text('RAR · DOCUMENT VAULT', style: Theme.of(context).textTheme.labelSmall),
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
                child: const Text('N', style: TextStyle(fontFamily: AppFonts.display, fontWeight: FontWeight.w700, color: Color(0xFFC9BCFF))),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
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
  const _SearchField({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: TextField(
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          hintText: compact ? 'Search…' : 'Ask or search: "Trade license 2026", "BSTI মেয়াদ কবে"…',
          prefixIcon: const Icon(Icons.auto_awesome_outlined, color: AppColors.cyan, size: 18),
          suffixIcon: compact
              ? null
              : Padding(
                  padding: const EdgeInsets.all(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.lineStrong),
                    ),
                    child: Text('Ctrl K', style: monoStyle.copyWith(fontSize: 11)),
                  ),
                ),
          fillColor: AppColors.wash,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.cyan, width: 1.5),
          ),
        ),
      ),
    );
  }
}

class _SyncPill extends StatelessWidget {
  const _SyncPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0x0F3DDC97),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x403DDC97)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveDot(),
          SizedBox(width: 8),
          Text('Drive synced · 2 min ago', style: TextStyle(color: Color(0xFFBFF5DC), fontSize: 13)),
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
    required this.onSelect,
    required this.onNotReady,
  });

  final AppSection current;
  final int reviewCount;
  final void Function(AppSection) onSelect;
  final void Function(String) onNotReady;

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
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text('WORKSPACE', style: t.labelSmall)),
          for (final e in _primaryNav)
            _NavTile(
              entry: e,
              selected: e.section == current,
              badge: e.section == AppSection.review && reviewCount > 0 ? '$reviewCount' : null,
              onTap: () => onSelect(e.section!),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 18, 12, 8), child: Text('MANAGE', style: t.labelSmall)),
          for (final e in _manageNav) _NavTile(entry: e, selected: false, onTap: () => onNotReady(e.label)),
          const SizedBox(height: 18),
          const _StorageMeter(),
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
  const _StorageMeter();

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
              const Expanded(child: Text('Google Drive', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
              Text('38%', style: monoStyle.copyWith(fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: const SizedBox(
              height: 6,
              child: Row(
                children: [
                  Expanded(
                    flex: 38,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [AppColors.violetDeep, AppColors.cyan]),
                      ),
                    ),
                  ),
                  Expanded(flex: 62, child: ColoredBox(color: Color(0x1F94A3FF))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text('ফাইল থাকে আপনার নিজের Drive-এ · 5.7 of 15 GB', style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

