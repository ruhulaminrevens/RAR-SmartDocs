import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../theme/tokens.dart';

String normalizeSearch(String value) => value.toLowerCase()
    .replaceAllMapped(RegExp('[০-৯]'), (m) => (m[0]!.codeUnitAt(0) - 0x09e6).toString())
    .replaceAll(RegExp(r'[\s_./-]+'), ' ').trim();

class DocumentHit {
  DocumentHit(this.id, this.title, this.subtitle, this.review, String extra)
      : index = normalizeSearch('$title $subtitle $extra');

  final String id;
  final String title;
  final String subtitle;
  final bool review;
  final String index;

  static List<DocumentHit> from(DocumentRepository repo) => [
    for (final d in repo.reviewQueue())
      if (d.decision == Decision.waiting)
        DocumentHit(d.id, d.fileName, d.suggestion, true, '${d.newName} ${d.textSnippet}'),
    for (final d in repo.documents())
      DocumentHit(d.id, d.fileName, '${d.docType} · ${d.originalName}', false,
          '${d.entity} ${d.folderKey} ${d.searchText} ${d.expires}'),
  ];
}

class DocumentSearch extends StatefulWidget {
  const DocumentSearch({super.key, required this.repository});
  final DocumentRepository repository;

  @override
  State<DocumentSearch> createState() => _DocumentSearchState();
}

class _DocumentSearchState extends State<DocumentSearch> {
  late final _index = DocumentHit.from(widget.repository);
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = normalizeSearch(_query).split(' ');
    final results = _index.where((hit) => words.every((w) => hit.index.contains(w))).toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Palette.of(context).panelRaised,
      child: SizedBox(width: 640, height: 470, child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Name, category or text',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(tooltip: 'Close search', icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context)),
          ),
          onChanged: (q) => setState(() => _query = q),
          onSubmitted: (_) {
            if (results.isNotEmpty) Navigator.pop(context, results.first);
          },
        )),
        const Divider(height: 1),
        Expanded(child: results.isEmpty
          ? Center(child: Text(_index.isEmpty ? 'Add documents to start searching' : 'No matching documents'))
          : ListView.builder(
              itemCount: results.length,
              itemBuilder: (context, i) {
                final hit = results[i];
                return ListTile(
                  leading: Icon(hit.review ? Icons.fact_check_outlined : Icons.description_outlined,
                      color: hit.review ? Palette.of(context).amber : Palette.of(context).cyan),
                  title: Text(hit.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(hit.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(hit.review ? 'Review' : 'Vault'),
                  onTap: () => Navigator.pop(context, hit),
                );
              },
            )),
        Padding(padding: const EdgeInsets.all(14),
          child: Text('${results.length} results · ${widget.repository.workspace.name}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
      ])),
    );
  }
}
