import 'package:flutter/material.dart';

import '../../data/local_vault.dart' show formatDay;
import '../../data/repository.dart';
import '../../theme/tokens.dart';
import 'common.dart';

String _stem(String name) => name.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
String _ext(String name) => RegExp(r'\.[A-Za-z0-9]{2,5}$').firstMatch(name)?.group(0) ?? '';

/// The file name box: the name without its extension, which stays as it is.
class FileNameField extends StatelessWidget {
  const FileNameField({super.key, required this.controller, required this.fileName, this.autofocus = false});

  final TextEditingController controller;
  final String fileName;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'File name',
          prefixIcon: const Icon(Icons.drive_file_rename_outline_rounded),
          suffixText: _ext(fileName),
          helperText: 'খালি রাখলে নিজে থেকে নাম হবে',
        ),
      );
}

/// Asks for a new file name. Returns the typed name, or null on Cancel.
Future<String?> showRenameDialog(BuildContext context, String fileName) =>
    showDialog<String>(context: context, builder: (_) => _RenameDialog(fileName: fileName));

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.fileName});

  final String fileName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: _stem(widget.fileName));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: Palette.of(context).panelRaised,
        title: const Text('Rename'),
        content: SizedBox(
          width: 380,
          child: FileNameField(controller: _controller, fileName: widget.fileName, autofocus: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          PrimaryButton(
            label: 'Save',
            icon: Icons.check_rounded,
            onPressed: () => Navigator.pop(context, _controller.text),
          ),
        ],
      );
}

/// What the Edit dialog asks for.
class FilingEdit {
  const FilingEdit({required this.categoryCode, required this.year, this.expiry, this.name, this.fixPage = false});

  /// The person chose "Fix page" instead: straighten the photo first.
  const FilingEdit.fixPage()
      : categoryCode = '',
        year = '',
        expiry = null,
        name = null,
        fixPage = true;

  final String categoryCode;
  final String year;
  final DateTime? expiry;

  /// The name typed in the Name box (without extension), or null when the
  /// dialog had no Name box.
  final String? name;
  final bool fixPage;
}

/// Category, year and expiry editor: used before filing (Review queue) and
/// to correct a document after it was filed (Vault). With [fileName] it also
/// renames, with [canFixPage] it offers the page fixer for photos, and with
/// [onText] it opens the file's text to select and copy.
class FilingDetailsDialog extends StatefulWidget {
  const FilingDetailsDialog({
    super.key,
    required this.repository,
    required this.categoryCode,
    required this.year,
    required this.expiry,
    this.saveLabel = 'Save',
    this.fileName,
    this.canFixPage = false,
    this.onText,
  });

  final DocumentRepository repository;
  final String categoryCode;
  final String year;
  final DateTime? expiry;
  final String saveLabel;
  final String? fileName;
  final bool canFixPage;
  final VoidCallback? onText;

  @override
  State<FilingDetailsDialog> createState() => _FilingDetailsDialogState();
}

class _FilingDetailsDialogState extends State<FilingDetailsDialog> {
  late String _code = widget.categoryCode;
  late DateTime? _expiry = widget.expiry;
  String? _error;
  late final _year = TextEditingController(text: widget.year);
  late final _name = TextEditingController(text: _stem(widget.fileName ?? ''));

  @override
  void dispose() {
    _year.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = widget.repository.categories;
    return AlertDialog(
      backgroundColor: Palette.of(context).panelRaised,
      title: const Text('Edit'),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.fileName != null) ...[
              FileNameField(controller: _name, fileName: widget.fileName!),
              const SizedBox(height: 14),
            ],
            if (widget.canFixPage || widget.onText != null) ...[
              Row(children: [
                if (widget.canFixPage)
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.crop_rotate_rounded, size: 18),
                      label: const Text('Fix page'),
                      onPressed: () => Navigator.pop(context, const FilingEdit.fixPage()),
                    ),
                  ),
                if (widget.canFixPage && widget.onText != null) const SizedBox(width: 8),
                if (widget.onText != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.text_fields_rounded, size: 18),
                      label: const Text('Text'),
                      onPressed: widget.onText,
                    ),
                  ),
              ]),
              if (widget.canFixPage)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Fix page: বাঁকা ছবি সোজা করে A4-এ বসান। Text: লেখা select করে copy করুন।',
                      style: TextStyle(fontSize: 12, color: Palette.of(context).muted)),
                ),
              const SizedBox(height: 14),
            ],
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
          label: widget.saveLabel,
          icon: Icons.check_rounded,
          onPressed: () {
            final value = _year.text.trim().replaceAllMapped(RegExp('[০-৯]'),
              (m) => (m[0]!.codeUnitAt(0) - 0x09e6).toString());
            if (value.isNotEmpty && !RegExp(r'^[0-9]{4}$').hasMatch(value)) {
              setState(() => _error = 'Use four digits or leave blank');
              return;
            }
            Navigator.pop(
              context,
              FilingEdit(
                categoryCode: _code,
                year: value,
                expiry: _expiry,
                name: widget.fileName == null ? null : _name.text,
              ),
            );
          },
        ),
      ],
    );
  }
}
