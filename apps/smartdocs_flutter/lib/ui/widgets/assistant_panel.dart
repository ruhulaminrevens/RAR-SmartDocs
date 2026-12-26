import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../domain/assistant.dart';
import '../../theme/tokens.dart';
import 'document_search.dart';

/// What the assistant may read of the repository that is open. Built on
/// each opening, so it always shows the vault as it is now.
AssistantFacts assistantFacts(DocumentRepository repo) {
  final byCode = {for (final c in repo.categories) c.code: c};
  final storage = repo.storage();
  return AssistantFacts(
    vault: repo.workspace.name,
    sample: repo.isSample,
    waiting: repo.waitingCount,
    cloudName: storage.provider,
    cloudConnected: storage.connected,
    inCloud: storage.inCloud,
    waitingForCloud: storage.waitingForCloud,
    renewals: [for (final r in repo.renewals()) AssistantRenewal(title: r.title, company: r.entity, daysLeft: r.daysLeft)],
    docs: [
      for (final d in repo.documents())
        AssistantDoc(
          id: d.id,
          title: d.fileName,
          category: d.docType,
          categoryBn: byCode[d.categoryCode]?.bn ?? '',
          company: d.spaceId.isNotEmpty ? d.entity : '',
          folder: d.folderKey,
          expiry: d.expiryDate,
          expiresText: d.expires,
          text: d.searchText,
        ),
      for (final r in repo.reviewQueue())
        if (r.decision == Decision.waiting)
          AssistantDoc(
            id: r.id,
            title: r.fileName,
            category: r.suggestion,
            categoryBn: byCode[r.categoryCode]?.bn ?? '',
            company: r.space,
            expiry: r.expiry,
            review: true,
            text: '${r.newName} ${r.textSnippet}',
          ),
    ],
  );
}

class _Line {
  _Line(this.text, {this.me = false, this.docs = const []});
  final String text;
  final bool me;
  final List<AssistantDoc> docs;
}

/// The assistant's chat window. Pops with a [DocumentHit] when the person
/// opens a document from an answer.
class AssistantPanel extends StatefulWidget {
  const AssistantPanel({super.key, required this.repository});
  final DocumentRepository repository;

  @override
  State<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<AssistantPanel> {
  late final _bot = DocAssistant(assistantFacts(widget.repository));
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final _lines = <_Line>[
    _Line('আমি এই vault-এর assistant। কোন document কোথায়, কোনটার মেয়াদ শেষ হচ্ছে, জিজ্ঞেস করুন। '
        'সব উত্তর এই device-এ তৈরি হয়, কিছু বাইরে যায় না, আর window বন্ধ করলে chat মুছে যায়।'),
  ];

  static const _chips = [
    ('Expiring', 'কোনটার মেয়াদ শেষ হচ্ছে?'),
    ('Review', 'Review-এ কয়টা file আছে?'),
    ('Cloud', 'Cloud-এ সব copy গেছে?'),
    ('Count', 'মোট কয়টা document আছে?'),
    ('Help', 'কী কী পারো?'),
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _ask(String text) {
    final q = text.trim();
    if (q.isEmpty) return;
    final reply = _bot.answer(q);
    setState(() {
      _lines
        ..add(_Line(q, me: true))
        ..add(_Line(reply.text, docs: reply.docs));
    });
    _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _open(AssistantDoc d) {
    Navigator.pop(context, DocumentHit(d.id, d.title, d.category, d.review, ''));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: p.panelRaised,
      child: SizedBox(
        width: 520,
        height: 560,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 6),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, color: p.accent, size: 20),
              const SizedBox(width: Space.sm),
              Expanded(child: Text('Assistant · ${widget.repository.workspace.name}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium)),
              IconButton(tooltip: 'Close assistant', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _lines.length,
              itemBuilder: (context, i) {
                final l = _lines[i];
                return Align(
                  alignment: l.me ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    constraints: const BoxConstraints(maxWidth: 420),
                    decoration: BoxDecoration(
                      color: l.me ? p.selection : p.wash,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SelectableText(l.text, style: text.bodyMedium),
                      for (final d in l.docs)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: TextButton.icon(
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
                            onPressed: () => _open(d),
                            icon: Icon(d.review ? Icons.fact_check_outlined : Icons.description_outlined, size: 18),
                            label: Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                    ]),
                  ),
                );
              },
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(children: [
              for (final (label, question) in _chips)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(label: Text(label), onPressed: () => _ask(question)),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: TextField(
              controller: _input,
              autofocus: true,
              textInputAction: TextInputAction.send,
              decoration: InputDecoration(
                hintText: 'যেমন: passport কোথায়?',
                suffixIcon: IconButton(tooltip: 'Send', icon: const Icon(Icons.send_rounded), onPressed: () => _ask(_input.text)),
              ),
              onSubmitted: _ask,
            ),
          ),
        ]),
      ),
    );
  }
}
