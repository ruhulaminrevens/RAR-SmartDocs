import 'package:flutter/material.dart';

import '../../data/repository.dart';
import '../../domain/categories.dart';
import '../../theme/tokens.dart';
import 'common.dart';
import 'motion.dart';

/// Asks where [count] documents should go: any category of this vault, or a
/// new one typed here. Returns the chosen category code, or null.
Future<String?> showMoveDialog(BuildContext context, DocumentRepository repository, {required int count, String? current}) =>
    showGlideDialog<String>(
      context: context,
      builder: (_) => _MoveDialog(repository: repository, count: count, current: current),
    );

class _MoveDialog extends StatefulWidget {
  const _MoveDialog({required this.repository, required this.count, this.current});

  final DocumentRepository repository;
  final int count;
  final String? current;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  final _query = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _create() {
    final r = widget.repository.createCategory(_query.text);
    if (r.category != null) {
      Navigator.of(context).pop(r.category!.code);
    } else {
      setState(() => _error = r.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final q = _query.text.trim().toLowerCase();
    final mine = {for (final c in widget.repository.customCategories) c.code};
    final all = widget.repository.categories
        .where((c) => q.isEmpty || c.en.toLowerCase().contains(q) || c.bn.contains(q) || c.keywords.any((k) => k.contains(q)))
        .toList();
    final exact = widget.repository.categories.any((c) => c.en.toLowerCase() == q || c.bn == _query.text.trim());
    final width = MediaQuery.sizeOf(context).width;
    return AlertDialog(
      backgroundColor: p.panelRaised,
      title: Text(widget.count == 1 ? 'Move to category' : 'Move ${widget.count} files'),
      content: SizedBox(
        width: width < 560 ? width - 48 : 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Category খুঁজুন অথবা নতুন নাম লিখুন',
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) {
                if (all.length == 1) {
                  Navigator.of(context).pop(all.first.code);
                } else if (q.isNotEmpty && !exact) {
                  _create();
                }
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: p.red, fontSize: 12.5)),
            ],
            if (q.length >= 2 && !exact) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: PrimaryButton(
                  label: 'নতুন category: "${_query.text.trim()}"',
                  icon: Icons.create_new_folder_outlined,
                  onPressed: _create,
                ),
              ),
            ],
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: all.length,
                itemBuilder: (context, i) {
                  final c = all[i];
                  final here = c.code == widget.current;
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: Icon(
                      mine.contains(c.code)
                          ? Icons.folder_special_outlined
                          : c.code == otherCode
                              ? Icons.folder_open_outlined
                              : Icons.folder_outlined,
                      color: here ? p.accent : p.muted,
                      size: 20,
                    ),
                    title: Text(c.en, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: c.bn != c.en ? Text(c.bn, style: TextStyle(color: p.dim, fontSize: 12)) : null,
                    trailing: here
                        ? Text('এখন এখানে', style: TextStyle(color: p.accent, fontSize: 12))
                        : c.restricted
                            ? Icon(Icons.lock_outline_rounded, size: 15, color: p.dim)
                            : null,
                    onTap: () => Navigator.of(context).pop(c.code),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      ],
    );
  }
}
