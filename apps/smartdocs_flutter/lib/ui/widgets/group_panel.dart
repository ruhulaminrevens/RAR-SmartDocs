import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../data/team_sync.dart';
import '../../theme/tokens.dart';
import 'common.dart';

/// "All companies": one search box and one expiry list across every team
/// vault (sister company) of the signed-in person.
class GroupPanel extends StatefulWidget {
  const GroupPanel({super.key, required this.live, required this.onOpen, this.now});

  final LiveRepository live;
  final void Function(String spaceId, String docId) onOpen;
  final DateTime Function()? now;

  @override
  State<GroupPanel> createState() => _GroupPanelState();
}

class _GroupPanelState extends State<GroupPanel> {
  final _query = TextEditingController();
  late Future<List<GroupHit>> _renewals = widget.live.groupRenewals();
  Future<List<GroupHit>>? _results;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    final q = _query.text.trim();
    setState(() => _results = q.length < 2 ? null : widget.live.groupSearch(q));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = Palette.of(context);
    final today = (widget.now ?? DateTime.now)();
    Widget row(GroupHit h, {bool expiry = false}) {
      final days = h.expires == null
          ? null
          : DateTime(h.expires!.year, h.expires!.month, h.expires!.day)
              .difference(DateTime(today.year, today.month, today.day))
              .inDays;
      return InkWell(
        onTap: () => widget.onOpen(h.spaceId, h.docId),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(children: [
            IconTile(icon: expiry ? Icons.schedule_outlined : Icons.description_outlined, size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(h.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${h.company} · ${h.type}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ]),
            ),
            if (expiry && days != null)
              StatusChip(
                tone: days <= 15 ? Tone.error : Tone.review,
                label: days < 0 ? 'Expired' : '$days days',
              ),
          ]),
        ),
      );
    }

    Widget list(Future<List<GroupHit>> future, String empty, {bool expiry = false}) => FutureBuilder<List<GroupHit>>(
          future: future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(minHeight: 2, color: p.accent, backgroundColor: Colors.transparent),
              );
            }
            if (snap.hasError) {
              return Text('সব company-র তালিকা আনা যায়নি। Internet দেখে আবার চেষ্টা করুন।', style: t.bodySmall);
            }
            final hits = snap.data ?? const [];
            if (hits.isEmpty) return Text(empty, style: t.bodySmall);
            return Column(children: [for (final h in hits.take(8)) row(h, expiry: expiry)]);
          },
        );

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.hub_outlined, color: p.accent),
          const SizedBox(width: 10),
          Expanded(child: Text('All companies', style: t.titleLarge)),
          Text('${widget.live.teamCount}টা company', style: t.bodySmall),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            hintText: 'সব company-তে খুঁজুন: নাম, BIN, license…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(tooltip: 'Search all companies', icon: const Icon(Icons.arrow_forward_rounded), onPressed: _search),
          ),
        ),
        if (_results case final r?) ...[
          const SizedBox(height: 8),
          list(r, 'কোনো company-তে মেলেনি।'),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Renewals in 90 days', style: t.titleMedium)),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: () => setState(() => _renewals = widget.live.groupRenewals()),
          ),
        ]),
        list(_renewals, 'আগামী ৯০ দিনে কোনো company-র নথির মেয়াদ শেষ হচ্ছে না।', expiry: true),
      ]),
    );
  }
}
