import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../theme/tokens.dart';
import 'common.dart';
import 'pictures.dart';

/// The vault a document is in: its logo and name. Shown where documents of
/// several vaults stand together.
class SpaceTag extends StatelessWidget {
  const SpaceTag({super.key, required this.repository, required this.spaceId, required this.name});

  final LiveRepository repository;
  final String spaceId;
  final String name;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        SpaceLogo(repository: repository, space: VaultSpace(spaceId, name, ''), size: 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Palette.of(context).accent, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ]);
}

/// Personal and every company under it, with what each holds.
class CompaniesPanel extends StatelessWidget {
  const CompaniesPanel({super.key, required this.live, required this.onOpen});

  final LiveRepository live;

  /// Opens the vault page on one vault's documents.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final all = live.summaries();
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.account_tree_outlined, size: 20, color: p.accent),
          const SizedBox(width: 10),
          Expanded(child: Text('Personal & companies', style: t.titleLarge)),
          Text(all.length == 2 ? '1 company' : '${all.length - 1} companies', style: t.bodySmall),
        ]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
          final width = (c.maxWidth - 12 * (cols - 1)) / cols;
          return Wrap(spacing: 12, children: [
            for (final s in all)
              SizedBox(
                width: width,
                child: InkWell(
                  key: ValueKey('company-${s.space.id}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onOpen(s.space.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                    child: Row(children: [
                      SpaceLogo(repository: live, space: s.space, size: 38),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.space.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: s.filed == 1 ? '1 file' : '${s.filed} files'),
                              if (s.waiting > 0) TextSpan(text: ' · ${s.waiting} to review', style: TextStyle(color: p.amber)),
                              if (s.expiring > 0) TextSpan(text: ' · ${s.expiring} to renew', style: TextStyle(color: p.red)),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall,
                          ),
                        ]),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: p.dim),
                    ]),
                  ),
                ),
              ),
          ]);
        }),
      ]),
    );
  }
}
