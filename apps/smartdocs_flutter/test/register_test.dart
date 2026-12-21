import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/domain/register.dart';
import 'package:smartdocs/data/repository.dart';

void main() {
  test('inclusive dates, overdue and missing dates', () {
    expect(daysUntil(DateTime(2027), DateTime(2026,12,31,23)), 1);
    expect(matchesExpiry('Next 7 days', 0), isTrue);
    expect(matchesExpiry('Next 7 days', 7), isTrue);
    expect(matchesExpiry('Next 7 days', 8), isFalse);
    expect(matchesExpiry('Next 90 days', -1), isFalse);
    expect(matchesExpiry('Expired', -1), isTrue);
    expect(matchesExpiry('No expiry', null), isTrue);
  });

  test('spreadsheet quoting and exact result scope', () {
    expect(spreadsheetCell('  =1+1'), '"\'=1+1"');
    expect(spreadsheetCell('a,"নথি"'), '"a,""নথি"""');
    final docs = SampleRepository().documents();
    final csv = utf8.decode(registerCsv(docs.take(1), DateTime(2026)));
    expect(csv, contains(docs.first.fileName));
    expect(csv.split('\r\n'), hasLength(3));
  });
}
