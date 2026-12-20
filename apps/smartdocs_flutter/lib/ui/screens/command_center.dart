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
List<Color> _stageColors(BuildContext context) => <Color>[Palette.of(context).cyan, Palette.of(context).cyan, Palette.of(context).violet, Palette.of(context).amber, Palette.of(context).green];
List<Color> _kpiColors(BuildContext context) => <Color>[Palette.of(context).green, Palette.of(context).amber, Palette.of(context).cyan, Palette.of(context).violetText];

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
    required this.onDocument,
  });

  final DocumentRepository repository;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenVault;
  final RunAction run;
  final VoidCallback onSetup;
  final void Function(String, bool) onDocument;

  @override
  Widget build(BuildContext context) {
    final busy = repository.busyMessage != null;
    final demo = repository.isSample;
    final empty = repository.isEmpty;
    return PageFrame(children: [
      if (empty)
        _Welcome(repository: repository, run: run, onSetup: onSetup)
      else ...[
        PageHeader(
          kicker: 'COMMAND CENTER · ${repository.workspace.name.toUpperCase()}',
          title: 'Document overview',
          actions: [
            if (demo) const SampleBanner()
            else ...[
              SecondaryButton(label: 'Scan a folder', icon: Icons.folder_open_outlined,
                  onPressed: busy ? null : () => run(() => repository.addFiles(folder: true))),
              PrimaryButton(label: 'Add documents', icon: Icons.add_rounded,
                  onPressed: busy ? null : () => run(() => repository.addFiles())),
            ],
          ],
        ),
        if (repository.waitingCount > 0)
          Material(
            color: Palette.of(context).wash,
            borderRadius: BorderRadius.circular(14),
            child: ListTile(
              onTap: onOpenReview,
              leading: Icon(Icons.fact_check_outlined, color: Palette.of(context).amber),
              title: Text('${repository.waitingCount} awaiting review'),
              subtitle: const Text('ফাইলের ধরন ও মেয়াদ মিলিয়ে নিন'),
              trailing: Icon(Icons.arrow_forward_rounded, color: Palette.of(context).cyan),
            ),
          ),
        _KpiGrid(kpis: repository.kpis()),
      ],
      if (!empty) LayoutBuilder(builder: (context, c) {
        final intake = _IntakeTable(items: repository.intake(), onDocument: onDocument, onOpenVault: onOpenVault);
        final aside = _Aside(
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
    return GlassCard(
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
                      color: _stageColors(context)[i % _stageColors(context).length],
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
        border: Border.all(color: hi ? const Color(0x73F5B849) : Palette.of(context).line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: icon, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(stage.label, style: TextStyle(color: Palette.of(context).muted, fontSize: 13))),
              Text('0$step', style: monoStyle(context).copyWith(color: Palette.of(context).dim, fontSize: 11)),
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
            SizedBox(width: w, child: HoverLift(child: _KpiCard(kpi: kpis[i], color: _kpiColors(context)[i % _kpiColors(context).length]))),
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
          Text(kpi.label, style: TextStyle(color: Palette.of(context).muted, fontSize: 13)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(kpi.value, style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 34)),
              ),
              if (kpi.trend.isNotEmpty) TrendBars(values: kpi.trend, color: color),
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
  const _IntakeTable({required this.items, required this.onDocument, required this.onOpenVault});

  final List<IntakeItem> items;
  final void Function(String, bool) onDocument;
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
            if (c.maxWidth < _minWidth) {
              return Column(children: [
                for (final item in items)
                  ListTile(
                    onTap: () => onDocument(item.id, item.status == DocStatus.review),
                    leading: Icon(sourceIcon(item.source), color: Palette.of(context).cyan),
                    title: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(item.filedAs, maxLines: 1, overflow: TextOverflow.ellipsis),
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
                Text(item.sourceLabel, style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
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
                minHeight: 5,
                backgroundColor: const Color(0x1F94A3FF),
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

class _Welcome extends StatelessWidget {
  const _Welcome({required this.repository, required this.run, required this.onSetup});
  final DocumentRepository repository;
  final RunAction run;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final busy = repository.busyMessage != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(kicker: 'COMMAND CENTER · ${repository.workspace.name.toUpperCase()}',
        title: 'Document workspace',
        actions: [SecondaryButton(label: 'Workspace settings', icon: Icons.tune_rounded, onPressed: onSetup)]),
      const SizedBox(height: 24),
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: Palette.of(context).light
            ? const LinearGradient(colors:[Color(0xFFE2E9FF), Color(0xFFF1EDFF), Color(0xFFD3F6FF)])
            : const LinearGradient(colors: [Color(0xFF151F37), Color(0xFF22214D), Color(0xFF123856)]),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Palette.of(context).lineStrong),
        ),
        child: LayoutBuilder(builder: (_, c) {
          final wide = c.maxWidth >= 720;
          return Stack(alignment: Alignment.centerRight, children: [
            if (wide) const Positioned(right: 0, top: 0, bottom: 0,
              child: RepaintBoundary(child: SizedBox(width: 290, child: CustomPaint(painter: _FolderArt())))),
            Padding(padding: EdgeInsets.fromLTRB(wide ? 36 : 20, 38, wide ? 290 : 20, 38),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.drive_folder_upload_outlined, color: Palette.of(context).cyan, size: 34),
                const SizedBox(height: 20),
                Text('শুরু করুন: আপনার document যোগ করুন',
                  style: t.headlineSmall?.copyWith(fontSize: wide ? 26 : 21, height: 1.4)),
                const SizedBox(height: 10),
                Text('Drop PDFs, photos or vCards here. SmartDocs reads বাংলা and English, groups files by category and flags uncertain matches.',
                  style: t.bodyMedium?.copyWith(color: Palette.of(context).muted)),
                const SizedBox(height: 24),
                Wrap(spacing: 12, runSpacing: 10, children: [
                  PrimaryButton(label: 'Add documents', icon: Icons.add_rounded,
                    onPressed: busy ? null : () => run(() => repository.addFiles())),
                  SecondaryButton(label: 'Scan a folder', icon: Icons.folder_open_rounded,
                    onPressed: busy ? null : () => run(() => repository.addFiles(folder: true))),
                ]),
              ])),
          ]);
        }),
      ),
      const SizedBox(height: 24),
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Before you import', style: t.titleLarge),
        const SizedBox(height: 12),
        for (final tip in [
          (Icons.switch_account_outlined, 'Separate vaults', 'Guest ও signed-in vault আলাদা। আগের browser files পেতে sign out করুন। Backup নিয়ে নিজের account-এ restore করা যায়।'),
          (Icons.verified_user_outlined, 'Originals stay untouched', 'এই browser-এ কপি থাকবে। Browser data মুছলে কপি হারাতে পারেন।'),
          (Icons.chat_bubble_outline_rounded, 'WhatsApp attachments', 'প্রথমে ছবিটি বা PDF ডাউনলোড করুন। তারপর Add documents থেকে বেছে নিন।'),
          (Icons.cloud_outlined, 'Back up your vault', 'Use Export ZIP for a local backup. Check Drive availability under Sources & storage.'),
        ])
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Row(children: [
            IconTile(icon: tip.$1, color: Palette.of(context).cyan, size: 38), const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tip.$2, style: t.titleMedium), const SizedBox(height: 3), Text(tip.$3, style: t.bodySmall),
            ])),
          ])),
      ])),
    ]);
  }
}

class _FolderArt extends CustomPainter {
  const _FolderArt();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(138, size.height / 2);
    for (final radius in [111.0, 137.0, 168.0, 209.0]) {
      canvas.drawCircle(Offset.zero, radius, Paint()..color = const Color(0x225DD8FF)..style = PaintingStyle.stroke);
    }
    canvas.rotate(-0.12);
    final back = Path()..moveTo(-96, 68)..lineTo(-96,-56)..quadraticBezierTo(-96,-70,-80,-70)
      ..lineTo(-28,-70)..lineTo(-10,-52)..lineTo(75,-52)..quadraticBezierTo(93,-52,93,-36)
      ..lineTo(93,68)..close();
    canvas.drawPath(back, Paint()..color = const Color(0xFF8F85F8));
    for (var i = 0; i < 2; i++) {
      canvas.save();
      canvas.rotate(i == 0 ? -0.14 : 0.22);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-60,-90,126,137), const Radius.circular(10)),
        Paint()..color = i == 0 ? const Color(0xFF65D8EC) : const Color(0xFFE1EEFF));
      for (var j = 0; j < 3; j++) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-42,-71+j*13.0,j==0 ? 46 : 83,5),const Radius.circular(3)),
          Paint()..color = const Color(0xFF839CCB));
      }
      canvas.restore();
    }
    final face = Path()..moveTo(-98,-16)..quadraticBezierTo(-98,-29,-83,-29)..lineTo(93,-29)
      ..quadraticBezierTo(109,-29,106,-12)..lineTo(92,66)..quadraticBezierTo(89,80,73,80)
      ..lineTo(-80,80)..quadraticBezierTo(-96,80,-96,64)..close();
    canvas.drawPath(face, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFF59DBF3), Color(0xFF417AEC),Color(0xFF5442CA)]).createShader(face.getBounds()));
    canvas.drawPath(face, Paint()..style = PaintingStyle.stroke..color = const Color(0x8877EBFF));
    final tick = Path()..moveTo(-16,23)..lineTo(-4,35)..lineTo(20,10);
    canvas.drawPath(tick, Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round..strokeWidth = 6..color = Colors.white);
  }

  @override
  bool shouldRepaint(_FolderArt oldDelegate) => false;
}
