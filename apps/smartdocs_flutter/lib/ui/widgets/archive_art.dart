import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'common.dart';
import 'scanner.dart';

enum ArchiveScene { filed, reviewed }

class ArchiveEmpty extends StatelessWidget {
  const ArchiveEmpty(this.scene, this.title, this.detail, {super.key, this.action});
  final ArchiveScene scene;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Panel(child: Column(children: [
      Stack(alignment: Alignment.bottomRight, children: [
        const ScannerPreview(),
        if (scene == ArchiveScene.reviewed)
          Icon(Icons.check_circle_rounded, size: 34, color: Palette.of(context).green),
      ]),
      const SizedBox(height: Space.md),
      Text(title, textAlign: TextAlign.center, style: t.titleLarge),
      const SizedBox(height: Space.sm),
      Text(detail, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(
          color: Palette.of(context).muted)),
      if (action != null) ...[const SizedBox(height: Space.md), action!],
    ]));
  }
}
