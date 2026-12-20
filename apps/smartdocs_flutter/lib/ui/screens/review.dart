import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.repository,
    required this.approvedIds,
    required this.onApprove,
    required this.onNotReady,
  });

  final DocumentRepository repository;
  final Set<String> approvedIds;
  final void Function(String id) onApprove;
  final NotReady onNotReady;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final List<ReviewItem> _queue = widget.repository.reviewQueue();
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final item = _queue[_selected];
    final approved = widget.approvedIds.contains(item.id);
    final waiting = _queue.where((q) => !widget.approvedIds.contains(q.id)).length;
    return PageFrame(children: [
      PageHeader(
        kicker: 'REVIEW QUEUE · $waiting WAITING',
        title: 'Check before it is filed',
        actions: [
          if (widget.repository.isSample) const SampleBanner(),
          const ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 360),
            child: Text(
              'AI যেগুলো নিয়ে নিশ্চিত না সেগুলো এখানে। Approve না করা পর্যন্ত কিছুই Drive-এ যায় না।',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ),
        ],
      ),
      LayoutBuilder(builder: (context, c) {
        final queue = _QueueList(
          items: _queue,
          selected: _selected,
          approvedIds: widget.approvedIds,
          horizontal: c.maxWidth < 1180,
          onSelect: (i) => setState(() => _selected = i),
        );
        final viewer = _Viewer(item: item);
        final panel = _AnalysisPanel(
          key: ValueKey(item.id),
          item: item,
          approved: approved,
          onApprove: () => widget.onApprove(item.id),
          onNotReady: widget.onNotReady,
        );
        if (c.maxWidth >= 1180) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 280, child: queue),
              const SizedBox(width: 18),
              Expanded(child: viewer),
              const SizedBox(width: 18),
              SizedBox(width: 360, child: panel),
            ],
          );
        }
        if (c.maxWidth >= 760) {
          return Column(children: [
            queue,
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: viewer),
                const SizedBox(width: 18),
                SizedBox(width: 340, child: panel),
              ],
            ),
          ]);
        }
        return Column(children: [queue, const SizedBox(height: 18), viewer, const SizedBox(height: 18), panel]);
      }),
    ]);
  }
}

class _QueueList extends StatelessWidget {
  const _QueueList({
    required this.items,
    required this.selected,
    required this.approvedIds,
    required this.horizontal,
    required this.onSelect,
  });

  final List<ReviewItem> items;
  final int selected;
  final Set<String> approvedIds;
  final bool horizontal;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      for (var i = 0; i < items.length; i++)
        _QueueTile(
          item: items[i],
          selected: i == selected,
          approved: approvedIds.contains(items[i].id),
          onTap: () => onSelect(i),
        ),
    ];
    if (horizontal) {
      return SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: 260, child: GlassCard(padding: const EdgeInsets.all(4), child: tiles[i])),
        ),
      );
    }
    return GlassCard(
      padding: const EdgeInsets.all(8),
      child: Column(children: tiles),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({required this.item, required this.selected, required this.approved, required this.onTap});

  final ReviewItem item;
  final bool selected;
  final bool approved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = approved ? AppColors.green : confidenceColor(item.confidence);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: selected
                ? BoxDecoration(
                    color: const Color(0x248B6CFF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x738B6CFF)),
                  )
                : null,
            child: Row(
              children: [
                const _Thumb(width: 40, height: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text('${item.sourceLabel} · ${item.suggestion}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.dim, fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(
                        approved ? 'Filed' : '${item.confidence}% confident',
                        style: monoStyle.copyWith(color: c, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (item.restricted) const Icon(Icons.lock_outline_rounded, size: 16, semanticLabel: 'Restricted'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.paper, AppColors.paperShade],
        ),
        boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 10, offset: Offset(0, 4))],
      ),
    );
  }
}

class _Viewer extends StatelessWidget {
  const _Viewer({required this.item});

  final ReviewItem item;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
            child: Row(
              children: [
                Expanded(child: Text(item.fileName, style: monoStyle, overflow: TextOverflow.ellipsis)),
                IconButton(tooltip: 'Zoom', onPressed: () {}, icon: const Icon(Icons.zoom_in_rounded)),
                IconButton(tooltip: 'Rotate', onPressed: () {}, icon: const Icon(Icons.rotate_right_rounded)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            decoration: const BoxDecoration(
              gradient: RadialGradient(colors: [Color(0x145DD8FF), Color(0x005DD8FF)], radius: 0.8),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AspectRatio(aspectRatio: 3 / 4, child: _DocumentMock(item: item)),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
            child: const Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusChip(tone: Tone.muted, label: 'Original kept unchanged'),
                StatusChip(tone: Tone.info, label: 'OCR: বাংলা + English'),
                StatusChip(tone: Tone.ok, label: 'No duplicate found'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stylised stand-in for the scanned page, with the fields the AI read
/// outlined in place and a scan line sweeping over it.
class _DocumentMock extends StatefulWidget {
  const _DocumentMock({required this.item});

  final ReviewItem item;

  @override
  State<_DocumentMock> createState() => _DocumentMockState();
}

class _DocumentMockState extends State<_DocumentMock> with SingleTickerProviderStateMixin {
  late final AnimationController _scan =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _scan.stop();
    } else if (!_scan.isAnimating) {
      _scan.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _scan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const ink = TextStyle(color: AppColors.ink, fontFamily: AppFonts.bangla, fontSize: 13, height: 2.0);
    Widget marked(String text, Color c, {bool bold = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(border: Border.all(color: c, width: 2), borderRadius: BorderRadius.circular(3)),
          child: Text(text, style: ink.copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, height: 1.4)),
        );
    return Semantics(
      label: 'Scanned ${widget.item.suggestion}. Detected fields are outlined.',
      child: ExcludeSemantics(
        child: Transform.rotate(
          angle: -0.017,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [AppColors.paper, AppColors.paperShade],
              ),
              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 60, offset: Offset(0, 30))],
            ),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF7A6A45), width: 2)),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('ঢাকা উত্তর সিটি কর্পোরেশন', style: TextStyle(color: AppColors.ink, fontFamily: AppFonts.bangla, fontWeight: FontWeight.w700, fontSize: 14)),
                                Text('ট্রেড লাইসেন্স · ২০২৬-২০২৭', style: TextStyle(color: AppColors.ink, fontFamily: AppFonts.bangla, fontSize: 12)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(height: 2, color: const Color(0x807A6A45)),
                      const SizedBox(height: 10),
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                        const Text('প্রতিষ্ঠানের নাম: ', style: ink),
                        marked('নাবিয়াদ ডিস্ট্রিবিউশন লিঃ', AppColors.green, bold: true),
                      ]),
                      const Text('ব্যবসার ধরন: পাইকারি বিক্রয়', style: ink),
                      const Text('লাইসেন্স নং: TRAD/DNCC/••••••/2026', style: ink),
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                        const Text('মেয়াদ: ', style: ink),
                        marked('৩০ জুন ২০২৭', AppColors.amber),
                      ]),
                      const Spacer(),
                      for (final f in const [1.0, 0.78, 0.56])
                        FractionallySizedBox(
                          widthFactor: f,
                          child: Container(
                            height: 8,
                            margin: const EdgeInsets.only(top: 8),
                            decoration: BoxDecoration(color: const Color(0xFFE3D9BE), borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          width: 80,
                          height: 80,
                          margin: const EdgeInsets.only(top: 12),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0x999A3B3B), width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedBuilder(
                  animation: _scan,
                  builder: (context, _) => Align(
                    alignment: Alignment(0, -1 + 2 * _scan.value),
                    child: Container(
                      height: 2,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0x005DD8FF), AppColors.cyan, Color(0x005DD8FF)]),
                        boxShadow: [BoxShadow(color: Color(0xAA5DD8FF), blurRadius: 18)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnalysisPanel extends StatefulWidget {
  const _AnalysisPanel({
    super.key,
    required this.item,
    required this.approved,
    required this.onApprove,
    required this.onNotReady,
  });

  final ReviewItem item;
  final bool approved;
  final VoidCallback onApprove;
  final NotReady onNotReady;

  @override
  State<_AnalysisPanel> createState() => _AnalysisPanelState();
}

class _AnalysisPanelState extends State<_AnalysisPanel> {
  late final List<TextEditingController> _controllers = [
    for (final f in widget.item.fields) TextEditingController(text: f.value),
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final t = Theme.of(context).textTheme;
    final weak = item.weakFields;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ConfidenceRing(percent: item.confidence, color: AppColors.violet, label: 'Overall confidence'),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI SUGGESTION', style: t.labelSmall?.copyWith(color: AppColors.violetText)),
                    const SizedBox(height: 2),
                    Text(item.suggestion, style: t.headlineSmall?.copyWith(fontSize: 20)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < item.fields.length; i++) ...[
            Row(
              children: [
                Expanded(child: Text(item.fields[i].label, style: t.labelMedium)),
                Text('${item.fields[i].confidence}%', style: monoStyle.copyWith(color: confidenceColor(item.fields[i].confidence), fontSize: 11)),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _controllers[i],
              enabled: !widget.approved,
              decoration: InputDecoration(
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: item.fields[i].confidence < 80 ? const Color(0x99F5B849) : AppColors.lineStrong,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (weak.isNotEmpty && !widget.approved) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x14F5B849),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x59F5B849)),
              ),
              child: Text(
                '${weak.map((f) => f.label).join(', ')}-এ AI কম নিশ্চিত। Approve করার আগে মিলিয়ে নিন।',
                style: const TextStyle(color: Color(0xFFFBE3B4), fontSize: 13),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text('Files to', style: t.labelMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < item.destination.length; i++) ...[
                _Crumb(text: item.destination[i], last: i == item.destination.length - 1),
                if (i < item.destination.length - 1) const Text('/', style: TextStyle(color: AppColors.dim)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0x99060A14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.line),
            ),
            child: Text(item.newName, style: monoStyle.copyWith(color: AppColors.text)),
          ),
          const SizedBox(height: 16),
          if (widget.approved)
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0x1A3DDC97),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x663DDC97)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded, color: AppColors.green, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text('Filed and verified in Google Drive',
                              style: TextStyle(color: Color(0xFFC6F7E1), fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('sha256 match · original kept where it was', style: monoStyle.copyWith(color: const Color(0xFF8FDDBB), fontSize: 11)),
                  ],
                ),
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                PrimaryButton(label: 'Approve & file', icon: Icons.check_rounded, onPressed: widget.onApprove),
                SecondaryButton(label: 'Change', onPressed: () => widget.onNotReady('Change category')),
                SecondaryButton(label: 'Reject', color: AppColors.red, onPressed: () => widget.onNotReady('Reject')),
              ],
            ),
        ],
      ),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({required this.text, required this.last});

  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: last ? const Color(0x1F5DD8FF) : const Color(0x1494A3FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: last ? const Color(0x665DD8FF) : AppColors.line),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: last ? const Color(0xFFBDEFFF) : AppColors.text)),
    );
  }
}
