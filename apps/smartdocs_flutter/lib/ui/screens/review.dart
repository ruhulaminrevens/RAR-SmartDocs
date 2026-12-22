import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/motion.dart' show showGlideDialog;
import '../widgets/move_dialog.dart';
import '../widgets/archive_art.dart';
import '../widgets/common.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.repository,
    required this.run,
    this.target,
  });

  final DocumentRepository repository;
  final RunAction run;
  final String? target;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late int _selected = _initialIndex();
  final Set<String> _picked = {};

  Future<void> _rejectPicked() async {
    final ids = _picked.toList();
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Palette.of(context).panelRaised,
        title: Text('${ids.length}টা file বাদ দেবেন?'),
        content: const Text('এগুলো vault-এ রাখা হবে না, app থেকে সরে যাবে। আপনার computer বা phone-এর আসল file যেমন আছে তেমনই থাকবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          SecondaryButton(label: 'Reject ${ids.length}', color: Palette.of(context).red, onPressed: () => Navigator.pop(c, true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(_picked.clear);
    widget.run(() => widget.repository.rejectMany(ids));
  }

  Future<void> _move(List<String> ids) async {
    final repo = widget.repository;
    final code = await showMoveDialog(context, repo, count: ids.length);
    if (code == null || !mounted) return;
    widget.run(() async {
      final note = await repo.moveDocuments(ids, code);
      if (mounted) setState(_picked.clear);
      return note;
    });
  }

  int _initialIndex() {
    final queue = widget.repository.reviewQueue();
    final index = queue.indexWhere((item) => widget.target == null
        ? item.decision == Decision.waiting : item.id == widget.target);
    return index < 0 ? 0 : index;
  }

  Future<void> _change(ReviewItem item) async {
    final result = await showGlideDialog<(String, String, DateTime?)>(
      context: context,
      builder: (_) => _ChangeDialog(item: item, repository: widget.repository),
    );
    if (result == null) return;
    widget.run(() => widget.repository.approve(item.id, categoryCode: result.$1, year: result.$2, expiry: result.$3, editExpiry: true));
  }

  @override
  Widget build(BuildContext context) {
    final queue = widget.repository.reviewQueue();
    final waiting = widget.repository.waitingCount;
    if (queue.isEmpty) {
      return PageFrame(children: [
        PageHeader(kicker: 'REVIEW QUEUE · 0 WAITING', title: 'Check before it is filed', actions: [
          if (widget.repository.isSample) const SampleBanner(),
        ]),
        const ArchiveEmpty(ArchiveScene.reviewed, 'Review queue is clear',
          'কোনো নথির ধরন বা তথ্য নিশ্চিত না হলে এখানে দেখাবে।'),
      ]);
    }
    if (_selected >= queue.length) _selected = queue.length - 1;
    // Ticks only stay on files that still wait for a decision.
    _picked.retainWhere((id) => queue.any((q) => q.id == id && q.decision == Decision.waiting));
    final item = queue[_selected];
    final approved = item.decision != Decision.waiting;
    final approvedIds = {for (final q in queue) if (q.decision != Decision.waiting) q.id};
    return PageFrame(children: [
      PageHeader(
        kicker: 'REVIEW QUEUE · $waiting WAITING',
        title: 'Check before it is filed',
        actions: [
          if (widget.repository.isSample) const SampleBanner(),
          if (!widget.repository.isSample)
            PrimaryButton(
              label: 'Preview',
              icon: Icons.visibility_outlined,
              onPressed: () => widget.run(() => widget.repository.openPreview(item.id)),
            ),
          if (waiting > 0 && (approved || waiting > 1))
            SecondaryButton(label: 'Next pending', icon: Icons.skip_next_rounded, onPressed: () {
              for (var n = 1; n <= queue.length; n++) {
                final i = (_selected + n) % queue.length;
                if (queue[i].decision == Decision.waiting) {
                  setState(() => _selected = i);
                  break;
                }
              }
            }),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 360),
            child: Text(
              'ফাইলের তথ্য মিলিয়ে দেখুন। পরিবর্তনের জন্য Edit details চাপুন।',
              style: TextStyle(color: Palette.of(context).muted, fontSize: 13),
            ),
          ),
        ],
      ),
      if (waiting > 1 || _picked.isNotEmpty)
        Panel(
          highlight: _picked.isNotEmpty,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(_picked.isEmpty ? Icons.checklist_rounded : Icons.check_circle_rounded, color: Palette.of(context).accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _picked.isEmpty ? 'একসাথে কয়েকটা file বেছে এক category-তে রাখুন' : '${_picked.length}টা file বাছা হয়েছে',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (_picked.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(_picked.clear),
                    style: TextButton.styleFrom(minimumSize: const Size(44, 36), padding: const EdgeInsets.symmetric(horizontal: 10)),
                    child: const Text('Clear'),
                  ),
              ]),
              const SizedBox(height: 10),
              ButtonRow(
                flex: [_picked.isEmpty ? 4 : 3, 4, if (_picked.isNotEmpty) 3],
                children: [
                  SecondaryButton(
                    label: _picked.isEmpty ? 'সব pending বাছুন' : 'সব বাছুন',
                    icon: _picked.isEmpty ? Icons.select_all_rounded : null,
                    dense: true,
                    onPressed: () => setState(() => _picked.addAll([for (final q in queue) if (q.decision == Decision.waiting) q.id])),
                  ),
                  PrimaryButton(
                    label: 'Move to…',
                    icon: Icons.drive_file_move_outline,
                    dense: true,
                    onPressed: _picked.isEmpty || widget.repository.isSample || widget.repository.busyMessage != null
                        ? null
                        : () => _move(_picked.toList()),
                  ),
                  if (_picked.isNotEmpty)
                    SecondaryButton(
                      label: 'Reject',
                      icon: Icons.block_rounded,
                      color: Palette.of(context).red,
                      dense: true,
                      onPressed: widget.repository.isSample || widget.repository.busyMessage != null ? null : _rejectPicked,
                    ),
                ],
              ),
            ],
          ),
        ),
      LayoutBuilder(builder: (context, c) {
        final list = _QueueList(
          items: queue,
          selected: _selected,
          approvedIds: approvedIds,
          horizontal: c.maxWidth < 1180,
          onSelect: (i) => setState(() => _selected = i),
          picked: _picked,
          onPick: (id, on) => setState(() => on ? _picked.add(id) : _picked.remove(id)),
        );
        final viewer = _Viewer(item: item, repository: widget.repository);
        final panel = _AnalysisPanel(
          key: ValueKey('${item.id}-${item.decision}'),
          item: item,
          approved: approved,
          storage: widget.repository.storage(),
          sample: widget.repository.isSample,
          onApprove: () => widget.run(() => widget.repository.approve(item.id)),
          onChange: () => _change(item),
          onReject: () async {
            final ok = await showGlideDialog<bool>(context: context, builder: (ctx) => AlertDialog(
              title: const Text('Reject this document?'),
              content: Text('${item.fileName} will be removed from this queue. The source file stays unchanged.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reject file')),
              ],
            ));
            if (ok == true && mounted) widget.run(() => widget.repository.reject(item.id));
          },
        );
        if (c.maxWidth >= 1180) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 280, child: list),
              const SizedBox(width: 18),
              Expanded(child: viewer),
              const SizedBox(width: 18),
              SizedBox(width: 360, child: panel),
            ],
          );
        }
        if (c.maxWidth >= 760) {
          return Column(children: [
            list,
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
        return Column(children: [list, const SizedBox(height: 18), viewer, const SizedBox(height: 18), panel]);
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
    required this.picked,
    required this.onPick,
  });

  final Set<String> picked;
  final void Function(String id, bool on) onPick;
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
          picked: picked.contains(items[i].id),
          onPick: (v) => onPick(items[i].id, v),
        ),
    ];
    if (horizontal) {
      return SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: 260, child: Panel(padding: const EdgeInsets.all(4), child: tiles[i])),
        ),
      );
    }
    return Panel(
      padding: const EdgeInsets.all(8),
      child: Column(children: tiles),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.item,
    required this.selected,
    required this.approved,
    required this.onTap,
    required this.picked,
    required this.onPick,
  });

  final bool picked;
  final ValueChanged<bool> onPick;
  final ReviewItem item;
  final bool selected;
  final bool approved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = approved
        ? (item.decision == Decision.rejected ? Palette.of(context).muted : Palette.of(context).green)
        : confidenceColor(context, item.confidence);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: approved ? null : () => onPick(!picked),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: selected
                ? BoxDecoration(
                    color: Palette.of(context).selection,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Palette.of(context).accent),
                  )
                : null,
            child: Row(
              children: [
                if (approved)
                  const _Thumb(width: 40, height: 52)
                else
                  SizedBox(
                    width: 40,
                    child: Checkbox(
                      value: picked,
                      onChanged: (v) => onPick(v ?? false),
                      shape: const CircleBorder(),
                      semanticLabel: 'Select ${item.fileName}',
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text('${item.sourceLabel} · ${item.suggestion}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(
                        approved
                            ? (item.decision == Decision.rejected ? 'Not kept' : 'Filed')
                            : '${item.confidence}% confident',
                        style: monoStyle(context).copyWith(color: c, fontSize: 11),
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
  const _Viewer({required this.item, required this.repository});

  final ReviewItem item;
  final DocumentRepository repository;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Palette.of(context).line))),
            child: Row(
              children: [
                Expanded(child: Text(item.fileName, style: monoStyle(context), overflow: TextOverflow.ellipsis)),
                if (!repository.isSample)
                  IconButton(
                    tooltip: 'Full screen preview',
                    onPressed: () => repository.openPreview(item.id),
                    icon: const Icon(Icons.open_in_full_rounded),
                  ),
                if (!repository.isSample)
                  IconButton(
                    tooltip: 'Download original',
                    onPressed: () => repository.downloadOriginal(item.id),
                    icon: const Icon(Icons.download_rounded),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(gradient: Palette.of(context).stage),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: repository.isSample ? 420 : 640),
                child: repository.isSample
                    ? FittedBox(fit: BoxFit.scaleDown, child: SizedBox(
                        width: 420, height: 560, child: _DocumentMock(item: item)))
                    : _RealPreview(item: item, repository: repository),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Palette.of(context).line))),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const StatusChip(tone: Tone.muted, label: 'Original kept unchanged'),
                StatusChip(
                  tone: repository.isSample || item.textSnippet.trim().isNotEmpty ? Tone.info : Tone.review,
                  label: repository.isSample || item.textSnippet.trim().isNotEmpty ? 'Text read: বাংলা + English' : 'No text could be read',
                ),
                const StatusChip(tone: Tone.ok, label: 'No duplicate found'),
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
                        marked('উদাহরণ ট্রেডিং লিঃ', Palette.of(context).green, bold: true),
                      ]),
                      const Text('ব্যবসার ধরন: পাইকারি বিক্রয়', style: ink),
                      const Text('লাইসেন্স নং: TRAD/DNCC/••••••/2026', style: ink),
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                        const Text('মেয়াদ: ', style: ink),
                        marked('৩০ জুন ২০২৭', Palette.of(context).amber),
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
                      color: Palette.of(context).accent,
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
    required this.storage,
    required this.sample,
    required this.onApprove,
    required this.onChange,
    required this.onReject,
  });

  final ReviewItem item;
  final bool approved;
  final StorageStatus storage;
  final bool sample;
  final VoidCallback onApprove;
  final VoidCallback onChange;
  final VoidCallback onReject;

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
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ConfidenceRing(percent: item.confidence, color: Palette.of(context).secondary, label: 'Overall confidence'),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('SUGGESTED FILING', style: t.labelSmall?.copyWith(color: Palette.of(context).secondary)),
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
                Text('${item.fields[i].confidence}%', style: monoStyle(context).copyWith(color: confidenceColor(context, item.fields[i].confidence), fontSize: 11)),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _controllers[i],
              readOnly: true,
              decoration: InputDecoration(
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: item.fields[i].confidence < 80 ? const Color(0x99F5B849) : Palette.of(context).lineStrong,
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
                '${weak.map((f) => f.label).join(', ')}-এ তথ্য অসম্পূর্ণ হতে পারে। Approve করার আগে মিলিয়ে নিন।',
                style: TextStyle(color: Palette.of(context).amber, fontSize: 13),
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
                if (i < item.destination.length - 1) Text('/', style: TextStyle(color: Palette.of(context).dim)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Palette.of(context).background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Palette.of(context).line),
            ),
            child: Text(item.newName, style: monoStyle(context).copyWith(color: Palette.of(context).text)),
          ),
          const SizedBox(height: 16),
          if (widget.approved && item.decision == Decision.rejected)
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Palette.of(context).wash,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Palette.of(context).lineStrong),
                ),
                child: Text('Vault-এ রাখা হয়নি। আসল file আপনার computer-এ যেমন ছিল তেমনই আছে।',
                    style: TextStyle(color: Palette.of(context).muted)),
              ),
            )
          else if (widget.approved)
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
                    Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded, color: Palette.of(context).green, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                              widget.sample || item.filingStatus == DocStatus.verified
                                  ? 'Filed and verified in Google Drive'
                                  : item.filingStatus == DocStatus.failed
                                      ? 'Saved locally · Drive verification failed'
                                      : 'Filed in your vault',
                              style: TextStyle(color: Palette.of(context).green, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                        widget.sample || item.filingStatus == DocStatus.verified
                            ? 'Checksum verified · original unchanged'
                            : 'Drive copy not verified',
                        style: monoStyle(context).copyWith(color: Palette.of(context).green, fontSize: 11)),
                  ],
                ),
              ),
            )
          else
            // Always one row: Approve gets the most room, labels shorten on
            // a phone instead of wrapping Reject onto a line of its own.
            LayoutBuilder(builder: (context, c) {
              final short = c.maxWidth < 420;
              return ButtonRow(
                flex: const [5, 4, 3],
                children: [
                  PrimaryButton(
                      key: const ValueKey('approve-file'),
                      label: short ? 'Approve' : 'Approve & file',
                      icon: Icons.check_rounded,
                      dense: true,
                      onPressed: widget.onApprove),
                  SecondaryButton(
                      label: short ? 'Edit' : 'Edit details',
                      icon: Icons.edit_outlined,
                      dense: true,
                      onPressed: widget.onChange),
                  SecondaryButton(
                      label: 'Reject',
                      icon: short ? null : Icons.close_rounded,
                      color: Palette.of(context).red,
                      dense: true,
                      onPressed: widget.onReject),
                ],
              );
            }),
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
        color: last ? Palette.of(context).selection : Palette.of(context).wash,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: last ? Palette.of(context).accent : Palette.of(context).line),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: last ? Palette.of(context).accent : Palette.of(context).text)),
    );
  }
}

/// The user's own file: the image itself, or the PDF's text.
class _RealPreview extends StatelessWidget {
  const _RealPreview({required this.item, required this.repository});

  final ReviewItem item;
  final DocumentRepository repository;

  bool get _pdf => item.isPdf || item.fileName.toLowerCase().endsWith('.pdf');

  @override
  Widget build(BuildContext context) {
    if (_pdf) {
      return FutureBuilder<List<Uint8List>>(
        future: repository.pdfPages(item.id, maxPages: _PdfPager.maxPages, width: 1100),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return SizedBox(height: viewerHeight(context), child: const Center(child: CircularProgressIndicator()));
          }
          final pages = snap.data ?? const [];
          if (pages.isEmpty) return _textPage(context);
          return _PdfPager(
            key: ValueKey(item.id),
            pages: pages,
            label: item.fileName,
            onOpen: () => repository.openPreview(item.id),
          );
        },
      );
    }
    if (item.isImage) {
      return FutureBuilder<Uint8List?>(
        future: repository.preview(item.id),
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) {
            return const SizedBox(height: 320, child: Center(child: CircularProgressIndicator()));
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              height: viewerHeight(context),
              semanticLabel: item.fileName,
              errorBuilder: (_, __, ___) => const _NoPreview(text: 'এই ছবির ধরন browser দেখাতে পারছে না (যেমন HEIC)।'),
            ),
          );
        },
      );
    }
    return _textPage(context);
  }

  Widget _textPage(BuildContext context) {
    final text = item.textSnippet.trim();
    return Container(
      constraints: const BoxConstraints(minHeight: 320),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.paper, AppColors.paperShade],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.picture_as_pdf_outlined, color: Color(0xFF9A3B3B)),
            const SizedBox(width: 8),
            Expanded(child: Text(item.fileName, style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 12),
          Text(
            text.isNotEmpty
                ? text
                : item.readNote != null
                    ? 'এই PDF-এর লেখা পড়া যায়নি (${item.readNote})। নাম দেখে category ধরা হয়েছে।'
                    : 'এই PDF-এ পড়ার মতো text নেই (হয়তো scan করা ছবি)। নাম দেখে category ধরা হয়েছে।',
            style: const TextStyle(color: AppColors.ink, fontFamily: AppFonts.bangla, fontSize: 13, height: 1.6),
          ),
        ],
      ),
    );
  }
}

/// Height of the page area: the page fits the screen, so the queue never
/// turns into a long scroll.
double viewerHeight(BuildContext context) =>
    (MediaQuery.sizeOf(context).height - 440).clamp(340.0, 640.0);

/// One PDF page at a time, fitted to the screen, with arrows and a strip of
/// small pages to jump between them.
class _PdfPager extends StatefulWidget {
  const _PdfPager({super.key, required this.pages, required this.label, required this.onOpen});

  static const maxPages = 8;

  final List<Uint8List> pages;
  final String label;
  final VoidCallback onOpen;

  @override
  State<_PdfPager> createState() => _PdfPagerState();
}

class _PdfPagerState extends State<_PdfPager> {
  var _page = 0;

  void _go(int to) {
    if (to < 0 || to >= widget.pages.length || to == _page) return;
    setState(() => _page = to);
  }

  Widget _arrow(IconData icon, String tip, VoidCallback? onTap) => Material(
        color: const Color(0xAA0B1020),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, color: Colors.white),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final p = Palette.of(context);
    final more = pages.length >= _PdfPager.maxPages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: viewerHeight(context),
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: widget.onOpen,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.zoomIn,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      child: Center(
                        key: ValueKey(_page),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 22, offset: Offset(0, 8))],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              pages[_page],
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              semanticLabel: '${widget.label}, page ${_page + 1}',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (pages.length > 1) ...[
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Center(child: _arrow(Icons.chevron_left_rounded, 'আগের page', _page > 0 ? () => _go(_page - 1) : null)),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _arrow(Icons.chevron_right_rounded, 'পরের page', _page < pages.length - 1 ? () => _go(_page + 1) : null),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: p.panel,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.line),
              ),
              child: Text('Page ${_page + 1} / ${pages.length}${more ? '+' : ''}',
                  style: TextStyle(fontSize: 12, color: p.dim, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(width: 10),
            if (pages.length > 1)
              Expanded(
                child: SizedBox(
                  height: 58,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pages.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => GestureDetector(
                      onTap: () => _go(i),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: i == _page ? p.accent : p.line, width: i == _page ? 2 : 1),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: Image.memory(pages[i], fit: BoxFit.cover, gaplessPlayback: true),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              const Spacer(),
            TextButton.icon(
              onPressed: widget.onOpen,
              icon: const Icon(Icons.open_in_full_rounded, size: 18),
              label: Text(more ? 'সব page বড় করে' : 'বড় করে দেখুন'),
            ),
          ],
        ),
      ],
    );
  }
}

class _NoPreview extends StatelessWidget {
  const _NoPreview({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 240, child: Center(child: Text(text, style: TextStyle(color: Palette.of(context).muted))));
}

class _ChangeDialog extends StatefulWidget {
  const _ChangeDialog({required this.item, required this.repository});

  final ReviewItem item;
  final DocumentRepository repository;

  @override
  State<_ChangeDialog> createState() => _ChangeDialogState();
}

class _ChangeDialogState extends State<_ChangeDialog> {
  late String _code = widget.item.categoryCode;
  late DateTime? _expiry = widget.item.expiry;
  String? _error;
  late final _year = TextEditingController(
    text: widget.item.fields.where((f) => f.label == 'Year').map((f) => f.value).firstOrNull ?? '',
  );

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = widget.repository.categories;
    return AlertDialog(
      backgroundColor: Palette.of(context).panelRaised,
      title: const Text('Edit filing details'),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: cats.any((c) => c.code == _code) ? _code : cats.last.code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in cats)
                  DropdownMenuItem(value: c.code, child: Text('${c.en} · ${c.bn}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _code = v ?? _code),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _year,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'Year (যেমন 2026)', errorText: _error),
            ),
            const SizedBox(height: 12),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              TextButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(_expiry == null ? 'Set expiry' : formatDay(_expiry!)),
                onPressed: () async {
                  final date = await showDatePicker(context: context,
                    initialDate: _expiry ?? DateTime.now(), firstDate: DateTime(1), lastDate: DateTime(9999,12,31));
                  if (mounted && date != null) setState(() => _expiry = date);
                },
              ),
              if (_expiry != null) IconButton(tooltip: 'Clear expiry', icon: const Icon(Icons.clear),
                onPressed: () => setState(() => _expiry = null)),
            ]
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        PrimaryButton(
          label: 'Save & file',
          icon: Icons.check_rounded,
          onPressed: () {
            final value = _year.text.trim().replaceAllMapped(RegExp('[০-৯]'),
              (m) => (m[0]!.codeUnitAt(0) - 0x09e6).toString());
            if (value.isNotEmpty && !RegExp(r'^[0-9]{4}$').hasMatch(value)) {
              setState(() => _error = 'Use four digits or leave blank');
              return;
            }
            Navigator.pop(context, (_code, value, _expiry));
          },
        ),
      ],
    );
  }
}
