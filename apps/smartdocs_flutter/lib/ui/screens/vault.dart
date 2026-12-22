import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../domain/register.dart';
import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/motion.dart' show showGlideDialog;
import '../widgets/filing_dialog.dart';
import '../widgets/move_dialog.dart';
import '../widgets/archive_art.dart';
import '../widgets/common.dart';
import '../widgets/smart_folders.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.repository, required this.run, this.target, this.collection});
  final SmartFolder? collection;
  final String? target;

  final DocumentRepository repository;
  final RunAction run;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  late SmartFolder? _group = widget.collection;
  late String _folder = widget.repository.isSample && _group == null ? 'trade-license/2026' : '';
  static const _pageSize = 12;
  int _page = 0;
  String? _selectedId;
  final Set<String> _picked = {};
  String _type = 'All files';
  String _order = 'Newest';
  bool _pending = false;
  String _expiry = 'All dates';

  @override
  void initState() {
    super.initState();
    if (widget.target != null) {
      _folder = '';
      _selectedId = widget.target;
      final index = widget.repository.documents().indexWhere((d) => d.id == _selectedId);
      if (index >= 0) _page = index ~/ _pageSize;
    }
  }

  void _reset() {
    _page = 0;
    _selectedId = null;
  }

  void _pick(String id, bool on) => setState(() => on ? _picked.add(id) : _picked.remove(id));

  Future<void> _edit(VaultDocument doc) async {
    final repo = widget.repository;
    final result = await showGlideDialog<FilingEdit>(
      context: context,
      builder: (_) => FilingDetailsDialog(
        repository: repo,
        categoryCode: doc.categoryCode,
        year: doc.year ?? '',
        expiry: doc.expiryDate,
        fileName: doc.fileName,
        canFixPage: doc.hasOriginal && DocumentRepository.canFixPage(doc.mime),
        onText: () => widget.run(() => repo.openPreview(doc.id, textMode: true)),
      ),
    );
    if (result == null) return;
    if (result.fixPage) {
      widget.run(() async {
        final note = await repo.fixPage(doc.id);
        if (mounted) setState(() => _selectedId = null);
        return note;
      });
      return;
    }
    widget.run(() async {
      final renamed = result.name == null ? null : await repo.renameDocument(doc.id, result.name!);
      final edited = await repo.editFiled(doc.id, categoryCode: result.categoryCode, year: result.year, expiry: result.expiry);
      if (renamed != null && (edited == null || edited.startsWith('কিছু বদলায়নি'))) return renamed;
      return edited;
    });
  }

  Future<void> _move(List<String> ids, {String? current}) async {
    final repo = widget.repository;
    final code = await showMoveDialog(context, repo, count: ids.length, current: current);
    if (code == null || !mounted) return;
    widget.run(() async {
      final note = await repo.moveDocuments(ids, code);
      if (mounted) setState(_picked.clear);
      return note;
    });
  }

  Widget _picker(String label, List<String> items, String current, ValueChanged<String> change) =>
      PopupMenuButton<String>(
        tooltip: label, initialValue: current,
        onSelected: (v) => setState(() { change(v); _reset(); }),
        itemBuilder: (_) => [for (final item in items) CheckedPopupMenuItem(
          value: item, checked: current == item, child: Text(item))],
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Palette.of(context).wash, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(current), const SizedBox(width: 6), const Icon(Icons.expand_more, size: 16),
          ]),
        ),
      );

  bool _grid = true;

  bool _inFolder(VaultDocument d) => _group?.containsKey(d.folderKey) ??
      (_folder.isEmpty || d.folderKey == _folder || d.folderKey.startsWith('$_folder/'));

  /// Moves documents into another vault on this device, after a pick.
  Future<void> _moveVault(List<String> ids) async {
    final repo = widget.repository;
    if (repo is! LiveRepository) return;
    final targets = repo.moveTargets;
    if (targets.isEmpty) {
      widget.run(() async => 'আর কোনো vault নেই। Settings → Workspace থেকে business যোগ করুন।');
      return;
    }
    final p = Palette.of(context);
    final picked = await showGlideDialog<VaultSpace>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: p.panelRaised,
        title: Text(ids.length == 1 ? 'Move to vault' : 'Move ${ids.length} files to vault'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('File, তার history আর Drive copy নতুন vault-এর folder-এ চলে যাবে।', style: Theme.of(c).textTheme.bodySmall),
              const SizedBox(height: 8),
              for (final w in targets)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(w.kind == 'personal' ? Icons.person_outline_rounded : Icons.business_rounded, color: p.accent),
                  title: Text(w.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(w.kind == 'personal' ? 'Personal' : 'Business'),
                  onTap: () => Navigator.pop(c, w),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))],
      ),
    );
    if (picked == null || !mounted) return;
    setState(_picked.clear);
    widget.run(() => repo.moveToVault(ids, picked.id));
  }

  Future<void> _removePicked() async {
    final ids = _picked.toList();
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Palette.of(context).panelRaised,
        title: Text('${ids.length}টা নথি Trash-এ সরাবেন?'),
        content: const Text('৩০ দিনের মধ্যে Trash থেকে ফেরত আনা যাবে। পুরো মুছতে চাইলে পরে Trash থেকে "Delete forever" বা "Trash খালি করুন" দিন।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          SecondaryButton(label: 'Trash', color: Palette.of(context).red, onPressed: () => Navigator.pop(c, true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(_picked.clear);
    widget.run(() => widget.repository.removeMany(ids));
  }

  Future<void> _remove(VaultDocument doc) async {
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Palette.of(context).panelRaised,
        title: const Text('Trash-এ সরাবেন?'),
        content: Text(
          doc.driveLink == null
              ? '${doc.fileName} Trash-এ যাবে, ৩০ দিনের মধ্যে ফেরত আনা যাবে। আপনার computer-এর আসল file থেকে যাবে।'
              : '${doc.fileName} Trash-এ যাবে, ৩০ দিনের মধ্যে ফেরত আনা যাবে। Google Drive-এর copy আর computer-এর আসল file থেকে যাবে।',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          SecondaryButton(label: 'Remove', color: Palette.of(context).red, onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (ok == true) widget.run(() => widget.repository.removeFromVault(doc.id));
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final folders = repo.folders();
    final documents = repo.documents();
    final today = DateTime.now();
    final matches = documents.where(_inFolder).where((d) {
      if (!matchesExpiry(_expiry, daysUntil(d.expiryDate, today))) return false;
      final name = d.fileName.toLowerCase();
      final pdf = d.mime == 'application/pdf' || name.endsWith('.pdf');
      final photo = d.mime.startsWith('image/') || RegExp(r'\.(jpg|jpeg|webp|png)$').hasMatch(name);
      if (_pending && d.status == DocStatus.verified) return false;
      return _type == 'All files' || (_type == 'PDF' ? pdf : photo);
    }).toList();
    if (_order == 'Name A–Z') matches.sort((a,b) => a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase()));
    if (_order == 'Expiry first') {
      final last = DateTime(9999);
      matches.sort((a,b) => (a.expiryDate ?? last).compareTo(b.expiryDate ?? last));
    }
    final pages = matches.isEmpty ? 1 : (matches.length + _pageSize - 1) ~/ _pageSize;
    if (_page >= pages) _page = pages - 1;
    final docs = matches.skip(_page * _pageSize).take(_pageSize).toList();
    final selected = docs.indexWhere((d) => d.id == _selectedId);
    final index = selected < 0 ? 0 : selected;
    final current = folders.where((f) => f.key == _folder).firstOrNull;
    final title = _folder.isEmpty
        ? 'All documents'
        : [
            if (current != null && current.depth == 2)
              folders.where((f) => f.key == _folder.split('/').first).firstOrNull?.name ?? '',
            current?.name ?? '',
          ].where((s) => s.isNotEmpty).join(' · ');
    final busy = repo.busyMessage != null;
    return PageFrame(children: [
      PageHeader(
        kicker: 'VAULT · ${repo.workspace.name.toUpperCase()}',
        title: _group?.label ?? title,
        actions: [
          if (repo.isSample) const SampleBanner(),
          if (documents.isNotEmpty) SecondaryButton(
            label: 'Export (${matches.length})',
            icon: Icons.archive_outlined,
            onPressed: busy || matches.isEmpty || repo is! LiveRepository ? null
                : () => widget.run(() => repo.exportSelection(matches.map((d) => d.id).toSet())),
          ),
          if (repo is LiveRepository && documents.isNotEmpty)
            SecondaryButton(
              label: 'CSV',
              icon: Icons.table_view_outlined,
              onPressed: busy || matches.isEmpty ? null : () => widget.run(() async {
                repo.bridge.download('SmartDocs-register.csv', registerCsv(matches, today), 'text/csv');
                return '${matches.length} documents · CSV contains private file details. Keep it safe.';
              }),
            ),
          if (repo.trash().isNotEmpty)
            SecondaryButton(
              label: 'Trash (${repo.trash().length})',
              icon: Icons.delete_outline_rounded,
              onPressed: () => showGlideDialog<void>(
                context: context,
                builder: (_) => _TrashDialog(repository: repo, run: widget.run),
              ),
            ),
          if (documents.isNotEmpty) _ViewToggle(grid: _grid, onChanged: (g) => setState(() => _grid = g)),
          PrimaryButton(
            label: 'Add files',
            icon: Icons.upload_rounded,
            onPressed: busy ? null : () => widget.run(() => repo.addFiles()),
          ),
        ],
      ),
      if (_group case final group?)
        Row(children: [
          Icon(group.icon, color: Palette.of(context).accent),
          const SizedBox(width: 10),
          Expanded(child: Text(group.types(repo), style: Theme.of(context).textTheme.bodySmall)),
          TextButton(onPressed: () => setState(() {
            _group = null;
            _folder = '';
            _reset();
          }), child: const Text('Exit folder')),
        ]),
      if (documents.isNotEmpty) Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _picker('File type', const ['All files', 'PDF', 'Images'], _type, (v) => _type = v),
        _picker('Expiry range', expiryFilters, _expiry, (v) => _expiry = v),
        _picker('Sort files', const ['Newest', 'Name A–Z', 'Expiry first'], _order, (v) => _order = v),
        FilterChip(label: const Text('Unverified'), selected: _pending, onSelected: (v) => setState(() {
          _pending = v;
          _reset();
        })),
        if (_expiry != 'All dates' || _folder.isNotEmpty || _pending || _type != 'All files' || _order != 'Newest')
          TextButton(onPressed: () => setState(() {
            _folder = '';
            _type = 'All files';
            _order = 'Newest';
            _pending = false;
            _expiry = 'All dates';
            _reset();
          }), child: const Text('Reset')),
        if (pages > 1) ...[
          IconButton(tooltip: 'Previous page', onPressed: _page > 0 ? () => setState(() {
            _page--; _selectedId = null;
          }) : null, icon: const Icon(Icons.chevron_left)),
          Text('${_page+1} / $pages'),
          IconButton(tooltip: 'Next page', onPressed: _page+1 < pages ? () => setState(() {
            _page++; _selectedId = null;
          }) : null, icon: const Icon(Icons.chevron_right)),
        ],
      ]),
      if (_picked.isNotEmpty)
        _SelectionBar(
          count: _picked.length,
          onAll: () => setState(() => _picked.addAll(docs.map((d) => d.id))),
          onClear: () => setState(_picked.clear),
          onMove: busy || repo.isSample ? null : () => _move(_picked.toList()),
          onRemove: busy || repo.isSample ? null : _removePicked,
          onVault: busy || repo is! LiveRepository || repo.moveTargets.isEmpty ? null : () => _moveVault(_picked.toList()),
        ),
      LayoutBuilder(builder: (context, c) {
        final tree = _FolderTree(
          folders: folders,
          selected: _group == null ? _folder : null,
          provider: repo.storage().provider,
          onSelect: (k) => setState(() {
            _group = null;
            _folder = k;
            _reset();
          }),
        );
        if (docs.isEmpty) {
          final empty = _group != null && !documents.any(_inFolder)
              ? ArchiveEmpty(ArchiveScene.filed, 'No files in ${_group!.label}',
                  'এই ধরনের নথি ফাইল হলে এখানে দেখা যাবে। অন্য নথি দেখতে Exit folder চাপুন।')
              : repo.isEmpty
              ? const ArchiveEmpty(ArchiveScene.filed, 'Your vault is empty',
                  'Add documents দিয়ে ফাইল বেছে নিন। নথিগুলো এখানে সাজানো থাকবে।')
              : documents.isEmpty
                  ? const ArchiveEmpty(ArchiveScene.filed, 'Nothing filed yet',
                      'Review queue থেকে নথি যাচাই করে ফাইল করুন।')
                  : const ArchiveEmpty(ArchiveScene.filed, 'No matches',
                      'ফিল্টার বদলান অথবা অন্য ফোল্ডার দেখুন।');
          if (documents.isEmpty) return empty;
          if (c.maxWidth >= 760) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 204, child: tree),
              const SizedBox(width: 18),
              Expanded(child: empty),
            ]);
          }
          return Column(children: [empty, const SizedBox(height: 18), tree]);
        }
        final list = _DocumentList(
          docs: docs,
          selected: index,
          grid: _grid,
          storage: repo.storage(),
          sample: repo.isSample,
          repository: repo,
          onSelect: (i) => setState(() => _selectedId = docs[i].id),
          picked: _picked,
          onPick: _pick,
          onPreview: (i) => widget.run(() => repo.openPreview(docs[i].id)),
        );
        final doc = docs[index];
        final detail = _DetailPanel(
          doc: doc,
          sample: repo.isSample,
          onDownload: () => widget.run(() => repo.downloadOriginal(doc.id)),
          onRetryCloud: () => widget.run(repo.syncToCloud),
          onPreview: () => widget.run(() => repo.openPreview(doc.id)),
          onMove: repo.isSample ? null : () => _move([doc.id], current: doc.folderKey.split('/').first),
          onEdit: repo.isSample || doc.categoryCode.isEmpty ? null : () => _edit(doc),
          onRename: repo.isSample
              ? null
              : () async {
                  final name = await showRenameDialog(context, doc.fileName);
                  if (name == null) return;
                  widget.run(() => repo.renameDocument(doc.id, name));
                },
          onOpen: () => widget.run(() => repo.openInCloud(doc.id)),
          onOpenOneDrive: repo is LiveRepository ? () => widget.run(() => repo.openInOneDrive(doc.id)) : null,
          onRemove: () => _remove(doc),
          onReminder: () => widget.run(() => repo.exportReminders(id: doc.id)),
          onMoveVault: repo is LiveRepository && repo.moveTargets.isNotEmpty ? () => _moveVault([doc.id]) : null,
          onToggleOcrPrivate: repo is LiveRepository && repo.canEditVault
              ? (value) => widget.run(() => repo.setDocumentOcrPrivate(doc.id, value))
              : null,
        );
        if (c.maxWidth >= 1040) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 204, child: tree),
              const SizedBox(width: 18),
              Expanded(child: list),
              const SizedBox(width: 18),
              SizedBox(width: 292, child: detail),
            ],
          );
        }
        if (c.maxWidth >= 760) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 204, child: tree),
              const SizedBox(width: 18),
              Expanded(child: Column(children: [list, const SizedBox(height: 18), detail])),
            ],
          );
        }
        return Column(children: [
          ExpansionTile(title: const Text('Browse folders'), children: [tree]),
          const SizedBox(height: 12), detail, const SizedBox(height: 18), list,
        ]);
      }),
    ]);
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.grid, required this.onChanged});

  final bool grid;
  final void Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    Widget button(bool isGrid, IconData icon, String label) {
      final on = grid == isGrid;
      return Semantics(
        selected: on,
        child: IconButton(
          tooltip: label,
          onPressed: () => onChanged(isGrid),
          style: IconButton.styleFrom(
            minimumSize: const Size(44, 44),
            backgroundColor: on ? Palette.of(context).selection : Colors.transparent,
            shape: const RoundedRectangleBorder(),
          ),
          icon: Icon(icon, size: 18, color: on ? Palette.of(context).accent : Palette.of(context).muted),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: Palette.of(context).lineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(true, Icons.grid_view_rounded, 'Grid view'),
          button(false, Icons.view_list_rounded, 'List view'),
        ],
      ),
    );
  }
}

class _FolderTree extends StatelessWidget {
  const _FolderTree({required this.folders, required this.selected, required this.provider, required this.onSelect});

  final List<VaultFolder> folders;
  final String? selected;
  final String provider;
  final void Function(String key) onSelect;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              children: [
                Icon(Icons.cloud_outlined, size: 15, color: Palette.of(context).accent),
                SizedBox(width: 8),
                Text('Folders', style: TextStyle(color: Palette.of(context).muted, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          for (final f in folders)
            Material(
              color: Colors.transparent,
              child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => onSelect(f.key),
              child: Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: EdgeInsets.fromLTRB(10 + f.depth * 16.0, 7, 10, 7),
              decoration: f.key == selected
                  ? BoxDecoration(color: Palette.of(context).selection, borderRadius: BorderRadius.circular(9))
                  : null,
              child: Row(
                children: [
                  Icon(Icons.folder_outlined, size: 15, color: f.key == selected ? Palette.of(context).accent : Palette.of(context).dim),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: f.key == selected ? Palette.of(context).accent : Palette.of(context).muted,
                        fontWeight: f.key == selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (f.restricted) const Icon(Icons.lock_outline_rounded, size: 13, semanticLabel: 'Restricted'),
                  if (f.count > 0) ...[
                    const SizedBox(width: 6),
                    Text('${f.count}', style: monoStyle(context).copyWith(fontSize: 11)),
                  ],
                ],
              ),
            ),
            ),
            ),
        ],
      ),
    );
  }
}

class _DocumentList extends StatelessWidget {
  const _DocumentList({
    required this.docs,
    required this.selected,
    required this.grid,
    required this.storage,
    required this.sample,
    required this.repository,
    required this.onSelect,
    required this.picked,
    required this.onPick,
    required this.onPreview,
  });

  final Set<String> picked;
  final void Function(String id, bool on) onPick;
  final void Function(int) onPreview;
  final List<VaultDocument> docs;
  final int selected;
  final bool grid;
  final StorageStatus storage;
  final bool sample;
  final DocumentRepository repository;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(storage.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 18, color: Palette.of(context).accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  sample ? 'Sample documents' : storage.connected ? 'Drive connected · See file status' : 'Stored in browser · Back up',
                  style: TextStyle(color: Palette.of(context).muted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 10),
              StatusChip(
                tone: Tone.info,
                label: '${docs.length} files',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (grid)
          LayoutBuilder(builder: (context, c) {
            const gap = 16.0;
            final cols = c.maxWidth >= 680 ? 3 : (c.maxWidth >= 420 ? 2 : 1);
            final w = (c.maxWidth - gap * (cols - 1)) / cols - 0.5;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < docs.length; i++)
                  SizedBox(
                    width: w,
                    child: HoverLift(child: _DocCard(
                      doc: docs[i], selected: i == selected, repository: repository, onTap: () => onSelect(i),
                      picked: picked.contains(docs[i].id),
                      onPick: (v) => onPick(docs[i].id, v),
                      onPreview: () => onPreview(i),
                    )),
                  ),
              ],
            );
          })
        else
          Panel(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (var i = 0; i < docs.length; i++) _DocRow(
                  doc: docs[i], selected: i == selected, onTap: () => onSelect(i),
                  picked: picked.contains(docs[i].id),
                  onPick: (v) => onPick(docs[i].id, v),
                  onPreview: () => onPreview(i),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DocCard extends StatelessWidget {
  const _DocCard({
    required this.doc,
    required this.selected,
    required this.repository,
    required this.onTap,
    required this.picked,
    required this.onPick,
    required this.onPreview,
  });

  final bool picked;
  final ValueChanged<bool> onPick;
  final VoidCallback onPreview;
  final VaultDocument doc;
  final bool selected;
  final DocumentRepository repository;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.card),
          onTap: onTap,
          onDoubleTap: onPreview,
          onLongPress: () => onPick(!picked),
          child: Panel(
            highlight: selected || picked,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 132,
                  decoration: BoxDecoration(
                    gradient: Palette.of(context).stage,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.card)),
                  ),
                  alignment: Alignment.bottomCenter,
                  clipBehavior: Clip.hardEdge,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      doc.mime.startsWith('image/') && doc.hasOriginal
                          ? _Thumbnail(key: ValueKey(doc.id), id: doc.id, repository: repository)
                          : (doc.mime == 'application/pdf' || doc.originalName.toLowerCase().endsWith('.pdf')) && doc.hasOriginal
                          ? _PdfThumbnail(key: ValueKey('pdf-${doc.id}'), id: doc.id, repository: repository)
                          : Transform.translate(
                              offset: const Offset(0, 14),
                              child: Transform.rotate(angle: -0.035, child: const _Page()),
                            ),
                      Positioned(top: 6, left: 6, child: _PickBox(value: picked, onChanged: onPick, label: doc.fileName)),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: _GlassIcon(icon: Icons.visibility_outlined, tooltip: 'Preview', onPressed: onPreview),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(doc.entity, style: TextStyle(color: Palette.of(context).muted, fontSize: 12)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Expires ${doc.expires}', style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
                          StatusChip(tone: toneForStatus(doc.status), label: doc.status == DocStatus.review ? 'Check expiry' : labelForStatus(doc.status)),
                        ],
                      ),
                    ],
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

class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      height: 110,
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.paper, AppColors.paperShade],
        ),
        boxShadow: const [BoxShadow(color: Color(0x20000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final f in const [1.0, 0.7, 1.0, 0.55])
            FractionallySizedBox(
              widthFactor: f,
              child: Container(
                height: 5,
                margin: const EdgeInsets.only(bottom: 6),
                color: f == 1.0 ? const Color(0xFFCDBF9B) : const Color(0xFFE1D6B8),
              ),
            ),
        ],
      ),
    );
  }
}

class _DocRow extends StatelessWidget {
  const _DocRow({
    required this.doc,
    required this.selected,
    required this.onTap,
    required this.picked,
    required this.onPick,
    required this.onPreview,
  });

  final bool picked;
  final ValueChanged<bool> onPick;
  final VoidCallback onPreview;
  final VaultDocument doc;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onDoubleTap: onPreview,
          onLongPress: () => onPick(!picked),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
            decoration: selected || picked
                ? BoxDecoration(color: Palette.of(context).selection, borderRadius: BorderRadius.circular(10))
                : null,
            child: Row(
              children: [
                _PickBox(value: picked, onChanged: onPick, label: doc.fileName),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.fileName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      Text('${doc.entity} · Expires ${doc.expires}', overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.of(context).dim, fontSize: 12)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Preview',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.visibility_outlined, size: 19),
                  onPressed: onPreview,
                ),
                StatusChip(tone: toneForStatus(doc.status), label: labelForStatus(doc.status)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailPanel extends StatelessWidget {
  const _DetailPanel({
    required this.doc,
    required this.sample,
    required this.onDownload,
    this.onRetryCloud,
    required this.onPreview,
    this.onMove,
    this.onEdit,
    this.onRename,
    required this.onOpen,
    this.onOpenOneDrive,
    required this.onRemove,
    this.onMoveVault,
    required this.onReminder,
    this.onToggleOcrPrivate,
  });

  final VoidCallback onReminder;
  final VaultDocument doc;
  final bool sample;
  final VoidCallback onDownload;
  final VoidCallback? onRetryCloud;
  final VoidCallback onPreview;
  final VoidCallback? onMove;
  final VoidCallback? onEdit;
  final VoidCallback? onRename;
  final VoidCallback onOpen;
  final VoidCallback? onOpenOneDrive;
  final VoidCallback onRemove;
  final VoidCallback? onMoveVault;
  final ValueChanged<bool>? onToggleOcrPrivate;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final clouds = <String>[
      if (doc.googleDriveVerified) 'Google Drive',
      if (doc.oneDriveVerified) 'OneDrive',
      if (doc.webDavVerified) 'WebDAV / Nextcloud',
      if (doc.dropboxVerified) 'Dropbox',
    ];
    Widget fact(String k, String v, {bool mono = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 82, child: Text(k, style: TextStyle(color: Palette.of(context).dim, fontSize: 13))),
              Expanded(child: Text(v, style: mono ? monoStyle(context).copyWith(color: Palette.of(context).text) : const TextStyle(fontSize: 13))),
            ],
          ),
        );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('SELECTED', style: t.labelSmall?.copyWith(color: Palette.of(context).accent)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(doc.fileName, style: t.titleLarge)),
            if (onRename != null)
              IconButton(
                tooltip: 'Rename',
                onPressed: onRename,
                icon: Icon(Icons.drive_file_rename_outline_rounded, color: Palette.of(context).accent),
              ),
          ]),
          const SizedBox(height: 14),
          fact(doc.entity.isEmpty ? 'Owner' : 'Workspace', doc.entity),
          fact('Type', doc.docType),
          fact('Expires', doc.expires),
          fact('Original', doc.originalName, mono: true),
          fact('Size', doc.size),
          if (!sample) fact('Cloud', clouds.isEmpty ? 'Local device only' : clouds.join(' + ')),
          if (!sample && doc.cloudProblem != null)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Palette.of(context).red.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Palette.of(context).red.withValues(alpha: 0.35)),
              ),
              child: Text('কেন যায়নি: ${doc.cloudProblem}', style: const TextStyle(fontSize: 13, height: 1.35)),
            ),
          if (!sample)
            fact(
              'OCR sync',
              doc.ocrProtectedByPolicy
                  ? (doc.ocrPrivate ? 'Local-only (locked)' : 'Local-only (policy)')
                  : 'Syncs up to 4,000 chars',
            ),
          const SizedBox(height: 6),
          if (!sample && doc.cloudProblem != null && onRetryCloud != null) ...[
            SecondaryButton(label: 'Retry', icon: Icons.cloud_upload_outlined, onPressed: onRetryCloud),
            const SizedBox(height: 8),
          ],
          // One compact row: the main action, the two everyday ones, and the
          // rest (open in cloud, reminder, OCR privacy, remove) under More.
          LayoutBuilder(builder: (context, c) {
            final narrow = c.maxWidth < 420;
            final rowAction = onEdit != null;
            final more = <PopupMenuEntry<String>>[
              if (rowAction && onMove != null)
                _menuItem(context, 'move', Icons.drive_file_move_outline, 'Move'),
              if (onMoveVault != null)
                _menuItem(context, 'vault', Icons.swap_horiz_rounded, 'Move to vault'),
              if (doc.googleDriveVerified && doc.driveLink != null)
                _menuItem(context, 'drive', Icons.open_in_new_rounded, 'Open in Drive'),
              if (doc.oneDriveVerified && doc.oneDriveLink != null && onOpenOneDrive != null)
                _menuItem(context, 'onedrive', Icons.open_in_new_rounded, 'Open in OneDrive'),
              if (!sample && doc.expiryDate != null)
                _menuItem(context, 'reminder', Icons.event_available_outlined, 'Reminder'),
              if (!sample && onToggleOcrPrivate != null)
                _menuItem(
                  context,
                  'ocr',
                  doc.ocrPrivate ? Icons.lock_open_outlined : Icons.lock_outline_rounded,
                  doc.ocrPrivate ? 'Allow OCR sync' : 'Keep OCR local',
                ),
              if (!sample) ...[
                const PopupMenuDivider(),
                _menuItem(context, 'remove', Icons.delete_outline_rounded, 'Remove', danger: true),
              ],
            ];
            void pick(String v) {
              switch (v) {
                case 'move':
                  onMove?.call();
                case 'vault':
                  onMoveVault?.call();
                case 'drive':
                  onOpen();
                case 'onedrive':
                  onOpenOneDrive?.call();
                case 'reminder':
                  onReminder();
                case 'ocr':
                  onToggleOcrPrivate?.call(!doc.ocrPrivate);
                case 'remove':
                  onRemove();
              }
            }

            // A slim side column (desktop) keeps only Preview as words.
            final slim = c.maxWidth < 300;
            return ButtonRow(
              stretchBelow: 10000,
              spacing: slim ? 6 : 8,
              flex: [5, if (rowAction || onMove != null) slim ? 0 : 4, narrow ? 0 : 4, if (more.isNotEmpty) 0],
              children: [
                PrimaryButton(label: 'Preview', icon: Icons.visibility_outlined, dense: true, onPressed: onPreview),
                if (rowAction)
                  slim
                      ? SquareIconButton(icon: Icons.edit_outlined, tooltip: 'Edit details', onPressed: onEdit)
                      : SecondaryButton(key: const ValueKey('vault-edit'), label: 'Edit', icon: Icons.edit_outlined, dense: true, onPressed: onEdit)
                else if (onMove != null)
                  slim
                      ? SquareIconButton(icon: Icons.drive_file_move_outline, tooltip: 'Move', onPressed: onMove)
                      : SecondaryButton(label: 'Move', icon: Icons.drive_file_move_outline, dense: true, onPressed: onMove),
                narrow
                    ? SquareIconButton(icon: Icons.download_rounded, tooltip: 'Download', onPressed: onDownload)
                    : SecondaryButton(label: 'Download', icon: Icons.download_rounded, dense: true, onPressed: onDownload),
                if (more.isNotEmpty)
                  PopupMenuButton<String>(
                    tooltip: 'More actions',
                    onSelected: pick,
                    itemBuilder: (_) => more,
                    child: IgnorePointer(
                      child: SquareIconButton(icon: Icons.more_horiz_rounded, tooltip: 'More actions', onPressed: () {}),
                    ),
                  ),
              ],
            );
          }),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Text('HISTORY', style: t.labelSmall),
          const SizedBox(height: 6),
          for (final h in doc.history)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconTile(icon: Icons.history_rounded, size: 30, color: Palette.of(context).accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        Text(h.detail, style: (h.detail.startsWith('sha256') ? monoStyle(context) : TextStyle(fontSize: 12, color: Palette.of(context).dim))),
                        Text(h.when, style: TextStyle(fontSize: 11, color: Palette.of(context).dim)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail({super.key, required this.id, required this.repository});

  final String id;
  final DocumentRepository repository;

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late final _preview = widget.repository.preview(widget.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _preview,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return const SizedBox.expand();
        return SizedBox.expand(
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: 480,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => const SizedBox.expand(),
          ),
        );
      },
    );
  }
}


/// Removed documents, with Restore and Delete forever. Items leave on their
/// own after 30 days.
class _TrashDialog extends StatefulWidget {
  const _TrashDialog({required this.repository, required this.run});

  final DocumentRepository repository;
  final RunAction run;

  @override
  State<_TrashDialog> createState() => _TrashDialogState();
}

class _TrashDialogState extends State<_TrashDialog> {
  var _alsoDrive = false;

  Future<bool> _confirm(String title, String body) async {
    final p = Palette.of(context);
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: p.panelRaised,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          SecondaryButton(label: 'Delete forever', color: p.red, onPressed: () => Navigator.pop(c, true)),
        ],
      ),
    );
    return ok == true;
  }

  String get _driveNote => _alsoDrive
      ? ' Google Drive-এর copy Drive-এর Trash-এ যাবে, সেখান থেকে ৩০ দিন ফেরত আনা যাবে।'
      : ' Google Drive-এর copy থেকে যাবে।';

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final repository = widget.repository;
    final run = widget.run;
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final items = repository.trash();
        final inDrive = items.where((d) => d.driveLink != null).length;
        return AlertDialog(
          backgroundColor: p.panelRaised,
          title: const Text('Trash'),
          content: SizedBox(
            width: 540,
            child: items.isEmpty
                ? Text('Trash খালি।', style: t.bodyMedium)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('এখানে থাকা নথি ৩০ দিন পরে নিজে থেকে চিরতরে মুছে যায়।', style: t.bodySmall),
                      if (inDrive > 0)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _alsoDrive,
                          onChanged: (v) => setState(() => _alsoDrive = v ?? false),
                          title: Text('মোছার সময় Google Drive-এর copy-ও মুছুন ($inDriveটা Drive-এ আছে)'),
                          subtitle: const Text('Drive-এর Trash-এ যাবে, সেখান থেকে ৩০ দিন ফেরত আনা যায়।'),
                        ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final d in items)
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(border: Border(top: BorderSide(color: p.line))),
                                child: Row(
                                  children: [
                                    const IconTile(icon: Icons.description_outlined, size: 34),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(d.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontWeight: FontWeight.w600)),
                                          Text('${d.docType} · ${d.expires}${d.driveLink != null ? ' · Drive-এ আছে' : ''}', style: t.bodySmall),
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => run(() => repository.restoreFromTrash(d.id)),
                                      child: const Text('Restore'),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete forever',
                                      icon: Icon(Icons.delete_forever_outlined, color: p.red),
                                      onPressed: () async {
                                        final also = _alsoDrive && d.driveLink != null;
                                        if (await _confirm('চিরতরে মুছবেন?',
                                            '${d.fileName} এই app থেকে চিরতরে মুছে যাবে, আর ফেরত আনা যাবে না।${d.driveLink != null ? _driveNote : ''}')) {
                                          run(() => repository.deleteForever(d.id, alsoCloud: also));
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          actions: [
            if (items.isNotEmpty)
              SecondaryButton(
                label: 'Empty trash',
                icon: Icons.delete_sweep_outlined,
                color: p.red,
                onPressed: () async {
                  if (await _confirm('Trash-এর ${items.length}টা নথি চিরতরে মুছবেন?',
                      'এগুলো এই app থেকে চিরতরে মুছে যাবে, আর ফেরত আনা যাবে না।${inDrive > 0 ? _driveNote : ''}')) {
                    run(() => repository.emptyTrash(alsoCloud: _alsoDrive));
                  }
                },
              ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        );
      },
    );
  }
}


/// A round tick box that sits on a card or row.
class _PickBox extends StatelessWidget {
  const _PickBox({required this.value, required this.onChanged, required this.label});

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      label: 'Select $label',
      checked: value,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Checkbox(
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          shape: const CircleBorder(),
          side: BorderSide(color: p.lineStrong, width: 1.6),
          fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.glass),
        ),
      ),
    );
  }
}

class _GlassIcon extends StatelessWidget {
  const _GlassIcon({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Material(
      color: p.glass,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 18, color: p.text),
        onPressed: onPressed,
      ),
    );
  }
}

/// Shown while files are ticked: how many, and what can be done with them.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.count, required this.onAll, required this.onClear, required this.onMove, this.onRemove, this.onVault});

  final VoidCallback? onVault;
  final int count;
  final VoidCallback onAll;
  final VoidCallback onClear;
  final VoidCallback? onMove;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    // Same shape as the Review queue's bar: a title row with the small text
    // actions, then one row of buttons.
    final small = TextButton.styleFrom(minimumSize: const Size(44, 36), padding: const EdgeInsets.symmetric(horizontal: 8));
    return Panel(
      highlight: true,
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.check_circle_rounded, color: p.accent, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('$countটা file বাছা হয়েছে', style: const TextStyle(fontWeight: FontWeight.w600))),
            TextButton(onPressed: onAll, style: small, child: const Text('Select page')),
            TextButton(onPressed: onClear, style: small, child: const Text('Clear')),
          ]),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ButtonRow(
              flex: [1, if (onVault != null) 1, 1],
              children: [
                PrimaryButton(label: 'Move', icon: Icons.drive_file_move_outline, dense: true, onPressed: onMove),
                if (onVault != null)
                  SecondaryButton(label: 'Vault', icon: Icons.swap_horiz_rounded, dense: true, onPressed: onVault),
                SecondaryButton(label: 'Trash', icon: Icons.delete_outline_rounded, color: p.red, dense: true, onPressed: onRemove),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// The real first page of a PDF, drawn once and kept while the vault is open.
class _PdfThumbnail extends StatelessWidget {
  const _PdfThumbnail({super.key, required this.id, required this.repository});

  final String id;
  final DocumentRepository repository;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Uint8List>>(
      future: repository.pdfPages(id, maxPages: 1, width: 480),
      builder: (context, snap) {
        final pages = snap.data ?? const [];
        if (pages.isEmpty) {
          return Transform.translate(
            offset: const Offset(0, 14),
            child: Transform.rotate(angle: -0.035, child: const _Page()),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 14, 28, 0),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
              boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 14, offset: Offset(0, 4))],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              child: Image.memory(pages.first, fit: BoxFit.cover, alignment: Alignment.topCenter,
                  width: double.infinity, height: double.infinity, gaplessPlayback: true, excludeFromSemantics: true),
            ),
          ),
        );
      },
    );
  }
}

PopupMenuItem<String> _menuItem(BuildContext context, String value, IconData icon, String label, {bool danger = false}) {
  final p = Palette.of(context);
  final c = danger ? p.red : p.text;
  return PopupMenuItem<String>(
    value: value,
    height: 44,
    child: Row(children: [
      Icon(icon, size: 19, color: c),
      const SizedBox(width: 12),
      Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 14)),
    ]),
  );
}
