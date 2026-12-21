import 'dart:convert';
import 'dart:typed_data';

import '../data/models.dart';

const expiryFilters = ['All dates', 'Expired', 'Next 7 days', 'Next 30 days',
  'Next 60 days', 'Next 90 days', 'No expiry'];

int? daysUntil(DateTime? date, DateTime today) {
  DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  return date == null ? null : day(date).difference(day(today)).inDays;
}

bool matchesExpiry(String filter, int? days) {
  if (filter == 'All dates') return true;
  if (filter == 'No expiry') return days == null;
  if (days == null) return false;
  if (filter == 'Expired') return days < 0;
  return days >= 0 && days <= int.parse(filter.split(' ')[1]);
}

String spreadsheetCell(String text) {
  final value = text.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
  final safe = RegExp(r'^[=+@\-]').hasMatch(value) ? "'$value" : value;
  return '"${safe.replaceAll('"', '""')}"';
}

Uint8List registerCsv(Iterable<VaultDocument> docs, DateTime today) {
  final out = StringBuffer('\ufeffWorkspace,Document,Category,Expiry,Days left,Status,Size\r\n');
  for (final d in docs) {
    final date = d.expiryDate;
    out.write([
      spreadsheetCell(d.entity), spreadsheetCell(d.fileName), spreadsheetCell(d.docType),
      date?.toIso8601String().split('T').first ?? '',
      daysUntil(date, today)?.toString() ?? '', d.status.name, spreadsheetCell(d.size),
    ].join(','));
    out.write('\r\n');
  }
  return Uint8List.fromList(utf8.encode(out.toString()));
}
