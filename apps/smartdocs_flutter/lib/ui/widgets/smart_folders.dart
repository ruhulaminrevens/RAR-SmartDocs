import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../domain/categories.dart';
import '../../theme/tokens.dart';
import 'motion.dart';

/// Saved views of the active vault. Never use OCR substrings as folder IDs.
enum SmartFolder {
  identity('Identity', Icons.badge_outlined, 0xFF3679FF,
    {'identity', 'nid', 'birth', 'marriage'}),
  travel('Travel', Icons.flight_takeoff_rounded, 0xFF049D90,
    {'passport', 'visa', 'ticket', 'travel'}),
  money('Finance', Icons.account_balance_wallet_outlined, 0xFFCA7126,
    {'bank', 'receipts', 'insurance', 'tin', 'tax'}),
  records('Records', Icons.folder_shared_outlined, 0xFF8060E6,
    {'deed', 'property', 'health', 'education', 'family',
     'letterhead', 'seal-signature'}),
  licenses('Licences', Icons.workspace_premium_outlined, 0xFF3679FF,
    {'trade-license','wholesale-license','import-license','factory-license',
     'fire-license','formulation-license','advertisement-license','other-licenses'}),
  business('Business', Icons.domain_outlined, 0xFF8060E6,
    {'bin','bida','rjsc','irc','bsti','trademark','membership',
     'letterhead','seal-signature'});

  const SmartFolder(this.label, this.icon, this.tint, this.codes);
  final String label;
  final IconData icon;
  final int tint;
  final Set<String> codes;

  bool containsKey(String key) => codes.contains(key.split('/').first);
  String types(DocumentRepository repo) => {
        for (final c in [...repo.categories, if (_showsAll(repo)) ...companyCategories])
          if (codes.contains(c.code)) c.en,
      }.join(' · ');

  static bool _showsAll(DocumentRepository repo) => repo is LiveRepository && repo.showsAll;

  /// The folders for what [repo] shows: Personal as the head of the companies
  /// needs both kinds.
  static List<SmartFolder> forRepository(DocumentRepository repo) =>
      _showsAll(repo) ? const [licenses, identity, travel, money, business, records] : forVault(repo.workspace);

  static List<SmartFolder> forVault(Workspace workspace) => [
    if (workspace.kind == 'company') licenses else identity,
    travel, money,
    if (workspace.kind == 'company') business else records,
  ];
}

class SmartFolders extends StatelessWidget {
  const SmartFolders({super.key, required this.repo, required this.onOpen, required this.onAll});
  final DocumentRepository repo;
  final ValueChanged<SmartFolder> onOpen;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final folders = SmartFolder.forRepository(repo);
    final counts = <SmartFolder,int>{};
    for (final f in repo.folders()) {
      // In the Head view a key starts with its vault: "@vault/category".
      final key = f.key.startsWith('@') ? f.key.split('/').skip(1).join('/') : f.key;
      if (key.isEmpty || key.contains('/')) continue;
      for (final group in folders) {
        if (group.containsKey(key)) counts[group] = (counts[group] ?? 0) + f.count;
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Smart folders', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
        TextButton.icon(onPressed: onAll, icon: const Icon(Icons.arrow_forward_rounded, size: 16),
          iconAlignment: IconAlignment.end, label: const Text('View all')),
      ]),
      const SizedBox(height: Space.xs),
      LayoutBuilder(builder: (context, c) {
        final large = MediaQuery.textScalerOf(context).scale(14) > 18;
        final columns = c.maxWidth >= 780 && !large ? (folders.length > 4 ? 3 : 4) : (c.maxWidth >= (large ? 430 : 280) ? 2 : 1);
        final width = (c.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final folder in folders)
            SizedBox(width: width, child: _FolderTile(
              folder: folder, count: counts[folder] ?? 0, wide: width >= 205 && !large,
              onTap: () => onOpen(folder), palette: p,
            )),
        ]);
      }),
    ]);
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({required this.folder, required this.count, required this.wide,
    required this.onTap, required this.palette});
  final SmartFolder folder;
  final int count;
  final bool wide;
  final VoidCallback onTap;
  final Palette palette;

  @override
  Widget build(BuildContext context) {
    final tint = Color(folder.tint);
    final t = Theme.of(context).textTheme;
    final glyph = SizedBox(width: 48, height: 42, child: Stack(children: [
      Positioned(left: 3, top: 0, child: Container(width: 22, height: 17,
        decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(5)))),
      Positioned(left: 3, right: 1, top: 5, bottom: 3, child: DecoratedBox(
        decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(6)))),
      Positioned(left: 7, top: 9, right: 5, height: 16, child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)))),
      Positioned(left: 1, right: 3, top: 12, bottom: 0, child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color.lerp(tint, Colors.white, .25)!, tint, Color.lerp(tint, Colors.black, .14)!]),
          boxShadow: [BoxShadow(color: tint.withAlpha(52), blurRadius: 9, offset: const Offset(0,4))],
        ),
        child: Icon(folder.icon, color: Colors.white, size: 19),
      )),
    ]));
    final copy = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(folder.label, style: t.titleMedium),
      Text(count == 1 ? '1 file' : '$count files', style: t.bodySmall),
    ]);
    final arrow = Icon(Icons.north_east_rounded, size: 16, color: palette.dim);
    return HoverLift(glow: tint, child: Material(
      color: palette.panel, clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.line)),
      child: InkWell(onTap: onTap, hoverColor: tint.withAlpha(20),
        child: Padding(padding: EdgeInsets.all(wide ? 20 : 14),
          child: wide
            ? Row(children: [glyph, const SizedBox(width: 14), Expanded(child: copy), arrow])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [glyph, arrow]),
                const SizedBox(height: 10), copy,
              ]),
        ),
      ),
    ));
  }
}
