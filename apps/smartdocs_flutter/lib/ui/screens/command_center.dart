import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

const _stageIcons = <IconData>[
  Icons.smartphone_outlined,
  Icons.text_snippet_outlined,
  Icons.auto_awesome_outlined,
  Icons.fact_check_outlined,
  Icons.verified_user_outlined,
];
const _stageColors = <Color>[AppColors.cyan, AppColors.cyan, AppColors.violet, AppColors.amber, AppColors.green];
const _kpiColors = <Color>[AppColors.green, AppColors.amber, AppColors.cyan, AppColors.violetText];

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
  });

  final DocumentRepository repository;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenVault;
  final RunAction run;

  @override
  Widget build(BuildContext context) {
    final busy = repository.busyMessage != null;
    return PageFrame(children: [
      PageHeader(
        kicker: 'COMMAND CENTER · ${repository.workspace.name.toUpperCase()}',
        title: greeting(DateTime.now()),
        actions: [
          if (repository.isSample) const SampleBanner(),
          SecondaryButton(
            label: 'Scan a folder',
            icon: Icons.document_scanner_outlined,
            onPressed: busy ? null : () => run(() => repository.addFiles(folder: true)),
          ),
          PrimaryButton(
            label: 'Add documents',
            icon: Icons.upload_rounded,
            onPressed: busy ? null : () => run(() => repository.addFiles()),
          ),
        ],
      ),
      if (repository.isEmpty) _StartCard(repository: repository, run: run),
      _Pipeline(stages: repository.pipeline(), onOpenReview: onOpenReview),
      if (!repository.isEmpty) _KpiGrid(kpis: repository.kpis()),
      if (!repository.isEmpty) LayoutBuilder(builder: (context, c) {
        final intake = _IntakeTable(items: repository.intake(), onOpenReview: onOpenReview, onOpenVault: onOpenVault);
        final aside = _Aside(
          health: repository.vaultHealthPercent(),
          healthNote: repository.vaultHealthNote(),
          renewals: repository.renewals(),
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
    ]);
  }
}

class _Pipeline extends StatelessWidget {
  const _Pipeline({required this.stages, required this.onOpenReview});

  final List<PipelineStage> stages;
  final VoidCallback onOpenReview;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("Today's intake pipeline", style: t.titleLarge),
              Text('ফোন, PC আর WhatsApp থেকে আসা file কোন ধাপে আছে', style: t.bodySmall),
              const StatusChip(tone: Tone.ok, label: 'Originals untouched'),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final perRow = c.maxWidth >= 900 ? stages.length : (c.maxWidth >= 520 ? 3 : 2);
            const gap = 10.0;
            final w = (c.maxWidth - gap * (perRow - 1)) / perRow - 0.5;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < stages.length; i++)
                  SizedBox(
                    width: w,
                    child: _StageTile(
                      stage: stages[i],
                      icon: _stageIcons[i % _stageIcons.length],
                      color: _stageColors[i % _stageColors.length],
                      step: i + 1,
                      onTap: stages[i].needsUser ? onOpenReview : null,
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({required this.stage, required this.icon, required this.color, required this.step, this.onTap});

  final PipelineStage stage;
  final IconData icon;
  final Color color;
  final int step;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hi = stage.needsUser;
    final body = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: hi ? const Color(0x12F5B849) : const Color(0x0894A3FF),
        border: Border.all(color: hi ? const Color(0x73F5B849) : AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: icon, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(stage.label, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
              Text('0$step', style: monoStyle.copyWith(color: AppColors.dim, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text('${stage.count}', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 28)),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(stage.note, style: TextStyle(color: color, fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return HoverLift(
      child: Semantics(
        button: true,
        label: '${stage.count} files ${stage.note}, open review queue',
        child: Material(
          color: Colors.transparent,
          child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: body),
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpis});

  final List<Kpi> kpis;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      const gap = 16.0;
      final cols = c.maxWidth >= 1000 ? 4 : (c.maxWidth >= 480 ? 2 : 1);
      final w = (c.maxWidth - gap * (cols - 1)) / cols - 0.5;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < kpis.length; i++)
            SizedBox(width: w, child: HoverLift(child: _KpiCard(kpi: kpis[i], color: _kpiColors[i % _kpiColors.length]))),
        ],
      );
    });
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.kpi, required this.color});

  final Kpi kpi;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kpi.label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(kpi.value, style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 34)),
              ),
              TrendBars(values: kpi.trend, color: color),
            ],
          ),
          const SizedBox(height: 12),
          Text(kpi.note, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}

IconData sourceIcon(IntakeSource s) => switch (s) {
      IntakeSource.whatsapp => Icons.chat_outlined,
      IntakeSource.pc => Icons.computer_outlined,
      IntakeSource.phoneCamera => Icons.photo_camera_outlined,
      IntakeSource.upload => Icons.upload_file_outlined,
    };

class _IntakeTable extends StatelessWidget {
  const _IntakeTable({required this.items, required this.onOpenReview, required this.onOpenVault});

  final List<IntakeItem> items;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenVault;

  static const _minWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return GlassCard(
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
            final width = c.maxWidth < _minWidth ? _minWidth : c.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    _row(
                      const [
                        Text('FILE'),
                        Text('FILED AS'),
                        Text('AI CONFIDENCE'),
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

  Widget _row(List<Widget> cells, {bool header = false}) {
    final style = header
        ? const TextStyle(fontSize: 11, letterSpacing: 1.2, color: AppColors.dim, fontWeight: FontWeight.w600)
        : const TextStyle(fontSize: 14, color: AppColors.text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: header ? null : const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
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
    final row = _row([
      Row(
        children: [
          IconTile(icon: sourceIcon(item.source)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.fileName, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                Text(item.sourceLabel, style: const TextStyle(color: AppColors.dim, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(item.filedAs, style: const TextStyle(color: AppColors.muted), overflow: TextOverflow.ellipsis),
      ),
      Row(
        children: [
          SizedBox(
            width: 70,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: LinearProgressIndicator(
                value: item.confidence / 100,
                minHeight: 5,
                backgroundColor: const Color(0x1F94A3FF),
                color: confidenceColor(item.confidence),
                semanticsLabel: 'AI confidence',
                semanticsValue: '${item.confidence}%',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('${item.confidence}%', style: monoStyle),
        ],
      ),
      StatusChip(tone: toneForStatus(item.status), label: labelForStatus(item.status)),
    ]);
    if (!review) return row;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onOpenReview, child: row),
    );
  }
}

class _Aside extends StatelessWidget {
  const _Aside({required this.health, required this.healthNote, required this.renewals});

  final int health;
  final String healthNote;
  final List<Renewal> renewals;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      children: [
        GlassCard(
          child: Row(
            children: [
              ConfidenceRing(percent: health, size: 84, color: AppColors.green, label: 'Vault health'),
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
        GlassCard(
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
              if (renewals.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('আগামী ৬০ দিনে কোনো মেয়াদ শেষ হচ্ছে না, অথবা document-এ মেয়াদের তারিখ পাওয়া যায়নি।', style: t.bodySmall),
                ),
              for (final r in renewals)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
                  child: Row(
                    children: [
                      const IconTile(icon: Icons.schedule_outlined, size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(r.entity, style: const TextStyle(color: AppColors.dim, fontSize: 12)),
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

/// First-run card: the three ways in, and what happens to the files.
class _StartCard extends StatelessWidget {
  const _StartCard({required this.repository, required this.run});

  final DocumentRepository repository;
  final RunAction run;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget way(IconData icon, String title, String body, {VoidCallback? onTap, String? action}) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.wash,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: icon, size: 38, color: AppColors.cyan),
              const SizedBox(height: 12),
              Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(body, style: t.bodySmall),
              if (action != null) ...[
                const SizedBox(height: 12),
                SecondaryButton(label: action, onPressed: onTap),
              ],
            ],
          ),
        );
    return GlassCard(
      highlight: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('শুরু করুন: আপনার document যোগ করুন', style: t.titleLarge),
          const SizedBox(height: 6),
          Text(
            'ছবি আর PDF এই browser-এই পড়া হয়, বাংলা আর English দুটোই। App নিজে বুঝে ঠিক folder-এ রাখে; '
            'নিশ্চিত না হলে Review-এ আপনাকে জিজ্ঞেস করে। আপনার computer-এর আসল file যেমন আছে তেমনই থাকে।',
            style: t.bodySmall,
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 860 ? 3 : (c.maxWidth >= 520 ? 2 : 1);
            const gap = 12.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols - 0.5;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              SizedBox(
                width: w,
                child: way(Icons.upload_file_outlined, 'File বেছে নিন', 'এক বা একাধিক ছবি/PDF। এই window-এ টেনে এনে ছাড়লেও হবে।',
                    action: 'Add documents', onTap: () => run(() => repository.addFiles())),
              ),
              SizedBox(
                width: w,
                child: way(Icons.folder_open_outlined, 'পুরো folder scan', 'Downloads বা অফিসের document folder বাছুন; ভেতরের সব ছবি আর PDF নেওয়া হবে।',
                    action: 'Scan a folder', onTap: () => run(() => repository.addFiles(folder: true))),
              ),
              SizedBox(
                width: w,
                child: way(Icons.chat_outlined, 'WhatsApp-এর file',
                    'WhatsApp Desktop-এ file save করুন, তারপর সেই folder scan করুন। WhatsApp-এর নাম (IMG-…-WA…) দেখে app চিনে নেয়।'),
              ),
            ]);
          }),
        ],
      ),
    );
  }
}
