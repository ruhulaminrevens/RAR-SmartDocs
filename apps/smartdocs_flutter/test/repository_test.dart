import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/data/repository.dart';

void main() {
  final repo = SampleRepository();

  test('sample repository is marked as sample', () {
    expect(repo.isSample, isTrue);
  });

  test('workspace respects the company seat limit', () {
    final ws = repo.workspace;
    expect(ws.kind, 'company');
    expect(ws.seatLimit, 10);
    expect(ws.activeSeats, inInclusiveRange(1, ws.seatLimit));
  });

  test('confidence values stay within 0–100', () {
    for (final i in repo.intake()) {
      expect(i.confidence, inInclusiveRange(0, 100), reason: i.fileName);
    }
    for (final r in repo.reviewQueue()) {
      expect(r.confidence, inInclusiveRange(0, 100));
      for (final f in r.fields) {
        expect(f.confidence, inInclusiveRange(0, 100));
      }
    }
  });

  test('every review item has a Drive destination and a new name', () {
    for (final r in repo.reviewQueue()) {
      expect(r.destination.first, 'Google Drive');
      expect(r.newName, isNotEmpty);
    }
  });

  test('weak fields are the ones under 80 percent', () {
    final first = repo.reviewQueue().first;
    expect(first.weakFields.map((f) => f.label), ['Expiry date']);
  });

  test('folder tree uses the company compliance categories and marks NID restricted', () {
    final names = repo.folders().map((f) => f.name).toList();
    expect(names, containsAll(['BIDA', 'RJSC', 'TIN', 'BIN (VAT)', 'Trade License', 'BSTI', 'NID']));
    expect(repo.folders().firstWhere((f) => f.name == 'NID').restricted, isTrue);
  });

  test('review items in the intake list match the review status', () {
    final reviewCount = repo.intake().where((i) => i.status == DocStatus.review).length;
    expect(reviewCount, greaterThan(0));
  });
}
