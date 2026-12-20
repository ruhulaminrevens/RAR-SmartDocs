import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.repository, required this.onNotReady});

  final DocumentRepository repository;
  final NotReady onNotReady;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  late final List<VaultDocument> _docs = widget.repository.documents();
  int _selected = 0;
  bool _grid = true;

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    return PageFrame(children: [
      PageHeader(
        kicker: 'VAULT · ${repo.selectedFolderPath().toUpperCase()}',
        title: 'Trade License · 2026',
        actions: [
          SecondaryButton(label: 'Company: All', icon: Icons.filter_list_rounded, onPressed: () => widget.onNotReady('Filters')),
          _ViewToggle(grid: _grid, onChanged: (g) => setState(() => _grid = g)),
          PrimaryButton(label: 'Upload here', icon: Icons.upload_rounded, onPressed: () => widget.onNotReady('Upload')),
        ],
      ),
      LayoutBuilder(builder: (context, c) {
        final tree = _FolderTree(folders: repo.folders(), selected: '2026');
        final list = _DocumentList(
          docs: _docs,
          selected: _selected,
          grid: _grid,
          onSelect: (i) => setState(() => _selected = i),
        );
        final detail = _DetailPanel(doc: _docs[_selected], onNotReady: widget.onNotReady);
        if (c.maxWidth >= 1240) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 240, child: tree),
              const SizedBox(width: 18),
              Expanded(child: list),
              const SizedBox(width: 18),
              SizedBox(width: 330, child: detail),
            ],
          );
        }
        if (c.maxWidth >= 760) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 220, child: tree),
              const SizedBox(width: 18),
              Expanded(child: Column(children: [list, const SizedBox(height: 18), detail])),
            ],
          );
        }
        return Column(children: [list, const SizedBox(height: 18), detail, const SizedBox(height: 18), tree]);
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
            backgroundColor: on ? const Color(0x245DD8FF) : Colors.transparent,
            shape: const RoundedRectangleBorder(),
          ),
          icon: Icon(icon, size: 18, color: on ? AppColors.cyan : AppColors.muted),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: AppColors.lineStrong),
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
  const _FolderTree({required this.folders, required this.selected});

  final List<VaultFolder> folders;
  final String selected;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              children: [
                Icon(Icons.cloud_outlined, size: 15, color: AppColors.cyan),
                SizedBox(width: 8),
                Text('Google Drive', style: TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          for (final f in folders)
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: EdgeInsets.fromLTRB(10 + f.depth * 16.0, 7, 10, 7),
              decoration: f.name == selected
                  ? BoxDecoration(color: const Color(0x1F5DD8FF), borderRadius: BorderRadius.circular(9))
                  : null,
              child: Row(
                children: [
                  Icon(Icons.folder_outlined, size: 15, color: f.name == selected ? AppColors.cyan : AppColors.dim),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: f.name == selected ? const Color(0xFFCFF4FF) : AppColors.muted,
                        fontWeight: f.name == selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (f.restricted) const Icon(Icons.lock_outline_rounded, size: 13, semanticLabel: 'Restricted'),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DocumentList extends StatelessWidget {
  const _DocumentList({required this.docs, required this.selected, required this.grid, required this.onSelect});

  final List<VaultDocument> docs;
  final int selected;
  final bool grid;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.cloud_done_outlined, size: 18, color: AppColors.cyan),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'এই folder আপনার Google Drive-এ। App বন্ধ করলেও file-গুলো Drive-এ থেকে যাবে।',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 10),
              StatusChip(tone: Tone.ok, label: '${docs.length} files · in sync'),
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
                    child: HoverLift(child: _DocCard(doc: docs[i], selected: i == selected, onTap: () => onSelect(i))),
                  ),
              ],
            );
          })
        else
          GlassCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (var i = 0; i < docs.length; i++) _DocRow(doc: docs[i], selected: i == selected, onTap: () => onSelect(i)),
              ],
            ),
          ),
      ],
    );
  }
}

class _DocCard extends StatelessWidget {
  const _DocCard({required this.doc, required this.selected, required this.onTap});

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
          borderRadius: BorderRadius.circular(AppRadii.card),
          onTap: onTap,
          child: GlassCard(
            highlight: selected,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 132,
                  decoration: const BoxDecoration(
                    color: Color(0x99060A14),
                    gradient: RadialGradient(
                      center: Alignment.bottomCenter,
                      radius: 0.9,
                      colors: [Color(0x406D35FF), Color(0x00060A14)],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.card)),
                  ),
                  alignment: Alignment.bottomCenter,
                  clipBehavior: Clip.hardEdge,
                  child: Transform.translate(
                    offset: const Offset(0, 14),
                    child: Transform.rotate(angle: -0.035, child: const _Page()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(doc.entity, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Expires ${doc.expires}', style: const TextStyle(color: AppColors.dim, fontSize: 12)),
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
        boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 24, offset: Offset(0, 10))],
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
  const _DocRow({required this.doc, required this.selected, required this.onTap});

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
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: selected
                ? BoxDecoration(color: const Color(0x1F5DD8FF), borderRadius: BorderRadius.circular(10))
                : null,
            child: Row(
              children: [
                const Icon(Icons.description_outlined, size: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.fileName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      Text('${doc.entity} · Expires ${doc.expires}', overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.dim, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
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
  const _DetailPanel({required this.doc, required this.onNotReady});

  final VaultDocument doc;
  final NotReady onNotReady;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget fact(String k, String v, {bool mono = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 82, child: Text(k, style: const TextStyle(color: AppColors.dim, fontSize: 13))),
              Expanded(child: Text(v, style: mono ? monoStyle.copyWith(color: AppColors.text) : const TextStyle(fontSize: 13))),
            ],
          ),
        );
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('SELECTED', style: t.labelSmall?.copyWith(color: AppColors.cyan)),
          const SizedBox(height: 6),
          Text(doc.fileName, style: t.titleLarge),
          const SizedBox(height: 14),
          fact('Company', doc.entity),
          fact('Type', doc.docType),
          fact('Expires', doc.expires),
          fact('Original', doc.originalName, mono: true),
          fact('Size', doc.size),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SecondaryButton(label: 'Open', icon: Icons.open_in_new_rounded, onPressed: () => onNotReady('Open in Drive')),
              SecondaryButton(label: 'Share link', icon: Icons.link_rounded, onPressed: () => onNotReady('Share link')),
            ],
          ),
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
                  const IconTile(icon: Icons.history_rounded, size: 30, color: AppColors.cyan),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        Text(h.detail, style: (h.detail.startsWith('sha256') ? monoStyle : const TextStyle(fontSize: 12, color: AppColors.dim))),
                        Text(h.when, style: const TextStyle(fontSize: 11, color: AppColors.dim)),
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
