import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/scan_pdf.dart';
import '../domain/sdec_cipher.dart';
import 'bridge.dart';

PlatformBridge createPlatformBridge() => MemoryBridge();

/// In-memory bridge for tests and non-web builds. Tests queue files with
/// [nextPick] and can preset [texts] for extraction.
class MemoryBridge implements PlatformBridge {
  final settings = <String, String>{};
  final originals = <String, Uint8List>{};
  final texts = <String, String>{};
  final downloads = <String>[];
  Uint8List? lastDownload;
  final opened = <String>[];
  List<PickedFile> nextPick = const [];
  final sessionEvents = StreamController<void>.broadcast();
  @override
  Stream<void> get sessionChanges => sessionEvents.stream;
  final _drops = StreamController<List<PickedFile>>.broadcast();

  Uint8List? backupInput;
  List<ScanPage> nextScan = const [];

  @override
  Future<List<ScanPage>> scanPages() async {
    final out = nextScan;
    nextScan = const [];
    return out;
  }

  @override
  Future<Uint8List?> pickBackup() async => backupInput;

  Uint8List? nextPicture;

  @override
  Future<Uint8List?> pickPicture() async => nextPicture;

  @override
  Future<String> installApp() async => 'Use browser install';

  void drop(List<PickedFile> files) => _drops.add(files);

  List<String> knownHints = const [];

  @override
  void setKnownFileHints(List<String> keys) => knownHints = List.of(keys);

  @override
  Future<List<PickedFile>> pickFiles({bool folder = false}) async {
    final out = nextPick;
    nextPick = const [];
    return out;
  }

  PickedBatch? nextBatch;

  @override
  Future<PickedBatch?> pickBatch({bool folder = false}) async {
    if (nextBatch != null) {
      final b = nextBatch;
      nextBatch = null;
      return b;
    }
    final list = await pickFiles(folder: folder);
    return list.isEmpty ? null : PickedBatch.fromList(list);
  }

  @override
  Stream<List<PickedFile>> get drops => _drops.stream;

  @override
  Future<String> extractText(PickedFile file) async => texts[file.name] ?? '';

  @override
  String? readSetting(String key) => settings[key];

  @override
  void writeSetting(String key, String value) => settings[key] = value;

  @override
  Future<void> saveOriginal(String id, Uint8List bytes) async => originals[id] = bytes;

  @override
  Future<Uint8List?> loadOriginal(String id) async => originals[id];

  @override
  Future<void> deleteOriginal(String id) async => originals.remove(id);

  @override
  void download(String fileName, Uint8List bytes, String mime) {
    downloads.add(fileName);
    lastDownload = bytes;
  }

  @override
  void openLink(String url) => opened.add(url);

  @override
  String pageUrl = 'https://files.example.test/';

  @override
  void replacePageUrl(String url) => pageUrl = url;

  @override
  String driveClientId = '';

  int uploads = 0;

  /// Stored Google Drive files (for backup listing & in-app restore tests).
  final driveFiles = <String, ({List<String> folders, String name, Uint8List bytes, DateTime modifiedAt, String md5})>{};

  @override
  Future<String> driveSignIn() async => 'test-token';

  /// Set to make the Drive popup fail, as when the person closes it.
  bool failDriveCode = false;

  @override
  Future<String> driveCode() async {
    if (failDriveCode) throw StateError('popup closed');
    return 'test-code';
  }

  /// Pages returned for any PDF in tests.
  List<Uint8List> pdfPages = const [];

  @override
  Future<List<Uint8List>> renderPdfPages(Uint8List bytes, {int maxPages = 3, int width = 900}) async =>
      pdfPages.take(maxPages).toList();

  /// Drive moves made in tests: file id → (folders, name).
  final driveMoves = <String, ({List<String> folders, String name})>{};

  /// Files opened in the viewer, by name.
  final previews = <String>[];

  /// Drive files sent to Drive's trash, by id.
  final driveTrashed = <String>[];

  @override
  Future<void> driveTrash({required String token, required String fileId}) async {
    if (failUploads) throw StateError('offline');
    driveTrashed.add(fileId);
  }

  @override
  Future<void> driveMove({
    required String token,
    required String fileId,
    required List<String> folders,
    required String name,
  }) async {
    if (failUploads) throw StateError('offline');
    driveMoves[fileId] = (folders: List.of(folders), name: name);
  }

  @override
  Future<bool> showPreview({
    required String name,
    required String mime,
    required Uint8List bytes,
    String text = '',
    bool textMode = false,
  }) async {
    previews.add(textMode ? '$name [text]' : name);
    return true;
  }

  /// What the page fixer returns in tests (null = the person cancelled).
  FixedPage? nextFixedPage;
  final fixedPages = <String>[];

  @override
  Future<FixedPage?> fixPage({required String name, required String mime, required Uint8List bytes}) async {
    fixedPages.add(name);
    return nextFixedPage;
  }

  @override
  Future<DriveUpload> driveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    uploads++;
    uploadedFolders.add(folders.join('/'));
    if (failUploads) throw StateError('offline');
    if (expireNextUpload) {
      expireNextUpload = false;
      throw StateError('Drive 401: token expired');
    }
    final id = 'f$uploads';
    final digest = md5Override ?? md5.convert(bytes).toString();
    driveFiles[id] = (
      folders: List.of(folders),
      name: name,
      bytes: Uint8List.fromList(bytes),
      modifiedAt: DateTime.utc(2026, 12, 21, 10, uploads),
      md5: digest,
    );
    return DriveUpload(fileId: id, md5: digest, link: 'https://drive.google.com/file/d/$id/view');
  }

  @override
  Future<List<CloudBackupEntry>> driveListBackups({
    required String token,
    required List<String> folders,
  }) async {
    final target = folders.join('/');
    final out = <CloudBackupEntry>[];
    for (final e in driveFiles.entries) {
      if (e.value.folders.join('/') == target &&
          (e.value.name.endsWith('.smartdocs') || e.value.name.endsWith('.smartdocs.enc'))) {
        out.add(CloudBackupEntry(
          id: e.key,
          name: e.value.name,
          size: e.value.bytes.length,
          modifiedAt: e.value.modifiedAt,
          encrypted: e.value.name.endsWith('.smartdocs.enc'),
          md5: e.value.md5,
        ));
      }
    }
    out.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return out;
  }

  @override
  Future<Uint8List> driveDownloadFile({
    required String token,
    required String fileId,
    required int maxBytes,
  }) async {
    final entry = driveFiles[fileId];
    if (entry == null) throw StateError('not found');
    if (entry.bytes.length > maxBytes) throw StateError('too large');
    return Uint8List.fromList(entry.bytes);
  }

  /// When null, the real md5 of the bytes is returned, as Drive does.
  String? md5Override;
  bool failUploads = false;

  /// The next upload answers 401, as when an access token ran out mid-way.
  bool expireNextUpload = false;
  final uploadedFolders = <String>[];

  // ---- OneDrive test double -----------------------------------------------
  @override
  bool oneDriveConfigured = true;
  int oneDriveUploads = 0;
  bool failOneDriveUploads = false;
  String? oneDriveShaOverride;
  final oneDriveUploadedFolders = <String>[];
  final oneDriveUploadedNames = <String>[];

  /// Token a renewal hands out; null means no refresh token is kept.
  String? oneDriveRenewToken;
  int oneDriveRenewals = 0;

  /// The next OneDrive upload answers 401, as when the hour ran out.
  bool expireNextOneDriveUpload = false;

  @override
  Future<String> oneDriveSignIn() async => 'onedrive-test-token';

  @override
  Future<String?> oneDriveRenew() async {
    if (oneDriveRenewToken == null) return null;
    oneDriveRenewals++;
    return oneDriveRenewToken;
  }

  @override
  bool get oneDriveRenewable => oneDriveRenewToken != null;

  @override
  void oneDriveForget() => oneDriveRenewToken = null;

  @override
  Future<CloudUpload> oneDriveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    oneDriveUploads++;
    oneDriveUploadedFolders.add(folders.join('/'));
    oneDriveUploadedNames.add(name);
    if (expireNextOneDriveUpload) {
      expireNextOneDriveUpload = false;
      throw StateError('OneDrive 401 InvalidAuthenticationToken');
    }
    if (failOneDriveUploads) throw StateError('onedrive offline');
    return CloudUpload(
      fileId: 'od$oneDriveUploads',
      sha256: oneDriveShaOverride ?? sha256.convert(bytes).toString(),
      link: 'https://onedrive.live.com/view.aspx?resid=od$oneDriveUploads',
    );
  }

  StorageQuota? quotaOverride = const StorageQuota(usedBytes: 12 * 1024 * 1024, quotaBytes: 512 * 1024 * 1024);

  @override
  Future<StorageQuota?> storageQuota() async => quotaOverride;

  @override
  Future<Uint8List> encryptBackup(Uint8List plaintext, String passphrase) async =>
      sdecEncrypt(plaintext, passphrase, iterations: 10000);

  @override
  Future<Uint8List> decryptBackup(Uint8List envelope, String passphrase) async =>
      sdecDecrypt(envelope, passphrase);

  final _updates = StreamController<String>.broadcast();
  String? nextUpdateVersion;
  bool cacheClearedAndReloaded = false;

  void emitUpdate(String version) => _updates.add(version);

  @override
  Stream<String> get updates => _updates.stream;

  @override
  Future<String?> checkForUpdate() async {
    final v = nextUpdateVersion;
    if (v != null && v.isNotEmpty) _updates.add(v);
    return v;
  }

  @override
  Future<void> clearCacheAndReload() async {
    cacheClearedAndReloaded = true;
    writeSetting('whats_new.pending', '1');
  }

  /// Every keepWorking call, in order (tests read it).
  final keepWorkingCalls = <bool>[];
  int yields = 0;
  bool hidden = false;
  final _shown = StreamController<void>.broadcast();

  /// Pretends the app came back on screen.
  void showPage() {
    hidden = false;
    _shown.add(null);
  }

  @override
  Future<void> yieldTask() {
    yields++;
    return Future<void>.delayed(Duration.zero);
  }

  @override
  void keepWorking(bool on) => keepWorkingCalls.add(on);

  @override
  bool get pageHidden => hidden;

  @override
  Stream<void> get pageShown => _shown.stream;
}
