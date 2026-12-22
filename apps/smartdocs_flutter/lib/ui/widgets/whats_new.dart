import 'motion.dart' show showGlideDialog;
import 'package:flutter/material.dart';

import '../../domain/releases.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

/// Shows the "What's new" release notes board modeled after a clean gradient
/// header modal with scrollable version cards and a CURRENT pill badge.
Future<void> showWhatsNewDialog(BuildContext context, {String? highlightVersion}) =>
    showGlideDialog<void>(
      context: context,
      builder: (_) => WhatsNewDialog(highlightVersion: highlightVersion ?? currentAppVersion),
    );

class WhatsNewDialog extends StatelessWidget {
  const WhatsNewDialog({super.key, this.highlightVersion = currentAppVersion});

  final String highlightVersion;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Container(
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.lineStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(dark ? 140 : 45),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF6D35FF), Color(0xFF4B4BFF), Color(0xFF3378FF)],
                  ),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "What's new",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'RAR SmartDocs · v$currentAppVersion',
                            style: TextStyle(color: Color(0xDDFFFFFF), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Scrollbar(
                  thumbVisibility: true,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(18),
                    shrinkWrap: true,
                    itemCount: releaseNotes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final note = releaseNotes[index];
                      final isCurrent = note.version == highlightVersion || (index == 0 && highlightVersion.isEmpty);
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isCurrent ? p.selection.withAlpha(dark ? 110 : 140) : p.background,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCurrent ? p.accent.withAlpha(180) : p.line,
                            width: isCurrent ? 1.3 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'v${note.version}',
                                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  note.date,
                                  style: monoStyle(context).copyWith(fontSize: 12, color: p.dim),
                                ),
                                if (isCurrent)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: p.accent,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: const Text(
                                      'CURRENT',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            for (final item in note.highlights)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6, right: 8),
                                      child: Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: isCurrent ? p.accent : p.muted,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        item,
                                        style: t.bodySmall?.copyWith(
                                          height: 1.45,
                                          color: Theme.of(context).colorScheme.onSurface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: p.line)),
                ),
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact floating bottom popup shown immediately when a new release is deployed.
class UpdateAvailableBanner extends StatelessWidget {
  const UpdateAvailableBanner({
    super.key,
    required this.version,
    required this.onReload,
    required this.onDismiss,
  });

  final String version;
  final VoidCallback onReload;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tag = version.isEmpty ? '' : (version.startsWith('v') ? ' $version' : ' v$version');
    // On a phone it is one slim line, so it does not cover the page.
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Semantics(
      liveRegion: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 14, vertical: phone ? 4 : 10),
            decoration: BoxDecoration(
              color: p.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.accent.withAlpha(160)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(dark ? 150 : 40),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: phone ? 26 : 34,
                  height: phone ? 26 : 34,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF6D35FF), Color(0xFF2FC4F0)]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.system_update_alt_rounded, color: Colors.white, size: phone ? 15 : 18),
                ),
                SizedBox(width: phone ? 10 : 12),
                Expanded(
                  child: phone
                      ? Text('Update ready$tag',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700))
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('New update ready$tag', style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                            Text(
                              'Clear cache & reload (files stay safe).',
                              style: t.bodySmall?.copyWith(fontSize: 12, color: p.muted),
                            ),
                          ],
                        ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onReload,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: phone ? 4 : 8),
                    minimumSize: Size(0, phone ? 32 : 36),
                  ),
                  child: const Text('Update'),
                ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: 'Dismiss',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDismiss,
                  icon: Icon(Icons.close_rounded, size: 18, color: p.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
