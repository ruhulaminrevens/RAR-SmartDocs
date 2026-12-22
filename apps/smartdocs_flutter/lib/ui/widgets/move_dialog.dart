import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../domain/categories.dart';
import '../../theme/tokens.dart';
import 'common.dart';
import 'motion.dart';
import 'pictures.dart';

/// Where the person wants documents to go: a category of this vault, or
/// another vault (company) on this device.
class MoveChoice {
  const MoveChoice.category(String this.category) : space = null;
  const MoveChoice.vault(VaultSpace this.space) : category = null;

  final String? category;
  final VaultSpace? space;
}

/// Asks where the documents [ids] should go: any category of this vault, a new
/// one typed here, or another company. [company] opens the company list first.
Future<MoveChoice?> showMoveDialog(BuildContext context, DocumentRepository repository,
        {required List<String> ids, String? current, bool company = false}) =>
    showGlideDialog<MoveChoice>(
      context: context,
      builder: (_) => _MoveDialog(repository: repository, ids: ids, current: current, company: company),
    );

/// Does what [showMoveDialog] returned.
Future<String?> applyMove(DocumentRepository repository, List<String> ids, MoveChoice choice) async {
  final space = choice.space;
  if (space != null) return repository is LiveRepository ? repository.moveToVault(ids, space.id) : null;
  return repository.moveDocuments(ids, choice.category!);
}

class _MoveDialog extends StatefulWidget {
  const _MoveDialog({required this.repository, required this.ids, required this.company, this.current});

  final DocumentRepository repository;
  final List<String> ids;
  final String? current;
  final bool company;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  final _query = TextEditingController();
  String? _error;
  late bool _company = widget.company || _home == null;

  /// The vault the documents are in, whose categories are offered. Null when
  /// they come from several vaults, which share no categories.
  late final DocumentRepository? _home = switch (widget.repository) {
    final LiveRepository live => live.ownerOf(widget.ids),
    final other => other,
  };

  /// The other companies and personal vaults on this device.
  List<VaultSpace> get _vaults {
    final repo = widget.repository;
    return repo is LiveRepository ? repo.moveTargetsFor(widget.ids) : const [];
  }

  Widget _companies(LiveRepository repo) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${_home == null ? '' : 'এখন আছে "${_home.workspace.name}"-এ। '}File, তার history আর Google Drive-এর copy নতুন company-র folder-এ চলে যাবে।',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final w in _vaults)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    leading: SpaceLogo(repository: repo, space: w, size: 34),
                    title: Text(w.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(w.detail, style: const TextStyle(fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).pop(MoveChoice.vault(w)),
                  ),
              ],
            ),
          ),
        ],
      );

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _create() {
    final r = _home!.createCategory(_query.text);
    if (r.category != null) {
      Navigator.of(context).pop(MoveChoice.category(r.category!.code));
    } else {
      setState(() => _error = r.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final q = _query.text.trim().toLowerCase();
    final mine = {for (final c in _home?.customCategories ?? const <DocCategory>[]) c.code};
    final categories = _home?.categories ?? const <DocCategory>[];
    final all = categories
        .where((c) => q.isEmpty || c.en.toLowerCase().contains(q) || c.bn.contains(q) || c.keywords.any((k) => k.contains(q)))
        .toList();
    final exact = categories.any((c) => c.en.toLowerCase() == q || c.bn == _query.text.trim());
    final width = MediaQuery.sizeOf(context).width;
    return AlertDialog(
      backgroundColor: p.panelRaised,
      title: Text(widget.ids.length == 1 ? 'Move file' : 'Move ${widget.ids.length} files'),
      content: SizedBox(
        width: width < 560 ? width - 48 : 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_vaults.isNotEmpty && _home != null) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.folder_outlined, size: 18), label: Text('Category')),
                  ButtonSegment(value: true, icon: Icon(Icons.business_outlined, size: 18), label: Text('Company')),
                ],
                selected: {_company},
                onSelectionChanged: (v) => setState(() => _company = v.first),
              ),
              const SizedBox(height: 14),
            ],
            if (_company && _vaults.isNotEmpty) _companies(widget.repository as LiveRepository) else ...[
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
                  Navigator.of(context).pop(MoveChoice.category(all.first.code));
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
                  label: 'Create "${_query.text.trim()}"',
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
                    onTap: () => Navigator.of(context).pop(MoveChoice.category(c.code)),
                  );
                },
              ),
            ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      ],
    );
  }
}
