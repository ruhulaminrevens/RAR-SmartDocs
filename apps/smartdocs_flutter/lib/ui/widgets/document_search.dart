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
        DocumentHit(d.id, d.fileName, [if (d.space.isNotEmpty) d.space, d.suggestion].join(' · '), true, '${d.newName} ${d.textSnippet}'),
    for (final d in repo.documents())
      DocumentHit(d.id, d.fileName, [if (d.spaceId.isNotEmpty) d.entity, d.docType, d.originalName].join(' · '), false,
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
  final _input = TextEditingController();
  final _focus = FocusNode();
  String _query = '';
  String _filter = 'All';

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    _input.clear();
    setState(() {
      _query = '';
      _filter = 'All';
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final words = normalizeSearch(_query).split(' ');
    final results = _index.where((hit) {
      final matches = switch (_filter) {
        'Pending' => hit.review,
        'Filed' => !hit.review,
        'PDF' => hit.title.toLowerCase().endsWith('.pdf'),
        _ => true,
      };
      return matches && words.every((w) => hit.index.contains(w));
    }).toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Palette.of(context).panelRaised,
      child: SizedBox(width: 640, height: _index.isEmpty ? 240 : 470, child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxHeight < 260 || _index.isEmpty;
        return Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          controller: _input, focusNode: _focus, autofocus: true,
          decoration: InputDecoration(
            hintText: 'Name, category or text',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_query.isNotEmpty || _filter != 'All')
                IconButton(tooltip: 'Clear search', icon: const Icon(Icons.backspace_outlined),
                  onPressed: _clear),
              IconButton(tooltip: 'Close search', icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context)),
            ]),
          ),
          onChanged: (q) => setState(() => _query = q),
          onSubmitted: (_) {
            if (results.isNotEmpty) Navigator.pop(context, results.first);
          },
        )),
        if (_index.isNotEmpty && constraints.maxHeight >= 200)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(children: [
              for (final name in const ['All','Pending','Filed','PDF'])
                Padding(padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(name),
                    showCheckmark: false,
                    selected: _filter == name,
                    selectedColor: Palette.of(context).selection,
                    onSelected: (selected) => setState(() => _filter = selected ? name : 'All'),
                  )),
            ]),
          ),
        const Divider(height: 1),
        Expanded(child: results.isEmpty
          ? Center(child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(_index.isEmpty ? Icons.folder_outlined : Icons.search_off, size: 32),
                const SizedBox(height: Space.sm),
                Text(_index.isEmpty ? 'Add files to start searching' : 'No matching documents',
                    style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
                if (_index.isNotEmpty)
                  TextButton(onPressed: _clear, child: const Text('Show all documents')),
              ]),
            ))
          : ListView.builder(
              itemCount: results.length,
              itemBuilder: (context, i) {
                final hit = results[i];
                return ListTile(
                  leading: Icon(hit.review ? Icons.fact_check_outlined : Icons.description_outlined,
                      color: hit.review ? Palette.of(context).amber : Palette.of(context).accent),
                  title: Text(hit.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(hit.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(hit.review ? 'Review' : 'Vault'),
                  onTap: () => Navigator.pop(context, hit),
                );
              },
            )),
        if (!compact) Padding(padding: const EdgeInsets.all(14),
          child: Text('${results.length} results · ${widget.repository.workspace.name}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
        ]);
      })),
    );
  }
}
