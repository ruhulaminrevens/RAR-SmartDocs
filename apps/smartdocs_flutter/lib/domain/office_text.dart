/// Text from Word (.docx) files, read on the device. A letterhead made in
/// Word keeps the company name, address and phone in its header part, so
/// headers and footers are read as well as the body.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const docxMime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

bool isDocx(String name, String mime) => mime == docxMime || name.toLowerCase().endsWith('.docx');

/// Returns null when the bytes are not a readable Word file.
String? docxText(Uint8List bytes, {int maxChars = 20000}) {
  Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }
  final parts = zip.files
      .where((f) => f.isFile && RegExp(r'^word/(header\d*|document|footer\d*)\.xml$').hasMatch(f.name))
      .toList()
    ..sort((a, b) => _rank(a.name).compareTo(_rank(b.name)));
  if (parts.isEmpty) return null;
  final out = StringBuffer();
  for (final p in parts) {
    final xml = utf8.decode(p.content, allowMalformed: true);
    out.writeln(_plain(xml));
    if (out.length > maxChars) break;
  }
  final text = out.toString().replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n+'), '\n').trim();
  return text.length > maxChars ? text.substring(0, maxChars) : text;
}

int _rank(String name) => name.contains('header') ? 0 : name.contains('document') ? 1 : 2;

String _plain(String xml) => xml
    .replaceAll(RegExp(r'<w:tab\s*/>'), ' ')
    .replaceAll(RegExp(r'<w:br\s*/>'), '\n')
    .replaceAll('</w:p>', '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
