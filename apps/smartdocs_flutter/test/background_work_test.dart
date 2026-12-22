import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content) =>
    PickedFile(name: name, path: name, mime: 'application/pdf', bytes: Uint8List.fromList(utf8.encode(content)));

/// Counts what a fresh page would find saved when the third file is read.
class _PeekBridge extends MemoryBridge {
  int? savedBeforeThird;

  @override
  Future<String> extractText(PickedFile file) async {
    if (file.name.startsWith('c_')) {
      final again = LiveRepository(this, clock: () => DateTime(2026, 12, 22, 9));
      savedBeforeThird = again.documents().length + again.waitingCount;
      again.dispose();
    }
    return super.extractText(file);
  }
}

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  final now = DateTime(2026, 12, 22, 9);

  test('a batch keeps the screen awake, rests without timers, and lets go once done', () async {
    final bridge = MemoryBridge();
    final repo = LiveRepository(bridge, clock: () => now);
    await repo.addPicked([file('a_note.pdf', '1'), file('b_note.pdf', '2'), file('c_note.pdf', '3')]);
    await settle();
    expect(bridge.keepWorkingCalls, [true, false]);
    expect(bridge.yields, greaterThanOrEqualTo(2));
    repo.dispose();
  });

  test('while the app is hidden every file is saved at once, not every tenth', () async {
    final visible = _PeekBridge();
    final repo1 = LiveRepository(visible, clock: () => now);
    await repo1.addPicked([file('a_1.pdf', '1'), file('b_1.pdf', '2'), file('c_1.pdf', '3')]);
    expect(visible.savedBeforeThird, 0);
    repo1.dispose();

    final hidden = _PeekBridge()..hidden = true;
    final repo2 = LiveRepository(hidden, clock: () => now);
    await repo2.addPicked([file('a_2.pdf', '1'), file('b_2.pdf', '2'), file('c_2.pdf', '3')]);
    expect(hidden.savedBeforeThird, 2);
    repo2.dispose();
  });

  test('Drive copies that stopped while hidden go on by themselves when the app is back', () async {
    final bridge = MemoryBridge()..driveClientId = 'test';
    final repo = LiveRepository(bridge, clock: () => now);
    repo.setWorkspace(name: 'Example Traders', kind: 'company');
    await repo.connectCloud();
    bridge.failUploads = true; // the network went away while the phone was locked
    await repo.addPicked([file('Trade_License_2026.pdf', 'a'), file('TIN_certificate.pdf', 'b')]);
    final filed = repo.documents().where((d) => d.status != DocStatus.verified).length;
    expect(filed, greaterThan(0));

    bridge.failUploads = false;
    bridge.showPage();
    await settle();
    expect(repo.documents().every((d) => d.status == DocStatus.verified), isTrue);
    expect(repo.notice.value, contains('বাকি ছিল'));

    // Coming back again soon does nothing more.
    final uploads = bridge.uploads;
    bridge.showPage();
    await settle();
    expect(bridge.uploads, uploads);
    repo.dispose();
  });

  test('a Drive copy that is there but did not match is not sent again unasked', () async {
    final bridge = MemoryBridge()..driveClientId = 'test';
    final repo = LiveRepository(bridge, clock: () => now);
    bridge.md5Override = 'deadbeef';
    await repo.addPicked([file('Trade_License_2026.pdf', 'a')]);
    await repo.connectCloud();
    final uploads = bridge.uploads;
    bridge.md5Override = null;
    bridge.showPage();
    await settle();
    expect(bridge.uploads, uploads);
    expect(repo.documents().single.status, DocStatus.failed);
    repo.dispose();
  });
}
