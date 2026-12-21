import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/scan_pdf.dart';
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

  @override
  Future<String> installApp() async => 'Use browser install';

  void drop(List<PickedFile> files) => _drops.add(files);

  @override
  Future<List<PickedFile>> pickFiles({bool folder = false}) async {
    final out = nextPick;
    nextPick = const [];
    return out;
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
  final uploadedFolders = <String>[];

  // ---- OneDrive test double -----------------------------------------------
  @override
  bool oneDriveConfigured = true;
  int oneDriveUploads = 0;
  bool failOneDriveUploads = false;
  String? oneDriveShaOverride;
  final oneDriveUploadedFolders = <String>[];
  final oneDriveUploadedNames = <String>[];

  @override
  Future<String> oneDriveSignIn() async => 'onedrive-test-token';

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

  // ---- SDEC v1 test cipher (real PBKDF2-HMAC-SHA256 + SHA-256 CTR + HMAC-SHA256) ----
  static const _magic = [0x53, 0x44, 0x45, 0x43];
  static const _headerLen = 37;
  final _rng = Random.secure();

  Uint8List _deriveKey(String passphrase, Uint8List salt, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(passphrase));
    final block = Uint8List(salt.length + 4)..setAll(0, salt);
    block[salt.length + 3] = 1;
    var u = Uint8List.fromList(hmac.convert(block).bytes);
    final out = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  Uint8List _xorStream(Uint8List key, Uint8List iv, Uint8List input) {
    final out = Uint8List(input.length);
    var offset = 0;
    var counter = 0;
    while (offset < input.length) {
      final ctr = ByteData(4)..setUint32(0, counter++, Endian.big);
      final block = Hmac(sha256, key).convert([...iv, ...ctr.buffer.asUint8List()]).bytes;
      for (var i = 0; i < block.length && offset < input.length; i++, offset++) {
        out[offset] = input[offset] ^ block[i];
      }
    }
    return out;
  }

  Uint8List _tag(Uint8List key, Uint8List header, Uint8List cipher) {
    final macKey = Hmac(sha256, key).convert(utf8.encode('mac')).bytes;
    final full = Hmac(sha256, macKey).convert([...header, ...cipher]).bytes;
    return Uint8List.fromList(full.sublist(0, 16));
  }

  @override
  Future<Uint8List> encryptBackup(Uint8List plaintext, String passphrase) async {
    if (passphrase.length < 8) throw ArgumentError('Passphrase too short');
    const iters = 1000;
    final salt = Uint8List.fromList([for (var i = 0; i < 16; i++) _rng.nextInt(256)]);
    final iv = Uint8List.fromList([for (var i = 0; i < 12; i++) _rng.nextInt(256)]);
    final header = Uint8List(_headerLen)
      ..setAll(0, _magic)
      ..[4] = 1;
    ByteData.sublistView(header).setUint32(5, iters, Endian.big);
    header.setAll(9, salt);
    header.setAll(25, iv);
    final key = _deriveKey(passphrase, salt, iters);
    final cipher = _xorStream(key, iv, plaintext);
    final mac = _tag(key, header, cipher);
    return Uint8List(_headerLen + cipher.length + 16)
      ..setAll(0, header)
      ..setAll(_headerLen, cipher)
      ..setAll(_headerLen + cipher.length, mac);
  }

  @override
  Future<Uint8List> decryptBackup(Uint8List envelope, String passphrase) async {
    if (envelope.length <= _headerLen + 16) throw const FormatException('Invalid encrypted backup');
    for (var i = 0; i < 4; i++) {
      if (envelope[i] != _magic[i]) throw const FormatException('Invalid magic');
    }
    if (envelope[4] != 1) throw const FormatException('Unsupported version');
    final header = Uint8List.sublistView(envelope, 0, _headerLen);
    final iters = ByteData.sublistView(header).getUint32(5, Endian.big);
    final salt = Uint8List.sublistView(header, 9, 25);
    final iv = Uint8List.sublistView(header, 25, 37);
    final cipher = Uint8List.sublistView(envelope, _headerLen, envelope.length - 16);
    final gotTag = Uint8List.sublistView(envelope, envelope.length - 16);
    final key = _deriveKey(passphrase, salt, iters);
    final expectedTag = _tag(key, header, cipher);
    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= gotTag[i] ^ expectedTag[i];
    }
    if (diff != 0) throw const FormatException('Wrong passphrase or damaged backup');
    return _xorStream(key, iv, cipher);
  }
}
