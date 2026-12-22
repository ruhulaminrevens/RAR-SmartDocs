import 'package:flutter/material.dart';

import '../../data/local_vault.dart' show formatDay;
import '../../data/repository.dart';
import '../../theme/tokens.dart';
import 'common.dart';

/// Category, year and expiry editor: used before filing (Review queue) and
/// to correct a document after it was filed (Vault).
class FilingDetailsDialog extends StatefulWidget {
  const FilingDetailsDialog({
    super.key,
    required this.repository,
    required this.categoryCode,
    required this.year,
    required this.expiry,
    this.saveLabel = 'Save',
  });

  final DocumentRepository repository;
  final String categoryCode;
  final String year;
  final DateTime? expiry;
  final String saveLabel;

  @override
  State<FilingDetailsDialog> createState() => _FilingDetailsDialogState();
}

class _FilingDetailsDialogState extends State<FilingDetailsDialog> {
  late String _code = widget.categoryCode;
  late DateTime? _expiry = widget.expiry;
  String? _error;
  late final _year = TextEditingController(text: widget.year);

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
          label: widget.saveLabel,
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
