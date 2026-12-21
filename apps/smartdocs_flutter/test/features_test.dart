import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/domain/calendar.dart';
import 'package:smartdocs/domain/scan_pdf.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content, {String mime = 'application/pdf'}) => PickedFile(
      name: name, path: name, mime: mime, bytes: Uint8List.fromList(utf8.encode(content)));

// Smallest valid JPEG-like payload is enough: the PDF carries the bytes as is.
final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 0xFF, 0xD9]);

void main() {
  group('camera scan PDF', () {
    test('one page per photo, with a correct cross-reference table', () {
      final pdf = buildImagePdf([
        ScanPage(jpeg: jpeg, width: 1000, height: 1414),
        ScanPage(jpeg: jpeg, width: 1414, height: 1000),
      ]);
      final text = latin1.decode(pdf);
      expect(text, startsWith('%PDF-1.4'));
      expect(text, contains('/Count 2'));
      expect(RegExp(r'/Type /Page ').allMatches(text).length, 2);
      expect(text, contains('/Filter /DCTDecode'));
      expect(text.trimRight(), endsWith('%%EOF'));
      // Every xref offset points at the start of its object.
      final xrefAt = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(text)!.group(1)!);
      final rows = text.substring(xrefAt).split('\n').skip(3).take(8);
      var n = 1;
      for (final row in rows) {
        final off = int.parse(row.substring(0, 10));
        expect(text.substring(off), startsWith('$n 0 obj'));
        n++;
      }
      // Pages keep the photo's shape at A4 width.
      expect(text, contains('/MediaBox [0 0 595.00 841.33]'));
      expect(text, contains('/MediaBox [0 0 595.00 420.79]'));
    });

    test('no pages is an error', () {
      expect(() => buildImagePdf(const []), throwsArgumentError);
    });

    test('scan names carry the date and time', () {
      expect(scanFileName(DateTime(2026, 12, 21, 9, 5)), 'Scan 21 Dec 2026, 09-05.pdf');
    });
  });

  group('expiry calendar', () {
    test('all-day event with alerts 30 and 7 days before', () {
      final ics = buildExpiryCalendar(
        [ExpiryReminder(id: 'abc', title: 'Trade License, 2026', expiry: DateTime(2027, 6, 30), detail: 'Licences')],
        now: DateTime.utc(2026, 12, 21, 4),
      );
      expect(ics, contains('BEGIN:VCALENDAR\r\n'));
      expect(ics, contains('DTSTART;VALUE=DATE:20270630'));
      expect(ics, contains('DTEND;VALUE=DATE:20270701'));
      expect(ics, contains(r'Trade License\, 2026'));
      expect(ics, contains('TRIGGER:-P30D'));
      expect(ics, contains('TRIGGER:-P7D'));
      expect(ics, contains('UID:abc@smartdocs.freebangla.com'));
      expect(ics, contains('DTSTAMP:20261221T040000Z'));
      for (final line in ics.split('\r\n')) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      }
    });
  });

  group('vault features', () {
    late MemoryBridge bridge;
    late LiveRepository repo;
    var now = DateTime(2026, 12, 21, 10);

    setUp(() {
      now = DateTime(2026, 12, 21, 10);
      bridge = MemoryBridge();
      repo = LiveRepository(bridge, clock: () => now);
      repo.setWorkspace(name: 'My Company', kind: 'company');
    });

    test('camera scan files one PDF made of the pages', () async {
      bridge.nextScan = [ScanPage(jpeg: jpeg, width: 800, height: 1100), ScanPage(jpeg: jpeg, width: 800, height: 1100)];
      await repo.scanDocument();
      final item = repo.intake().single;
      expect(item.fileName, startsWith('Scan 21 Dec 2026'));
      final original = bridge.originals.values.single;
      expect(latin1.decode(original), contains('/Count 2'));
    });

    test('cancelled camera scan adds nothing', () async {
      expect(await repo.scanDocument(), isNull);
      expect(repo.isEmpty, isTrue);
    });

    test('remove goes to Trash, restore brings it back with the original', () async {
      bridge.texts['tl.pdf'] = 'Trade License 2026 valid till 10/01/2027';
      await repo.addPicked([file('tl.pdf', 'x')]);
      final id = repo.documents().single.id;
      await repo.removeFromVault(id);
      expect(repo.documents(), isEmpty);
      expect(repo.trash().single.id, id);
      expect(bridge.originals, isNotEmpty);

      // Survives a reload.
      final again = LiveRepository(bridge, clock: () => now);
      expect(again.trash().single.id, id);

      await again.restoreFromTrash(id);
      expect(again.trash(), isEmpty);
      expect(again.documents().single.id, id);
      expect(again.documents().single.history.first.title, 'Restored from Trash');
    });

    test('delete forever removes the original; Trash empties itself after 30 days', () async {
      await repo.addPicked([file('a.pdf', 'a'), file('b.pdf', 'b')]);
      final ids = repo.intake().map((i) => i.id).toList();
      await repo.removeFromVault(ids[0]);
      await repo.removeFromVault(ids[1]);
      await repo.deleteForever(ids[0]);
      expect(repo.trash().length, 1);
      expect(bridge.originals.keys.any((k) => k.endsWith(ids[0])), isFalse);

      now = now.add(const Duration(days: 31));
      final later = LiveRepository(bridge, clock: () => now);
      await Future<void>.delayed(Duration.zero);
      expect(later.trash(), isEmpty);
      expect(bridge.originals, isEmpty);
    });

    test('adding a trashed file again takes it out of Trash', () async {
      await repo.addPicked([file('a.pdf', 'a')]);
      final id = repo.intake().single.id;
      await repo.removeFromVault(id);
      await repo.addPicked([file('a.pdf', 'a')]);
      expect(repo.trash(), isEmpty);
      expect(repo.intake().single.id, id);
    });

    test('expiry reminders download one calendar file', () async {
      bridge.texts['tl.pdf'] = 'Trade License 2026 valid till 10/01/2027';
      bridge.texts['tin.pdf'] = 'TIN certificate';
      await repo.addPicked([file('tl.pdf', 'x'), file('tin.pdf', 'y')]);
      final msg = await repo.exportReminders();
      expect(msg, contains('alendar file'));
      expect(bridge.downloads.single, endsWith('.ics'));
      final ics = utf8.decode(bridge.lastDownload!);
      expect(ics, contains('DTSTART;VALUE=DATE:20270110'));
      expect(RegExp('BEGIN:VEVENT').allMatches(ics).length, 1);
    });
  });
}
