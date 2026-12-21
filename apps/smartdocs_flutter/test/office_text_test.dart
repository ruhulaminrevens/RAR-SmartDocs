import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/domain/categories.dart';
import 'package:smartdocs/domain/classifier.dart';
import 'package:smartdocs/domain/office_text.dart';

Uint8List _docx(Map<String, String> parts) {
  final a = Archive();
  for (final e in parts.entries) {
    final b = utf8.encode(e.value);
    a.addFile(ArchiveFile(e.key, b.length, b));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  test('reads header, body and footer of a Word file, header first', () {
    final bytes = _docx({
      'word/document.xml': '<w:document><w:body><w:p><w:r><w:t>Ref:</w:t></w:r><w:tab/><w:r><w:t>Date &amp; time</w:t></w:r></w:p></w:body></w:document>',
      'word/header1.xml': '<w:hdr><w:p><w:r><w:t>EXAMPLE TRADERS</w:t></w:r></w:p><w:p><w:r><w:t>Phone: 0000</w:t></w:r></w:p></w:hdr>',
      'word/footer1.xml': '<w:ftr><w:p><w:r><w:t>Email: info@example.com</w:t></w:r></w:p></w:ftr>',
      '[Content_Types].xml': '<Types/>',
    });
    final t = docxText(bytes)!;
    expect(t.startsWith('EXAMPLE TRADERS'), isTrue);
    expect(t, contains('Ref: Date & time'));
    expect(t, contains('info@example.com'));
  });

  test('a Word letterhead is filed under Letterhead', () {
    final bytes = _docx({
      'word/header1.xml': '<w:hdr><w:p><w:r><w:t>EXAMPLE TRADERS</w:t></w:r></w:p><w:p><w:r><w:t>Corporate Office: Dhaka, Tel: 0000</w:t></w:r></w:p></w:hdr>',
      'word/document.xml': '<w:document><w:body><w:p><w:r><w:t>Email: info@example.com</w:t></w:r></w:p></w:body></w:document>',
    });
    final r = classify(fileName: 'Example_Traders.docx', text: docxText(bytes)!, categories: companyCategories);
    expect(r.category.code, 'letterhead');
    expect(classify(fileName: 'Niramoy_Traders_Letterhead.docx', categories: companyCategories).category.code, 'letterhead');
  });

  test('not a zip, not a Word file', () {
    expect(docxText(Uint8List.fromList([1, 2, 3])), isNull);
    expect(isDocx('a.DOCX', ''), isTrue);
    expect(isDocx('a.pdf', 'application/pdf'), isFalse);
  });
}
