import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/scanner.dart';
import '../widgets/companies_panel.dart';
import '../widgets/group_panel.dart';
import '../widgets/smart_folders.dart';
import '../widgets/aurora.dart';
import '../widgets/common.dart';

const _stageIcons = <IconData>[
  Icons.smartphone_outlined,
  Icons.text_snippet_outlined,
  Icons.label_outline,
  Icons.fact_check_outlined,
  Icons.verified_user_outlined,
];
List<Color> _kpiColors(BuildContext context) => <Color>[Palette.of(context).green, Palette.of(context).amber, Palette.of(context).accent, Palette.of(context).secondary];

String greeting(DateTime now) {
  final h = now.hour;
  if (h < 12) return 'শুভ সকাল';
  if (h < 17) return 'শুভ অপরাহ্ন';
  return 'শুভ সন্ধ্যা';
}

class CommandCenterScreen extends StatelessWidget {
  const CommandCenterScreen({
    super.key,
    required this.repository,
    required this.onOpenReview,
    required this.onOpenVault,
    required this.run,
    required this.onSetup,
    required this.onBackup,
    required this.onStorage,
    required this.onDocument,
    this.onGroupDocument,
    required this.onFolder,
    this.onCompany,
  });

  final DocumentRepository repository;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenVault;
  final RunAction run;
  final VoidCallback onSetup;
  final VoidCallback onBackup;
  final VoidCallback onStorage;
  final void Function(String, bool) onDocument;

  /// Opens a document in another company's vault (group panel).
  final void Function(String spaceId, String docId)? onGroupDocument;
  final ValueChanged<SmartFolder> onFolder;

  /// Opens the vault page on one vault's documents (Head view).
  final ValueChanged<String>? onCompany;

  @override
  Widget build(BuildContext context) {
    final busy = repository.busyMessage != null;
    final demo = repository.isSample;
    final empty = repository.isEmpty;
    final all = repository is LiveRepository && (repository as LiveRepository).showsAll;
    final folders = SmartFolders(repo: repository, onOpen: onFolder, onAll: onOpenVault);
    final waiting = repository.waitingCount;
    final storage = repository.storage();
    final checkDrive = !demo && waiting == 0 && storage.filesInVault > storage.inCloud;
    return PageFrame(children: [
      if (empty)
        _Welcome(repository: repository, run: run, onSetup: onSetup, folders: folders,
            onBackup: onBackup, onStorage: onStorage)
      else ...[
        PageHeader(
          kicker: 'COMMAND CENTER · ${repository.workspace.name.toUpperCase()}${all ? ' + ALL COMPANIES' : ''}',
          title: 'Document overview',
          actions: [
            if (demo) const SampleBanner()
            else if (repository is LiveRepository && !(repository as LiveRepository).canEditVault)
              const StatusChip(tone: Tone.review, label: 'View only')
            else
              // One row on a phone too: the main action first, short labels.
              Builder(builder: (context) {
                final phone = MediaQuery.sizeOf(context).width < 600;
                return ButtonRow(
                  flex: const [5, 4, 4],
                  children: [
                    PrimaryButton(label: 'Add files', icon: Icons.add_rounded, dense: true,
                        onPressed: busy ? null : () => run(() => repository.addFiles())),
                    SecondaryButton(label: phone ? 'Folder' : 'Scan folder', icon: Icons.folder_open_outlined, dense: true,
                        onPressed: busy ? null : () => run(() => repository.addFiles(folder: true))),
                    SecondaryButton(label: phone ? 'Camera' : 'Camera scan', icon: Icons.document_scanner_outlined, dense: true,
                        onPressed: busy ? null : () => run(repository.scanDocument)),
                  ],
                );
              }),
          ],
        ),
        ScanSurface(
          compact: true,
          title: waiting > 0 ? '$waiting awaiting review'
              : checkDrive ? '${storage.filesInVault - storage.inCloud} unverified in Drive'
              : 'Review queue clear',
          description: waiting > 0 ? 'ফাইলের ধরন ও মেয়াদ মিলিয়ে নিন।'
              : checkDrive ? 'Drive-এ কোন কপিগুলো যাচাই করা বাকি, দেখে নিন।'
              : 'ফাইল খুঁজতে নাম, ধরন বা নথির ভেতরের লেখা ব্যবহার করুন।',
          actions: [
            _ScanButton(
              label: waiting > 0 ? 'Review next' : checkDrive ? 'Check storage' : 'Browse files',
              icon: waiting > 0 ? Icons.fact_check_outlined
                  : checkDrive ? Icons.cloud_outlined : Icons.folder_open_outlined,
              onPressed: waiting > 0 ? onOpenReview : checkDrive ? onStorage : onOpenVault,
            ),
          ],
        ),
        _KpiGrid(kpis: repository.kpis(), onTap: [onOpenVault, onOpenReview, onOpenVault, null]),
        if (all && onCompany != null) CompaniesPanel(live: repository as LiveRepository, onOpen: onCompany!),
        if (!demo && repository is LiveRepository)
          _Insights(
            live: repository as LiveRepository,
            onOpenReview: onOpenReview,
            onOpenVault: onOpenVault,
            onStorage: onStorage,
            onDocument: onDocument,
          ),
        if (!demo && repository is LiveRepository && (repository as LiveRepository).teamCount >= 2 && onGroupDocument != null)
          GroupPanel(live: repository as LiveRepository, onOpen: onGroupDocument!),
        folders,
      ],
      if (!empty) LayoutBuilder(builder: (context, c) {
        final intake = _IntakeTable(items: repository.intake(), onDocument: onDocument, onOpenVault: onOpenVault);
        final aside = _Aside(
          onCalendar: demo || busy ? null : () => run(() => repository.exportReminders()),
          health: repository.vaultHealthPercent(),
          healthNote: repository.vaultHealthNote(),
          renewals: repository.renewals().take(5).toList(),
        );
        if (c.maxWidth >= 1080) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: intake),
              const SizedBox(width: 20),
              SizedBox(width: 330, child: aside),
            ],
          );
        }
        return Column(children: [intake, const SizedBox(height: 20), aside]);
      }),
      if (!empty) _Pipeline(stages: repository.pipeline(), onOpenReview: onOpenReview, demo: demo),
    ]);
  }
}

class _Pipeline extends StatelessWidget {
  const _Pipeline({required this.stages, required this.onOpenReview, required this.demo});
  final bool demo;

  final List<PipelineStage> stages;
  final VoidCallback onOpenReview;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(demo ? "Today's intake pipeline" : 'Processing summary', style: t.titleLarge),

              const StatusChip(tone: Tone.ok, label: 'Originals untouched'),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final compact = c.maxWidth < 900 || MediaQuery.textScalerOf(context).scale(14) > 17;
            final tiles = <Widget>[
              for (var i = 0; i < stages.length; i++)
                _StageTile(
                  stage: stages[i], compact: compact,
                  icon: _stageIcons[i % _stageIcons.length],
                  onTap: stages[i].needsUser ? onOpenReview : null,
                ),
            ];
            if (compact) {
              return Column(children: [
                for (final tile in tiles) ...[const Divider(height: 1), tile],
              ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final tile in tiles) Expanded(child: tile),
            ]);
          }),
        ],
      ),
    );
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({required this.stage, required this.icon, required this.compact, this.onTap});
  final PipelineStage stage;
  final IconData icon;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final colour = stage.needsUser ? p.amber : p.muted;
    final count = Text('${stage.count}', style: t.titleLarge);
    final note = Text(stage.note, style: t.bodySmall);
    return Material(
      color: stage.needsUser ? colour.withAlpha(18) : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.control),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: compact ? 6 : 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: colour, size: 18),
              const SizedBox(width: Space.sm),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(stage.label, style: t.labelLarge),
                if (compact) note,
              ])),
              if (compact) count,
              if (onTap != null) Icon(Icons.chevron_right, color: colour, size: 18),
            ]),
            if (!compact) ...[
              const SizedBox(height: Space.sm),
              Wrap(spacing: Space.sm, crossAxisAlignment: WrapCrossAlignment.center,
                children: [count, note]),
            ],
          ]),
        ),
      ),
    );
  }
}

/// One ledger, with the same reading order on phones and wide screens.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpis, this.onTap = const []});
  final List<Kpi> kpis;

  /// Where each tile leads when tapped (null: not a link).
  final List<VoidCallback?> onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final colors = _kpiColors(context);
    return Panel(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(builder: (context, c) {
        final large = MediaQuery.textScalerOf(context).scale(14) > 18;
        final cols = c.maxWidth >= 880 && !large ? 4 : (c.maxWidth >= (large ? 440 : 280) ? 2 : 1);
        final width = c.maxWidth / cols;
        return Table(
          border: TableBorder.symmetric(inside: BorderSide(color: p.line)),
          children: [
            for (int start = 0; start < kpis.length; start += cols)
              TableRow(children: [
                for (var i = start; i < start + cols; i++)
                  if (i >= kpis.length) const SizedBox.shrink()
                  else InkWell(
                    onTap: i < onTap.length ? onTap[i] : null,
                    child: Padding(
                    key: ValueKey('metric-$i'),
                    padding: EdgeInsets.all(width < 200 ? Space.md : Space.lg),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(kpis[i].label, style: t.bodySmall),
                      const SizedBox(height: Space.xs),
                      Row(children: [
                        Expanded(child: Align(alignment: Alignment.centerLeft, child: GradientText(kpis[i].value, maxLines: 1,
                          style: t.headlineSmall?.copyWith(fontSize: width < 200 ? 26 : 34, fontWeight: FontWeight.w700)))),
                        if (width >= 230 && !large && kpis[i].trend.isNotEmpty)
                          TrendBars(values: kpis[i].trend, color: colors[i % colors.length]),
                      ]),
                      const SizedBox(height: Space.xs),
                      Text(kpis[i].note, style: t.bodySmall?.copyWith(color: colors[i % colors.length])),
                    ]),
                  )),
              ]),
          ],
        );
      }),
    );
  }
}

/// Three quick panels: what needs a look, what the vault holds, and what
/// changed lately. Every row leads somewhere.
class _Insights extends StatelessWidget {
  const _Insights({
    required this.live,
    required this.onOpenReview,
    required this.onOpenVault,
    required this.onStorage,
    required this.onDocument,
  });

  final LiveRepository live;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenVault;
  final VoidCallback onStorage;
  final void Function(String, bool) onDocument;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final a = live.attention();
    final docs = live.documents();
    final byType = <String, int>{};
    for (final d in docs) {
      byType[d.docType] = (byType[d.docType] ?? 0) + 1;
    }
    final types = byType.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
    final top = types.take(6).toList();
    final most = top.isEmpty ? 1 : top.first.value;
    final activity = live.recentActivity(limit: 6);

    Widget title(String text, IconData icon, {String? trailing}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Icon(icon, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
            if (trailing != null) Text(trailing, style: t.bodySmall),
          ]),
        );

    Widget attentionRow(IconData icon, String label, int count, Color color, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: count == 0 ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(children: [
              Icon(icon, size: 18, color: count == 0 ? p.dim : color),
              const SizedBox(width: 10),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: count == 0 ? p.dim : null))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: (count == 0 ? p.dim : color).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('$count', style: TextStyle(fontWeight: FontWeight.w700, color: count == 0 ? p.dim : color)),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: count == 0 ? Colors.transparent : p.dim),
            ]),
          ),
        );

    final attention = Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title('Needs attention', Icons.flag_outlined, trailing: a.total == 0 ? 'All clear' : '${a.total}'),
        attentionRow(Icons.fact_check_outlined, 'Waiting for review', a.waiting, p.amber, onOpenReview),
        attentionRow(Icons.event_busy_outlined, 'Expired', a.expired, p.red, onOpenVault),
        attentionRow(Icons.schedule_outlined, 'Expiring in 60 days', a.expiringSoon, p.amber, onOpenVault),
        attentionRow(Icons.cloud_upload_outlined, 'Upload pending', a.uploadPending, p.secondary, onStorage),
        attentionRow(Icons.cloud_off_outlined, 'Upload failed', a.uploadFailed, p.red, onStorage),
      ]),
    );

    final holdings = Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title('By document type', Icons.donut_small_outlined, trailing: '${docs.length} filed'),
        if (top.isEmpty)
          Text('এখনো কোনো নথি file হয়নি।', style: t.bodySmall)
        else
          for (final e in top)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onOpenVault,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text('${e.value}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: e.value / most,
                      minHeight: 6,
                      backgroundColor: p.line,
                      color: p.accent,
                    ),
                  ),
                ]),
              ),
            ),
        if (types.length > top.length)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('+${types.length - top.length} more types', style: t.bodySmall),
          ),
      ]),
    );

    String ago(DateTime w) {
      final d = DateTime.now().difference(w);
      if (d.inMinutes < 1) return 'now';
      if (d.inMinutes < 60) return '${d.inMinutes}m';
      if (d.inHours < 24) return '${d.inHours}h';
      return '${d.inDays}d';
    }

    final recent = Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title('Recent activity', Icons.history_rounded),
        if (activity.isEmpty)
          Text('এখনো কিছু হয়নি।', style: t.bodySmall)
        else
          for (final e in activity)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onDocument(e.docId, e.waiting),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 6, right: 10),
                    decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text([if (e.space.isNotEmpty) e.space, e.fileName].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                    ]),
                  ),
                  Text(ago(e.when), style: t.bodySmall),
                ]),
              ),
            ),
      ]),
    );

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 980) {
        return IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: attention),
            const SizedBox(width: 20),
            Expanded(child: holdings),
            const SizedBox(width: 20),
            Expanded(child: recent),
          ]),
        );
      }
      return Column(children: [
        attention,
        const SizedBox(height: 20),
        holdings,
        const SizedBox(height: 20),
        recent,
      ]);
    });
  }
}

IconData sourceIcon(IntakeSource s) => switch (s) {
      IntakeSource.whatsapp => Icons.chat_outlined,
      IntakeSource.pc => Icons.computer_outlined,
      IntakeSource.phoneCamera => Icons.photo_camera_outlined,
      IntakeSource.upload => Icons.upload_file_outlined,
    };

class _IntakeTable extends StatelessWidget {
  const _IntakeTable({required this.items, required this.onDocument, required this.onOpenVault});

  final List<IntakeItem> items;
  final void Function(String, bool) onDocument;
  final VoidCallback onOpenVault;

  static const _minWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 10, 8),
            child: Row(
              children: [
                Expanded(child: Text('Live intake', style: t.titleLarge)),
                TextButton(onPressed: onOpenVault, child: const Text('Open vault')),
              ],
            ),
          ),
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < _minWidth) {
              return Column(children: [
                for (final item in items)
                  ListTile(
                    onTap: () => onDocument(item.id, item.status == DocStatus.review),
                    leading: Icon(sourceIcon(item.source), color: Palette.of(context).accent),
                    title: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text([if (item.space.isNotEmpty) item.space, item.filedAs].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 100),
                      child: StatusChip(tone: toneForStatus(item.status), label: labelForStatus(item.status))),
                  ),
              ]);
            }
            final width = c.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    _row(context,
                      const [
                        Text('FILE'),
                        Text('FILED AS'),
                        Text('CONFIDENCE'),
                        Text('STATUS'),
                      ],
                      header: true,
                    ),
                    for (final item in items) _itemRow(context, item),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, List<Widget> cells, {bool header = false}) {
    final style = header
        ? TextStyle(fontSize: 11, letterSpacing: 1.2, color: Palette.of(context).dim, fontWeight: FontWeight.w600)
        : TextStyle(fontSize: 14, color: Palette.of(context).text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: header ? null : BoxDecoration(border: Border(top: BorderSide(color: Palette.of(context).line))),
      child: DefaultTextStyle.merge(
        style: style,
        child: Row(
          children: [
            Expanded(flex: 5, child: cells[0]),
            Expanded(flex: 4, child: cells[1]),
            Expanded(flex: 3, child: cells[2]),
            Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: cells[3])),
          ],
        ),
      ),
    );
  }

  Widget _itemRow(BuildContext context, IntakeItem item) {
    final review = item.status == DocStatus.review;
    final row = _row(context, [
      Row(
        children: [
          IconTile(icon: sourceIcon(item.source)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.fileName, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                Text([if (item.space.isNotEmpty) item.space, item.sourceLabel].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(item.filedAs, style: TextStyle(color: Palette.of(context).muted), overflow: TextOverflow.ellipsis),
      ),
      Row(
        children: [
          SizedBox(
            width: 70,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: LinearProgressIndicator(
                value: item.confidence / 100,
                minHeight: 6,
                backgroundColor: Palette.of(context).line,
                color: confidenceColor(context, item.confidence),
                semanticsLabel: 'AI confidence',
                semanticsValue: '${item.confidence}%',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('${item.confidence}%', style: monoStyle(context)),
        ],
      ),
      StatusChip(tone: toneForStatus(item.status), label: labelForStatus(item.status)),
    ]);

    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: () => onDocument(item.id, review), child: row),
    );
  }
}

class _Aside extends StatelessWidget {
  const _Aside({required this.health, required this.healthNote, required this.renewals, this.onCalendar});

  /// Downloads a calendar file with every expiry date as a reminder.
  final VoidCallback? onCalendar;

  final int health;
  final String healthNote;
  final List<Renewal> renewals;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      children: [
        Panel(
          child: Row(
            children: [
              ConfidenceRing(percent: health, size: 84, color: Palette.of(context).green, label: 'Vault health'),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Vault health', style: t.titleLarge),
                    const SizedBox(height: 4),
                    Text(healthNote, style: t.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Renewals', style: t.titleLarge)),
                  Text('মেয়াদ শেষ হচ্ছে', style: t.bodySmall),
                ],
              ),
              const SizedBox(height: 6),
              if (renewals.isNotEmpty && onCalendar != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onCalendar,
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    label: const Text('Add to calendar'),
                  ),
                ),
              if (renewals.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('আগামী ৬০ দিনে কোনো মেয়াদ শেষ হচ্ছে না, অথবা document-এ মেয়াদের তারিখ পাওয়া যায়নি।', style: t.bodySmall),
                ),
              for (final r in renewals)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: Palette.of(context).line))),
                  child: Row(
                    children: [
                      const IconTile(icon: Icons.schedule_outlined, size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(r.entity, style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
                          ],
                        ),
                      ),
                      StatusChip(
                        tone: r.daysLeft <= 15 ? Tone.error : Tone.review,
                        label: r.daysLeft < 0 ? 'Expired' : '${r.daysLeft} days',
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.label, required this.onPressed, required this.icon, this.secondary = false});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      icon: Icon(icon, size: 19), label: Text(label),
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        backgroundColor: secondary ? const Color(0x1FFFFFFF) : Colors.white,
        foregroundColor: secondary ? Colors.white : const Color(0xFF2A1478),
        elevation: secondary ? 0 : 6,
        shadowColor: const Color(0x995DD8FF),
        disabledForegroundColor: Colors.white70,
        disabledBackgroundColor: Colors.white12,
        side: secondary ? const BorderSide(color: Color(0x70C4B8FF)) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  final Widget folders;
  const _Welcome({required this.repository, required this.run, required this.onSetup, required this.folders,
    required this.onStorage, required this.onBackup});
  final DocumentRepository repository;
  final RunAction run;
  final VoidCallback onSetup;
  final VoidCallback onStorage;
  final VoidCallback onBackup;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = Palette.of(context);
    final busy = repository.busyMessage != null;
    final connected = repository.storage().connected;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Document workspace', style: t.displaySmall?.copyWith(
          fontSize: MediaQuery.sizeOf(context).width < 600 ? 20 : 30))),
        IconButton(tooltip: 'Workspace settings', icon: const Icon(Icons.tune_rounded), onPressed: onSetup),
      ]),
      const SizedBox(height: Space.lg),
      ScanSurface(
        title: 'প্রথম নথি যোগ করুন',
        description: MediaQuery.sizeOf(context).width < 700
            ? 'PDF, ছবি বা vCard বেছে নিন। SmartDocs ধরন অনুযায়ী সাজাবে।'
            : 'Drop PDFs, images or vCards here.\nবাংলা ও ইংরেজি নথি পড়ার পর ধরন অনুযায়ী সাজাবে।',
        actions: [
          _ScanButton(label: 'Add files', icon: Icons.add_rounded,
            onPressed: busy ? null : () => run(() => repository.addFiles())),
          _ScanButton(label: 'Scan folder', icon: Icons.folder_open_rounded, secondary: true,
            onPressed: busy ? null : () => run(() => repository.addFiles(folder: true))),
          _ScanButton(label: 'Camera scan', icon: Icons.document_scanner_outlined, secondary: true,
            onPressed: busy ? null : () => run(repository.scanDocument)),
        ],
      ),
      const SizedBox(height: Space.lg),
      folders,
      const SizedBox(height: Space.xxl),
      Panel(padding: EdgeInsets.zero, child: Column(children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
          leading: IconTile(icon: Icons.storage_outlined, color: p.accent),
          title: Text(connected ? 'Google Drive connected' : 'Saved in this browser', style: t.titleMedium),
          subtitle: Text(connected ? 'এই সেশনে filed documents Drive-এ sync হবে।'
              : 'মূল ফাইল আপনার কাছেই থাকবে। Browser data মুছলে এখানকার কপি হারাতে পারেন।', style: t.bodySmall),
          trailing: const Icon(Icons.chevron_right_rounded), onTap: onStorage,
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
          leading: IconTile(icon: Icons.restore_rounded, color: p.accent),
          title: Text('Backup & restore', style: t.titleMedium),
          subtitle: Text('Guest ও account-এর নথি আলাদা। আগের নথি আনতে .smartdocs backup ব্যবহার করুন।',
              style: t.bodySmall),
          trailing: const Icon(Icons.chevron_right_rounded), onTap: onBackup,
        ),
        const Divider(height: 1),
        ExpansionTile(
          leading: IconTile(icon: Icons.chat_outlined, color: p.green),
          title: Text('WhatsApp attachments', style: t.titleMedium),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: const [
            Text('Android phone-এ SmartDocs install করুন (Settings → App → Install app)। তারপর WhatsApp-এ ছবি বা PDF ধরে রেখে Share → SmartDocs চাপুন, নথি সরাসরি এখানে চলে আসবে। '
                'Computer-এ WhatsApp থেকে ডাউনলোড করে Add files দিয়ে দিন।'),
          ],
        ),
      ])),
    ]);
  }
}
