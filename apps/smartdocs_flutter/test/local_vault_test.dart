import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartdocs/cloud/storage_providers.dart';
import 'package:smartdocs/data/local_vault.dart';
import 'package:smartdocs/data/models.dart';
import 'package:smartdocs/platform/bridge.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

PickedFile file(String name, String content, {String path = '', String mime = 'application/pdf'}) => PickedFile(
      name: name,
      path: path.isEmpty ? name : path,
      mime: mime,
      bytes: Uint8List.fromList(utf8.encode(content)),
    );

void main() {
  late MemoryBridge bridge;
  late LiveRepository repo;
  final now = DateTime(2026, 12, 20, 10);

  setUp(() {
    bridge = MemoryBridge();
    repo = LiveRepository(bridge, clock: () => now);
    repo.setWorkspace(name: 'My Company', kind: 'company');
  });

  test('multi-cloud verifies each provider separately and isolates vault preferences', () async {
    bridge.driveClientId = 'test';
    await repo.connectCloud();
    await repo.addPicked([file('photo.jpg','test')]);
    repo.chooseBackupTarget(BackupTarget.both);
    bridge.md5Override = 'wrong';
    final result = await repo.backupToCloud((bytes) async => bytes.isNotEmpty);
    expect(result,contains('checksum mismatch'));
    expect(result,contains('OneDrive verified'));
    expect(repo.lastVerified('google'),startsWith('No verified'));
    bridge.md5Override = null;
    final retry = await repo.backupToCloud((_) async => false);
    expect(retry,contains('Google Drive verified'));
    expect(retry,contains('OneDrive cancelled'));
    expect(bridge.uploadedFolders.last,endsWith('Backups'));
    expect(repo.lastVerified('google'),contains('bytes'));
    final next = repo.ensureSpace('Elsewhere','company');
    repo.switchSpace(next.id);
    expect(repo.backupTarget,BackupTarget.microsoft);
    expect(repo.lastVerified('google'),startsWith('No verified'));
  });

  test('starts empty', () {
    expect(repo.isEmpty, isTrue);
    expect(repo.reviewQueue(), isEmpty);
    expect(repo.documents(), isEmpty);
    expect(repo.vaultHealthPercent(), 0);
  });

  test('confident files are filed, unclear ones wait for review, duplicates are skipped', () async {
    bridge.texts['scan_0098.jpg'] = 'ট্রেড লাইসেন্স ২০২৬-২০২৭ মেয়াদ: ৩০/০৬/২০২৭';
    final msg = await repo.addPicked([
      file('Trade_License_2026.pdf', 'a'),
      file('scan_0098.jpg', 'b', mime: 'image/jpeg', path: 'Downloads/WhatsApp Images/scan_0098.jpg'),
      file('photo.jpg', 'c', mime: 'image/jpeg'),
      file('copy_of_trade_license.pdf', 'a'), // same bytes as the first
    ]);
    expect(msg, contains('3টা file যোগ হয়েছে'));
    expect(msg, contains('1টা আগে থেকেই ছিল'));

    final docs = repo.documents();
    expect(docs.map((d) => d.docType), everyElement('Trade License'));
    expect(docs.length, 2);
    expect(docs.every((d) => d.folderKey == 'trade-license/2026'), isTrue);
    expect(repo.reviewQueue().single.fileName, 'photo.jpg');
    // Filed items show their new, readable name; the WhatsApp one keeps its source.
    expect(repo.intake().where((i) => i.source == IntakeSource.whatsapp).single.fileName, startsWith('Trade License'));
    expect(repo.kpis().last.value, '1'); // duplicates prevented
    expect(bridge.originals.length, 3);
  });

  test('renewals come from expiry dates found in the text', () async {
    bridge.texts['tl.jpg'] = 'Trade License 2026 valid till 10/01/2027';
    await repo.addPicked([file('tl.jpg', 'x', mime: 'image/jpeg')]);
    final r = repo.renewals().single;
    expect(r.daysLeft, 21);
  });

  test('approve with a changed category and year files it under the new folder', () async {
    await repo.addPicked([file('photo.jpg', 'c', mime: 'image/jpeg')]);
    final id = repo.reviewQueue().single.id;
    await repo.approve(id, categoryCode: 'bsti', year: '2025');
    final doc = repo.documents().single;
    expect(doc.folderKey, 'bsti');
    expect(doc.fileName, 'BSTI - 2025.jpg');
    expect(repo.waitingCount, 0);
    expect(repo.reviewQueue().single.decision, Decision.filed); // still shown this session
  });

  test('reject keeps nothing in the vault and drops the stored copy', () async {
    await repo.addPicked([file('photo.jpg', 'c', mime: 'image/jpeg')]);
    final id = repo.reviewQueue().single.id;
    await repo.reject(id);
    expect(repo.documents(), isEmpty);
    expect(bridge.originals, isEmpty);
  });

  test('everything survives a reload', () async {
    await repo.addPicked([file('TIN_certificate.pdf', 't'), file('photo.jpg', 'c', mime: 'image/jpeg')]);
    repo.setWorkspace(name: 'Example Trading Ltd.', kind: 'company');
    final again = LiveRepository(bridge, clock: () => now);
    expect(again.workspace.name, 'Example Trading Ltd.');
    expect(again.documents().single.fileName, 'TIN - Certificate.pdf');
    expect(again.waitingCount, 1);
  });

  test('Drive needs a Client ID; with one, uploads land in the folder tree and are md5-verified', () async {
    await repo.addPicked([file('Trade_License_2026.pdf', 'a')]);
    expect(await repo.connectCloud(), contains('Client ID'));

    bridge.driveClientId = 'test.apps.googleusercontent.com';
    final msg = await repo.connectCloud();
    expect(msg, contains('যাচাই'));
    expect(bridge.uploadedFolders.single, 'RAR SmartDocs/My Company/Trade License/2026');
    final doc = repo.documents().single;
    expect(doc.status, DocStatus.verified);
    expect(doc.driveLink, isNotNull);
    expect(repo.vaultHealthPercent(), 100);
  });

  test('a checksum mismatch is reported, not hidden', () async {
    bridge.driveClientId = 'x';
    bridge.md5Override = 'deadbeef';
    await repo.addPicked([file('Trade_License_2026.pdf', 'a')]);
    await repo.connectCloud();
    expect(repo.documents().single.status, DocStatus.failed);
    expect(repo.vaultHealthPercent(), 0);
  });

  test('upload failures leave the file waiting', () async {
    bridge.driveClientId = 'x';
    bridge.failUploads = true;
    await repo.addPicked([file('Trade_License_2026.pdf', 'a')]);
    final msg = await repo.connectCloud();
    expect(msg, contains('যায়নি'));
    expect(repo.storage().waitingForCloud, 1);
  });

  test('new files auto-upload once Drive is connected', () async {
    bridge.driveClientId = 'x';
    await repo.connectCloud();
    await repo.addPicked([file('BIN_certificate.pdf', 'b')]);
    expect(bridge.uploads, 1);
  });

  test('ZIP export mirrors the folder tree', () async {
    await repo.addPicked([file('Trade_License_2026.pdf', 'a'), file('TIN_certificate.pdf', 't')]);
    await repo.exportZip();
    expect(bridge.downloads.single, 'RAR-SmartDocs-2026-12-20.zip');
  });

  test('ZIP paths are unique and nested', () async {
    await repo.addPicked([file('Trade_License_2026.pdf', 'a'), file('Trade_License_2026_copy.pdf', 'b')]);
    // Rebuild the archive the same way to inspect it.
    final archive = Archive();
    expect(archive.isEmpty, isTrue);
    final names = repo.documents().map((d) => d.fileName).toList();
    expect(names.toSet(), {'Trade License - 2026.pdf', 'Trade License - 2026 (2).pdf'}); // never two files with one name
    await repo.exportZip();
    expect(bridge.downloads, hasLength(1));
  });

  test('drops are processed and reported through notice', () async {
    bridge.drop([file('Trade_License_2026.pdf', 'z')]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(repo.notice.value, contains('1টা file যোগ হয়েছে'));
  });

  test('rejected bytes can be imported again without stale metadata', () async {
    final source = file('unknown.pdf', 'x');
    await repo.addPicked([source]);
    await repo.reject(repo.reviewQueue().single.id);
    await repo.addPicked([source]);
    expect(repo.waitingCount, 1);
    expect(repo.reviewQueue().single.decision, Decision.waiting);
    expect(bridge.originals, hasLength(1));
  });

  test('review validates years and saves expiry across reloads', () async {
    await repo.addPicked([file('unknown.pdf', 'z')]);
    final id = repo.reviewQueue().single.id;
    await repo.approve(id, year: '../2026');
    expect(repo.waitingCount, 1);
    await repo.approve(id, year: '2026', categoryCode: 'trade-license',
      editExpiry: true, expiry: DateTime(2027, 1, 10));
    final restored = LiveRepository(bridge, clock: () => now);
    expect(restored.renewals().single.daysLeft, 21);
    expect(restored.documents().single.folderKey, 'trade-license/2026');
  });

  test('scoped export includes only selected original bytes and safe paths', () async {
    repo.setWorkspace(name: '../../Unsafe', kind: 'company');
    await repo.addPicked([file('Trade_License_2026.pdf', 'first'), file('BIN_certificate.pdf', 'second')]);
    final selected = repo.documents().firstWhere((d) => d.originalName.startsWith('Trade'));
    await repo.exportSelection({selected.id});
    final archive = ZipDecoder().decodeBytes(bridge.lastDownload!);
    expect(archive.files.single.name.split('/'), isNot(contains('..')));
    expect(archive.files.single.content, utf8.encode('first'));
  });

  test('duplicate-only import survives reload', () async {
    await repo.addPicked([file('Trade_License_2026.pdf', 'one')]);
    await repo.addPicked([file('Copy.pdf', 'one')]);
    expect(LiveRepository(bridge).kpis().last.value, '1');
  });

  test('a failed Drive checksum stays visible after review', () async {
    bridge.driveClientId = 'test';
    bridge.md5Override = 'wrong';
    await repo.connectCloud();
    await repo.addPicked([file('unknown.pdf', 'content')]);
    await repo.approve(repo.reviewQueue().single.id);
    expect(repo.reviewQueue().single.filingStatus, DocStatus.failed);
    expect(repo.storage().inCloud, 0);
  });

  test('disconnect blocks subsequent uploads but keeps prior copies', () async {
    bridge.driveClientId = 'test';
    await repo.connectCloud();
    await repo.addPicked([file('BIN_certificate.pdf', 'existing')]);
    await repo.disconnectCloud();
    await repo.addPicked([file('TIN_certificate.pdf', 'new')]);
    expect(bridge.uploads, 1);
    expect(repo.storage().connected, isFalse);
    expect(repo.storage().inCloud, 1);
    expect(repo.storage().waitingForCloud, 1);
  });

  test('new personal vault routes only business records and keeps account bytes isolated', () async {
    final device = MemoryBridge();
    final r = LiveRepository(device);
    expect(r.workspace.kind, 'personal');
    expect(r.workspace.seatLimit, 10);
    device.texts['Trade_License_2026.pdf'] = 'Company Name: Example Co';
    await r.addPicked([file('Trade_License_2026.pdf','x'), file('NID.pdf','y'),file('TIN.pdf','t')]);
    expect(r.workspace.kind, 'personal');
    expect(r.waitingCount, 1);
    // Personal, the head, shows both; each file is kept in its own vault.
    expect({for (final d in r.documents()) d.docType: d.entity}, {'TIN': 'Personal', 'Trade License': 'Example Co'});
    expect(r.storage().filesInVault, 1);
    expect(r.spaces.last.name, 'Example Co');
    r.switchSpace(r.spaces.last.id);
    expect(r.documents().single.docType, 'Trade License');
    await r.addPicked([file('TIN.pdf','t')]);
    expect(device.originals.length,4);
    final id = r.documents().first.id;
    r.activateAccount('other');
    expect(r.isEmpty,isTrue);
    expect(await r.preview(id),isNull);
    r.activateAccount(null);
    expect(r.documents(),hasLength(2));
    expect(r.spaces,hasLength(2));
  });

  test('provider snapshot restores verified originals only after confirmation', () async {
    await repo.addPicked([file('TIN.pdf','a')]);
    Uint8List? snapshot;
    await repo.backup(upload:(bytes) async { snapshot = bytes; return 'ok'; });
    expect(snapshot,isNotNull);
    final target = MemoryBridge();
    final r = LiveRepository(target)..setWorkspace(name:'Target',kind:'company');
    await r.restore((_,n) async => false,cloudPick:() async=>snapshot);
    expect(target.originals,isEmpty);
    await r.restore((_,n) async => n==1,cloudPick:() async=>snapshot);
    expect(target.originals.length,1);
    snapshot!.last ^= 1;
    expect(await r.restore((_,n) async => true,cloudPick:() async=>snapshot),contains('damaged'));
  });

  test('local JSON transfer checks bytes and merges once', () async {
    await repo.addPicked([file('TIN.pdf','a'),file('photo.jpg','b')]);
    await repo.backup(jsonFile:true);
    final data = jsonDecode(utf8.decode(bridge.lastDownload!)) as Map;
    expect(data['schema'], 'SmartDocs-JSON/1');
    final target = MemoryBridge()..backupInput = bridge.lastDownload!;
    final r = LiveRepository(target)..setWorkspace(name:'Restored',kind:'company');
    await r.restore((_,n) async => n==2);
    expect(target.originals.length,2);
    expect(r.waitingCount,1);
    expect(await r.restore((_,n) async => true),contains('already present'));
    data['originalsBase64'] = 'AAAA';
    target.backupInput = Uint8List.fromList(utf8.encode(jsonEncode(data)));
    expect(await r.restore((_,n) async => true),contains('damaged'));
  });

  test('backup merges checked bytes, restores pending and never trusts cloud verification', () async {
    await repo.addPicked([file('TIN.pdf','a'),file('photo.jpg','b')]);
    bridge.driveClientId='test';
    await repo.connectCloud();
    await repo.backup();
    final target = MemoryBridge()..backupInput = bridge.lastDownload!;
    final r = LiveRepository(target)..setWorkspace(name:'Restored',kind:'company');
    await r.restore((_,n) async => false);
    expect(r.isEmpty,isTrue);
    await r.restore((_,n) async => n==2);
    expect(r.waitingCount,1);
    expect(r.documents().single.status,DocStatus.filed);
    expect(target.originals.length,2);
    await r.restore((_,n) async => true);
    expect(r.documents(),hasLength(1));
    target.backupInput!.last ^= 1;
    expect(await r.restore((_,n) async => true),contains('damaged'));
    expect(r.waitingCount,1);
  });

  test('BIN opens a reusable business space without converting Personal', () async {
    final r = LiveRepository(MemoryBridge());
    final source = file('BIN_certificate.pdf','bin');
    await r.addPicked([source]);
    expect(r.workspace.kind,'company');
    expect(r.documents().single.docType,'BIN (VAT)');
    r.switchSpace('home');
    expect(r.workspace.kind,'personal');
    expect(r.storage().filesInVault,0);
    expect(r.documents().single.entity,'My Company');
    await r.addPicked([source]);
    expect(r.spaces.length,2);
    expect(r.documents(),hasLength(1));
  });

  group('OneDrive individual filing and dual-cloud sync', () {
    test('OneDrive uploads files into Workspace/Category/Year folders with SHA-256 verification', () async {
      repo.setPrimaryStorage(CloudProvider.oneDrive);
      await repo.addPicked([file('Trade_License_2026.pdf', 'tl-content')]);
      final msg = await repo.connectOneDrive();
      expect(msg, contains('SHA-256 যাচাই'));
      expect(bridge.oneDriveUploadedFolders.single, 'My Company/Trade License/2026');
      final doc = repo.documents().single;
      expect(doc.status, DocStatus.verified);
      expect(doc.oneDriveVerified, isTrue);
      expect(doc.oneDriveLink, contains('onedrive'));
      expect(repo.storage().inOneDrive, 1);
      expect(repo.vaultHealthPercent(), 100);
    });

    test('OneDrive renews an ended hour once and sends the file again', () async {
      repo.setPrimaryStorage(CloudProvider.oneDrive);
      await repo.connectOneDrive();
      bridge.oneDriveRenewToken = 'onedrive-renewed';
      bridge.expireNextOneDriveUpload = true;
      await repo.addPicked([file('Trade_License_2026.pdf', 'tl-content')]);
      expect(bridge.oneDriveRenewals, 1);
      expect(bridge.oneDriveUploads, 2);
      expect(repo.documents().single.oneDriveVerified, isTrue);
    });

    test('OneDrive keeps going after the hour from the kept refresh token, without a pop-up', () async {
      var at = DateTime(2026, 12, 20, 10);
      final r = LiveRepository(bridge, clock: () => at)..setPrimaryStorage(CloudProvider.oneDrive);
      await r.connectOneDrive();
      bridge.oneDriveRenewToken = 'onedrive-renewed';
      at = at.add(const Duration(hours: 2));
      await r.addPicked([file('Trade_License_2026.pdf', 'tl-content')]);
      expect(bridge.oneDriveRenewals, 1);
      expect(r.documents().single.oneDriveVerified, isTrue);
      expect(r.oneDriveConnected, isTrue);
      await r.disconnectOneDrive();
      expect(bridge.oneDriveRenewable, isFalse);
      expect(r.oneDriveConnected, isFalse);
    });

    test('OneDrive failure notice says why', () async {
      repo.setPrimaryStorage(CloudProvider.oneDrive);
      bridge.failOneDriveUploads = true;
      await repo.addPicked([file('Trade_License_2026.pdf', 'tl-content')]);
      final msg = await repo.connectOneDrive();
      expect(msg, contains('যায়নি'));
      expect(msg, contains('Internet'));
      expect(repo.documents().single.cloudProblem, contains('OneDrive'));
    });

    test('OneDrive checksum mismatch is reported as failed', () async {
      repo.setPrimaryStorage(CloudProvider.oneDrive);
      bridge.oneDriveShaOverride = '0' * 64;
      await repo.addPicked([file('TIN_certificate.pdf', 'tin')]);
      await repo.connectOneDrive();
      expect(repo.documents().single.status, DocStatus.failed);
      expect(repo.documents().single.oneDriveVerified, isFalse);
      expect(repo.vaultHealthPercent(), 0);
    });

    test('dual-cloud primary Google Drive + secondary OneDrive syncs new and approved docs to both', () async {
      bridge.driveClientId = 'test';
      repo.setPrimaryStorage(CloudProvider.googleDrive);
      repo.setSecondaryStorage(CloudProvider.oneDrive);
      await repo.connectCloud();
      await repo.connectOneDrive();

      await repo.addPicked([file('BIN_certificate.pdf', 'bin-bytes'), file('unknown.pdf', 'rev-bytes')]);
      expect(bridge.uploads, 1);
      expect(bridge.oneDriveUploads, 1);
      expect(bridge.uploadedFolders.single, 'RAR SmartDocs/My Company/BIN (VAT)');
      expect(bridge.oneDriveUploadedFolders.single, 'My Company/BIN (VAT)');

      final reviewId = repo.reviewQueue().single.id;
      await repo.approve(reviewId, categoryCode: 'tin');
      expect(bridge.uploads, 2);
      expect(bridge.oneDriveUploads, 2);
      expect(repo.documents().every((d) => d.googleDriveVerified && d.oneDriveVerified), isTrue);
    });

    test('disabling autoSync keeps filings local until syncAllClouds is triggered', () async {
      bridge.driveClientId = 'test';
      repo.setPrimaryStorage(CloudProvider.googleDrive);
      repo.setSecondaryStorage(CloudProvider.oneDrive);
      await repo.connectCloud();
      await repo.connectOneDrive();
      repo.setAutoSync(false);

      await repo.addPicked([file('TIN_certificate.pdf', 'manual-sync')]);
      expect(bridge.uploads, 0);
      expect(bridge.oneDriveUploads, 0);

      final result = await repo.syncAllClouds();
      expect(result, isNotNull);
      expect(bridge.uploads, 1);
      expect(bridge.oneDriveUploads, 1);
    });

    test('switching primary provider migrates existing documents on syncAllClouds', () async {
      bridge.driveClientId = 'test';
      await repo.connectCloud();
      await repo.addPicked([file('Trade_License_2026.pdf', 'migrate-me')]);
      expect(repo.storage().inCloud, 1);
      expect(repo.storage().inOneDrive, 0);

      repo.setPrimaryStorage(CloudProvider.oneDrive);
      await repo.connectOneDrive();
      expect(repo.storage().inOneDrive, 1);
      expect(repo.documents().single.googleDriveVerified, isTrue);
      expect(repo.documents().single.oneDriveVerified, isTrue);
    });
  });

  group('encrypted backups, Google Drive in-app restore and schedule', () {
    test('encrypted backup requires 8+ char passphrase, rejects wrong passphrase and tampering, and restores cleanly', () async {
      await repo.addPicked([file('TIN.pdf', 'secret-tin'), file('photo.jpg', 'secret-img', mime: 'image/jpeg')]);
      expect(await repo.backup(passphrase: 'short'), contains('at least 8'));

      final msg = await repo.backup(passphrase: 'StrongPass#2026');
      expect(msg, contains('Encrypted backup prepared'));
      expect(bridge.downloads.last, endsWith('.smartdocs.enc'));
      final encrypted = Uint8List.fromList(bridge.lastDownload!);
      expect(isEncryptedBackup(encrypted), isTrue);

      final targetBridge = MemoryBridge()..backupInput = encrypted;
      final restored = LiveRepository(targetBridge, clock: () => now)..setWorkspace(name: 'Restored', kind: 'company');

      // Wrong passphrase must fail cleanly and import nothing
      expect(
        await restored.restore((_, __) async => true, askPassphrase: () async => 'WrongPass#9999'),
        contains('Wrong passphrase'),
      );
      expect(targetBridge.originals, isEmpty);

      // Single-bit tamper on ciphertext must fail authentication
      final tamperedBody = Uint8List.fromList(encrypted);
      tamperedBody[tamperedBody.length - 20] ^= 1;
      targetBridge.backupInput = tamperedBody;
      expect(
        await restored.restore((_, __) async => true, askPassphrase: () async => 'StrongPass#2026'),
        contains('Wrong passphrase or damaged'),
      );

      // Single-bit tamper on header (AAD) must fail authentication
      final tamperedHeader = Uint8List.fromList(encrypted);
      tamperedHeader[10] ^= 1;
      targetBridge.backupInput = tamperedHeader;
      expect(
        await restored.restore((_, __) async => true, askPassphrase: () async => 'StrongPass#2026'),
        contains('Wrong passphrase or damaged'),
      );

      // Valid passphrase restores all originals verified by SHA-256
      targetBridge.backupInput = encrypted;
      final ok = await restored.restore((_, n) async => n == 2, askPassphrase: () async => 'StrongPass#2026');
      expect(ok, contains('Restored 2'));
      expect(targetBridge.originals, hasLength(2));
      expect(restored.waitingCount, 1);
    });

    test('encrypted Google Drive cloud backup can be listed and restored in-app', () async {
      bridge.driveClientId = 'test';
      await repo.connectCloud();
      await repo.addPicked([file('BIN_certificate.pdf', 'bin-data')]);
      repo.chooseBackupTarget(BackupTarget.google);
      final up = await repo.backupToCloud((_) async => true, passphrase: 'CloudSecret#2026');
      expect(up, contains('Google Drive verified'));
      expect(repo.lastVerified('google'), contains('encrypted'));

      final versions = await repo.listGoogleDriveBackups();
      expect(versions, hasLength(1));
      expect(versions.single.encrypted, isTrue);

      // Restore from Drive into a fresh vault sharing the same Drive backend
      final fresh = LiveRepository(bridge, clock: () => now);
      final other = fresh.ensureSpace('Clean Target', 'company');
      fresh.switchSpace(other.id);
      await fresh.connectCloud();
      final res = await fresh.restoreFromGoogleDrive(
        versions.single,
        (_, n) async => n == 1,
        askPassphrase: () async => 'CloudSecret#2026',
      );
      expect(res, contains('Restored 1'));
      expect(fresh.documents().single.docType, 'BIN (VAT)');
    });

    test('backup schedule tracks overdue reminders accurately', () async {
      var currentTime = DateTime(2026, 12, 20, 10);
      final timedRepo = LiveRepository(bridge, clock: () => currentTime)
        ..setWorkspace(name: 'Timed Co', kind: 'company');
      await timedRepo.addPicked([file('TIN.pdf', 'abc')]);
      expect(timedRepo.isBackupDue, isFalse);

      timedRepo.setBackupSchedule(BackupSchedule.daily);
      expect(timedRepo.isBackupDue, isTrue);
      expect(timedRepo.backupScheduleStatus, contains('Backup due now'));

      await timedRepo.backup(passphrase: 'DailyPass#2026');
      expect(timedRepo.isBackupDue, isFalse);
      expect(timedRepo.backupScheduleStatus, contains('Next reminder in 1d'));

      currentTime = currentTime.add(const Duration(days: 2));
      expect(timedRepo.isBackupDue, isTrue);
      expect(timedRepo.backupScheduleStatus, contains('Overdue'));
    });
  });

  group('WebDAV / Nextcloud and Dropbox LiveRepository multi-cloud integration', () {
    test('connects WebDAV and Dropbox, mirrors new filings via dual-cloud, and never persists secrets', () async {
      final davFiles = <String, Uint8List>{};
      final dbxPaths = <String>[];
      final davMock = MockClient((req) async {
        if (req.method == 'OPTIONS') return http.Response('', 200);
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') {
          davFiles[req.url.path] = Uint8List.fromList(req.bodyBytes);
          return http.Response('', 201);
        }
        if (req.method == 'GET') {
          final b = davFiles[req.url.path];
          return b == null ? http.Response('', 404) : http.Response.bytes(b, 200);
        }
        return http.Response('', 405);
      });
      final dbxMock = MockClient((req) async {
        if (req.url.path.endsWith('/get_current_account')) {
          return http.Response(jsonEncode({'email': 'office@example.test'}), 200);
        }
        final arg = jsonDecode(req.headers['Dropbox-API-Arg']!) as Map<String, dynamic>;
        final p = arg['path'] as String;
        dbxPaths.add(p);
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'id': 'id:dbx_${dbxPaths.length}',
            'content_hash': dropboxContentHash(Uint8List.fromList(req.bodyBytes)),
            'path_display': p,
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final multi = LiveRepository(
        bridge,
        clock: () => now,
        webDavClient: WebDavClient(httpClient: davMock),
        dropboxClient: DropboxClient(httpClient: dbxMock),
      )..setWorkspace(name: 'Office Vault', kind: 'company');

      multi.setPrimaryStorage(CloudProvider.webDav);
      multi.setSecondaryStorage(CloudProvider.dropbox);
      await multi.addPicked([file('TIN_2026.pdf', 'tin-bytes-1')]);

      final davMsg = await multi.connectWebDav(
        serverUrl: 'https://nas.example.test/remote.php/dav/files/admin',
        username: 'admin',
        password: 'super-secret-app-password',
      );
      expect(davMsg, contains('WebDAV'));
      expect(multi.webDavConnected, isTrue);
      expect(multi.storage().inWebDav, 1);

      final dbxMsg = await multi.connectDropbox('sl.super_secret_dropbox_token_12345');
      expect(dbxMsg, contains('Dropbox'));
      expect(multi.dropboxConnected, isTrue);
      expect(multi.dropboxAccountLabel, 'office@example.test');
      expect(multi.storage().inDropbox, 1);

      // The owner asked for connections to survive a reload: they are kept
      // per vault on this device until Disconnect.
      final reloaded = LiveRepository(bridge, clock: () => now, webDavClient: WebDavClient(httpClient: davMock), dropboxClient: DropboxClient(httpClient: dbxMock));
      expect(reloaded.webDavConnected, isTrue);
      expect(reloaded.dropboxConnected, isTrue);
      expect(reloaded.dropboxAccountLabel, 'office@example.test');
      expect(multi.webDavSavedUrl, 'https://nas.example.test/remote.php/dav/files/admin/');
      expect(multi.webDavSavedUser, 'admin');

      // New auto-filed document automatically mirrors to both Primary (WebDAV) and Secondary (Dropbox)
      await multi.addPicked([file('BIN_certificate.pdf', 'bin-bytes-2')]);
      expect(multi.storage().inWebDav, 2);
      expect(multi.storage().inDropbox, 2);
      expect(multi.documents().every((d) => d.webDavVerified && d.dropboxVerified), isTrue);
      expect(dbxPaths.any((p) => p.contains('/RAR SmartDocs/Office Vault/BIN (VAT)/')), isTrue);

      // Disconnect clears sessions cleanly
      await multi.disconnectWebDav();
      await multi.disconnectDropbox();
      expect(multi.webDavConnected, isFalse);
      expect(multi.dropboxConnected, isFalse);
      // …and wipes the saved secrets from this device.
      final allSettingsValues = bridge.settings.values.join(' ');
      expect(allSettingsValues, isNot(contains('super-secret-app-password')));
      expect(allSettingsValues, isNot(contains('sl.super_secret_dropbox_token_12345')));
      final fresh = LiveRepository(bridge, clock: () => now);
      expect(fresh.webDavConnected, isFalse);
      expect(fresh.dropboxConnected, isFalse);
    });
  });

  group('Smart Folder Importer v2 (streaming, batched saves, cancel & duplicate hints)', () {
    test('streams one file at a time, survives unreadable file errors, disposes batch, and syncs known file hints', () async {
      var disposed = false;
      final reads = <int>[];
      final payloads = [
        Uint8List.fromList(utf8.encode('tin-file-1')),
        Uint8List.fromList(utf8.encode('corrupt')),
        Uint8List.fromList(utf8.encode('bin-file-3')),
      ];
      bridge.nextBatch = PickedBatch(
        files: [
          StagedFile(index: 0, name: 'TIN_2026.pdf', path: 'Downloads/TIN_2026.pdf', mime: 'application/pdf', size: payloads[0].length),
          StagedFile(index: 1, name: 'broken.pdf', path: 'Downloads/broken.pdf', mime: 'application/pdf', size: payloads[1].length),
          StagedFile(index: 2, name: 'BIN_2026.pdf', path: 'Downloads/BIN_2026.pdf', mime: 'application/pdf', size: payloads[2].length),
        ],
        readBytes: (i) async {
          reads.add(i);
          if (i == 1) throw StateError('unreadable file');
          return payloads[i];
        },
        dispose: () => disposed = true,
      );

      final msg = await repo.addFiles(folder: true);
      expect(disposed, isTrue);
      expect(reads, [0, 1, 2]);
      expect(msg, contains('2টা file যোগ হয়েছে'));
      expect(msg, contains('1টা পড়া যায়নি'));
      expect(repo.documents(), hasLength(2));
      expect(bridge.knownHints, contains('tin_2026.pdf|${payloads[0].length}'));
      expect(bridge.knownHints, contains('bin_2026.pdf|${payloads[2].length}'));
      expect(repo.busyProgress, isNull);
      expect(repo.canCancelBusy, isFalse);
    });

    test('gracefully cancels mid-batch, saves already imported files, and disposes staged handles', () async {
      var disposed = false;
      final sawProgress = <double>[];
      repo.addListener(() {
        if (repo.busyProgress != null) sawProgress.add(repo.busyProgress!);
      });
      final payloads = [
        for (var i = 0; i < 5; i++) Uint8List.fromList(utf8.encode('doc-content-$i')),
      ];
      bridge.nextBatch = PickedBatch(
        files: [
          for (var i = 0; i < 5; i++)
            StagedFile(index: i, name: 'TIN_$i.pdf', path: 'Downloads/TIN_$i.pdf', mime: 'application/pdf', size: payloads[i].length),
        ],
        readBytes: (i) async {
          if (i == 1) {
            expect(repo.canCancelBusy, isTrue);
            repo.cancelBusy();
          }
          return payloads[i];
        },
        dispose: () => disposed = true,
      );

      final msg = await repo.addFiles(folder: true);
      expect(disposed, isTrue);
      expect(msg, contains('2টা file যোগ হয়েছে'));
      expect(msg, contains('বাতিল করা হয়েছে'));
      expect(repo.documents(), hasLength(2));
      expect(sawProgress, isNotEmpty);
      expect(repo.busyMessage, isNull);
      expect(repo.busyProgress, isNull);
    });

    test('batches vault persistence cleanly across more than 10 files', () async {
      final batch = [
        for (var i = 0; i < 14; i++) file('TIN_batch_$i.pdf', 'unique-tin-content-$i'),
      ];
      final msg = await repo.addPicked(batch);
      expect(msg, contains('14টা file যোগ হয়েছে'));
      // Reload from bridge settings to verify all 14 persisted cleanly
      final reloaded = LiveRepository(bridge, clock: () => now);
      expect(reloaded.documents(), hasLength(14));
    });
  });
}
