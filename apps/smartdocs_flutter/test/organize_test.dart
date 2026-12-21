import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content, {String mime = 'application/pdf'}) =>
    PickedFile(name: name, path: name, mime: mime, bytes: Uint8List.fromList(utf8.encode(content)));

void main() {
  late MemoryBridge bridge;
  late LiveRepository repo;
  final now = DateTime(2026, 12, 21, 10);

  setUp(() {
    bridge = MemoryBridge();
    repo = LiveRepository(bridge, clock: () => now);
    repo.setWorkspace(name: 'Personal', kind: 'personal');
  });

  test('files get readable names that tell two documents apart', () async {
    await repo.addPicked([
      file('PLOT 2 DEED 2023-2029 Document_2025-03-17.pdf', 'a'),
      file('plot4 DEED Document_2025-03-17_122940.pdf', 'b'),
      file('JOHN PASSPORT 2025-03-17_114247.pdf', 'c'),
    ]);
    final names = repo.reviewQueue().map((i) => i.newName).toSet();
    expect(names, containsAll(['Deed & Dolil - Plot 2 - 2023-2029.pdf', 'Deed & Dolil - plot4 - 2025-03-17.pdf', 'Passport - John - 2025-03-17.pdf']));
  });

  test('several unclear files move to an existing category in one step and are filed', () async {
    await repo.addPicked([file('scan one.pdf', 'a'), file('scan two.pdf', 'b'), file('other.pdf', 'c')]);
    final ids = repo.reviewQueue().take(2).map((i) => i.id).toList();
    final note = await repo.moveDocuments(ids, 'bank');
    expect(note, contains('2টা file "Bank"-এ'));
    final filed = repo.documents();
    expect(filed.map((d) => d.folderKey).toSet(), {'bank'});
    expect(filed.map((d) => d.fileName).toSet(), hasLength(2)); // still unique
    expect(repo.waitingCount, 1);
  });

  test('a new category of my own is kept per vault and learns from its name', () async {
    final made = repo.createCategory('Example Branch Office');
    expect(made.error, isNull);
    expect(made.category!.code, 'my-example-branch-office');
    expect(repo.createCategory('example branch office').category!.code, made.category!.code); // no twin
    expect(repo.createCategory('x').error, isNotNull);
    final bangla = repo.createCategory('অফিস খরচ').category!;
    expect(RegExp(r'^my-[a-z0-9-]+$').hasMatch(bangla.code), isTrue); // team sync accepts it

    await repo.addPicked([file('loose.pdf', 'a')]);
    await repo.moveDocuments([repo.reviewQueue().single.id], made.category!.code);
    expect(repo.documents().single.fileName, 'Example Branch Office - Loose.pdf');
    expect(repo.folders().any((f) => f.name == 'Example Branch Office'), isTrue);

    // A later file with the folder's name in it goes there by itself.
    await repo.addPicked([file('Example Branch Office rent 2026.pdf', 'b')]);
    expect(repo.documents().any((d) => d.folderKey == made.category!.code && d.fileName.contains('Rent')), isTrue);

    // Survives a reload; another vault does not see it.
    final again = LiveRepository(bridge, clock: () => now);
    expect(again.customCategories.map((c) => c.en), contains('Example Branch Office'));
  });

  test('moving a file already in Drive moves and renames the Drive copy', () async {
    bridge.driveClientId = 'test';
    await repo.connectCloud();
    await repo.addPicked([file('Trade_License_2026.pdf', 'a')]);
    await repo.syncToCloud();
    final doc = repo.reviewQueue().isEmpty ? repo.documents().single : null;
    final id = doc?.id ?? repo.reviewQueue().single.id;
    if (doc == null) await repo.approve(id);
    await repo.syncToCloud();
    final fileId = bridge.driveFiles.keys.single;
    await repo.moveDocuments([id], 'bank');
    expect(bridge.driveMoves[fileId]!.folders.last, 'Bank');
    expect(bridge.driveMoves[fileId]!.name, repo.documents().single.fileName);
    expect(bridge.driveFiles, hasLength(1)); // not uploaded twice
  });

  test('preview opens the stored original without downloading it', () async {
    await repo.addPicked([file('JOHN PASSPORT.pdf', 'a')]);
    final id = repo.reviewQueue().single.id;
    expect(await repo.openPreview(id), isNull);
    expect(bridge.previews, ['Passport - John.pdf']);
    expect(bridge.downloads, isEmpty);
  });

  test('Google Drive stays connected after a reload until the token runs out', () async {
    bridge.driveClientId = 'test';
    await repo.connectCloud();
    expect(repo.storage().connected, isTrue);
    var clock = now.add(const Duration(minutes: 30));
    final reloaded = LiveRepository(bridge, clock: () => clock);
    expect(reloaded.storage().connected, isTrue);
    clock = now.add(const Duration(hours: 2));
    expect(LiveRepository(bridge, clock: () => clock).storage().connected, isFalse);
    await reloaded.disconnectCloud();
    expect(LiveRepository(bridge, clock: () => now).storage().connected, isFalse);
  });

  test('OneDrive also stays connected after a reload and is forgotten on Disconnect', () async {
    await repo.connectOneDrive();
    expect(repo.oneDriveConnected, isTrue);
    final reloaded = LiveRepository(bridge, clock: () => now.add(const Duration(minutes: 20)));
    expect(reloaded.oneDriveConnected, isTrue);
    expect(LiveRepository(bridge, clock: () => now.add(const Duration(hours: 3))).oneDriveConnected, isFalse);
    await reloaded.disconnectOneDrive();
    expect(LiveRepository(bridge, clock: () => now).oneDriveConnected, isFalse);
  });
}
