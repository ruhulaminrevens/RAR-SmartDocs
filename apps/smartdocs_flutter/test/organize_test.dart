import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/data/drive_link.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/ui/widgets/common.dart' show labelForStatus;
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content, {String mime = 'application/pdf'}) =>
    PickedFile(name: name, path: name, mime: mime, bytes: Uint8List.fromList(utf8.encode(content)));

class FakeDriveLink implements DriveLink {
  bool linked = false;
  bool signedIn = true;
  String? notConfigured;
  int tokens = 0;
  final codes = <String>[];

  @override
  bool get canLinkDrive => signedIn;

  @override
  Future<DriveGrant> linkDrive(String code) async {
    if (notConfigured != null) throw const DriveLinkError('not_configured');
    codes.add(code);
    linked = true;
    return const DriveGrant(token: 'server-token-0', expiresIn: Duration(hours: 1), email: 'office@example.test');
  }

  @override
  Future<DriveGrant?> driveToken() async {
    if (notConfigured != null) throw const DriveLinkError('not_configured');
    if (!linked) return null;
    tokens++;
    return DriveGrant(token: 'server-token-$tokens', expiresIn: const Duration(hours: 1));
  }

  @override
  Future<void> unlinkDrive() async => linked = false;
}

/// A link whose sign-in comes back a moment after the app starts.
class LateSignInLink extends FakeDriveLink with ChangeNotifier {
  void signIn() {
    signedIn = true;
    notifyListeners();
  }
}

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

  test('a filed document can still be corrected: year, category and expiry', () async {
    await repo.addPicked([file('scan return.pdf', 'a')]);
    final id = repo.reviewQueue().single.id;
    await repo.approve(id, categoryCode: 'tax', year: '2020');
    var doc = repo.documents().single;
    expect(doc.folderKey, 'tax/2020');
    expect(doc.year, '2020');
    expect(doc.categoryCode, 'tax');

    final note = await repo.editFiled(id, categoryCode: 'tax', year: '2021', expiry: DateTime(2027, 6, 30));
    expect(note, contains('ঠিক করা হয়েছে'));
    doc = repo.documents().single;
    expect(doc.folderKey, 'tax/2021');
    expect(doc.year, '2021');
    expect(doc.expiryDate, DateTime(2027, 6, 30));
    expect(doc.history.map((h) => h.title), contains('Year corrected'));
    expect(repo.folders().any((f) => f.key == 'tax/2020'), isFalse);

    expect(await repo.editFiled(id, categoryCode: 'tax', year: '21'), 'Use a four-digit year.');
    expect(await repo.editFiled(id, categoryCode: 'tax', year: '2021', expiry: DateTime(2027, 6, 30)), 'কিছু বদলায়নি।');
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

  group('Google Drive that stays connected through the server', () {
    test('signed in: linked once with a code, then fresh tokens without any popup', () async {
      bridge.driveClientId = 'test';
      final link = FakeDriveLink();
      repo.driveLink = link;
      await repo.connectCloud();
      expect(link.codes, ['test-code']);
      expect(repo.storage().connected, isTrue);
      expect(repo.driveAccount, 'office@example.test');

      // Days later: a new app start asks the server, not Google's popup.
      final later = now.add(const Duration(days: 3));
      final reopened = LiveRepository(bridge, clock: () => later)..driveLink = link;
      await Future<void>.delayed(Duration.zero);
      expect(reopened.storage().connected, isTrue);
      expect(link.codes, hasLength(1));
      expect(link.tokens, greaterThan(0));

      // Disconnect unlinks it on the server too.
      await reopened.disconnectCloud();
      expect(link.linked, isFalse);
      expect(LiveRepository(bridge, clock: () => later).storage().connected, isFalse);
    });

    test('an hour-long browser connection can be made lasting with one tap', () async {
      bridge.driveClientId = 'test';
      final link = FakeDriveLink()..notConfigured = 'yes';
      repo.driveLink = link;
      await repo.connectCloud();
      expect(repo.driveLinked, isFalse);

      link.notConfigured = null; // the owner added the server secret
      final note = await repo.keepDriveConnected();
      expect(note, contains('দিনের পর দিন'));
      expect(repo.driveLinked, isTrue);
      expect(link.codes, ['test-code']);
    });

    test('server not set up yet: falls back to the hour-long browser token', () async {
      bridge.driveClientId = 'test';
      final link = FakeDriveLink()..notConfigured = 'yes';
      repo.driveLink = link;
      await repo.connectCloud();
      expect(repo.storage().connected, isTrue);
      expect(link.codes, isEmpty); // no second popup before the browser token
    });

    test('signed out: the browser token is used and nothing goes to the server', () async {
      bridge.driveClientId = 'test';
      final link = FakeDriveLink()..signedIn = false;
      repo.driveLink = link;
      await repo.connectCloud();
      expect(link.codes, isEmpty);
      expect(repo.storage().connected, isTrue);
    });
  });

  test('a Drive copy that fails says why, and a lapsed access is renewed and retried', () async {
    bridge.driveClientId = 'test';
    final link = FakeDriveLink();
    repo.driveLink = link;
    await repo.connectCloud();
    bridge.failUploads = true;
    await repo.addPicked([file('PLOT 9 DEED.pdf', 'a')]);
    await repo.approve(repo.reviewQueue().single.id, categoryCode: 'deed');
    var doc = repo.documents().single;
    expect(doc.status.name, 'failed');
    expect(doc.cloudProblem, contains('Internet'));

    bridge.failUploads = false;
    bridge.expireNextUpload = true;
    await repo.syncToCloud();
    doc = repo.documents().single;
    expect(doc.cloudProblem, isNull);
    expect(doc.googleDriveVerified, isTrue);
  });

  test('unwanted files: rejected together, trashed together, and emptied with their Drive copies', () async {
    bridge.driveClientId = 'test';
    repo.driveLink = FakeDriveLink();
    await repo.connectCloud();
    await repo.addPicked([file('scan one.pdf', 'a'), file('scan two.pdf', 'b'), file('scan three.pdf', 'c')]);
    final ids = repo.reviewQueue().map((i) => i.id).toList();
    await repo.rejectMany(ids.take(2));
    expect(repo.reviewQueue().map((i) => i.id), [ids[2]]); // rejected ones leave the queue at once

    await repo.approve(ids[2], categoryCode: 'deed');
    final doc = repo.documents().single;
    expect(doc.googleDriveVerified, isTrue);
    await repo.removeMany([doc.id]);
    expect(repo.documents(), isEmpty);
    expect(repo.trash().single.driveLink, isNotNull);

    final note = await repo.emptyTrash(alsoCloud: true);
    expect(repo.trash(), isEmpty);
    expect(bridge.driveTrashed, hasLength(1));
    expect(note, contains('Drive-এর Trash'));
  });

  test('delete forever keeps the Drive copy unless asked', () async {
    bridge.driveClientId = 'test';
    repo.driveLink = FakeDriveLink();
    await repo.connectCloud();
    await repo.addPicked([file('PLOT 7 DEED.pdf', 'a')]);
    await repo.approve(repo.reviewQueue().single.id, categoryCode: 'deed');
    final id = repo.documents().single.id;
    await repo.removeFromVault(id);
    await repo.deleteForever(id);
    expect(bridge.driveTrashed, isEmpty);
  });

  test('a file approved while Drive access has lapsed is still sent at once', () async {
    bridge.driveClientId = 'test';
    final link = FakeDriveLink();
    repo.driveLink = link;
    await repo.connectCloud();
    // Hours later the saved access has run out; the app was just opened.
    final later = LiveRepository(bridge, clock: () => now.add(const Duration(hours: 5)))..driveLink = link;
    await later.addPicked([file('PLOT 8 DEED.pdf', 'a')]);
    await later.approve(later.reviewQueue().single.id, categoryCode: 'deed');
    expect(later.documents().single.googleDriveVerified, isTrue);
    expect(labelForStatus(DocStatus.uploading), 'Upload pending');
    expect(labelForStatus(DocStatus.sending), 'Uploading…');
  });

  test('a linked Drive stays linked across vault switches and a late sign-in', () async {
    bridge.driveClientId = 'test';
    final link = LateSignInLink();
    repo.driveLink = link;
    await repo.connectCloud();
    expect(repo.driveLinked, isTrue);

    // Next morning: the app opens signed out for a moment, then sign-in returns.
    link.signedIn = false;
    final morning = LiveRepository(bridge, clock: () => now.add(const Duration(hours: 14)))..driveLink = link;
    await Future<void>.delayed(Duration.zero);
    expect(morning.driveLinked, isFalse);
    link.signIn();
    await Future<void>.delayed(Duration.zero);
    expect(morning.driveLinked, isTrue);
    expect(morning.storage().connected, isTrue);

    // Switching to another vault keeps the same lasting Drive.
    final other = morning.ensureSpace('Second Co', 'company');
    morning.switchSpace(other.id);
    await Future<void>.delayed(Duration.zero);
    expect(morning.driveLinked, isTrue);
    expect(morning.storage().connected, isTrue);
  });

  test('a paper naming a sister company goes to that company vault, and filed ones can be moved', () async {
    final sister = repo.ensureSpace('SAMPLE TRADING LTD.', 'company');
    final holding = repo.ensureSpace('My Company', 'company');
    repo.switchSpace(holding.id);
    bridge.texts['scan 01.pdf'] = 'Income Tax Certificate. Name of assessee: SAMPLE TRADING LTD. Year 2025-2026';
    await repo.addPicked([file('scan 01.pdf', 'a')]);
    // The app opens the company the paper belongs to.
    expect(repo.workspace.name, 'SAMPLE TRADING LTD.');
    expect(repo.documents().length + repo.reviewQueue().length, 1);
    repo.switchSpace(holding.id);
    expect(repo.documents().length + repo.reviewQueue().length, 0);

    // One that stayed behind is moved by hand, with its history.
    await repo.addPicked([file('PLOT 3 DEED.pdf', 'b')]);
    final id = (repo.documents().isNotEmpty ? repo.documents().first.id : repo.reviewQueue().first.id);
    if (repo.documents().isEmpty) await repo.approve(id, categoryCode: 'deed');
    final note = await repo.moveToVault([id], sister.id);
    expect(note, contains('SAMPLE TRADING LTD.'));
    expect(repo.documents(), isEmpty);
    final after = LiveRepository(bridge, clock: () => now)..switchSpace(sister.id);
    final moved = after.documents().where((d) => d.id == id).single;
    expect(moved.history.any((h) => h.title == 'Moved to vault'), isTrue);
    expect(moved.hasOriginal, isTrue);
    expect(await after.preview(id), isNotNull);
  });

  test('cloud errors read as plain sentences', () {
    expect(cloudProblemText('Drive 401: x'), contains('অনুমতির সময়'));
    expect(cloudProblemText('Drive 403: storageQuotaExceeded'), contains('জায়গা নেই'));
    expect(cloudProblemText('Drive 404: File not found'), contains('folder'));
  });

  test('a PDF shows its real pages, drawn once and reused', () async {
    bridge.pdfPages = [Uint8List.fromList([1, 2, 3]), Uint8List.fromList([4, 5, 6])];
    await repo.addPicked([file('scan.pdf', 'a')]);
    final id = repo.reviewQueue().single.id;
    final first = repo.pdfPages(id, maxPages: 3);
    expect(identical(first, repo.pdfPages(id, maxPages: 3)), isTrue);
    expect(await first, hasLength(2));
    expect(await repo.pdfPages(id, maxPages: 1), hasLength(1));
  });
}
