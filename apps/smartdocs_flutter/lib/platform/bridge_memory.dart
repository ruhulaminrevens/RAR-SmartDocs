import 'dart:async';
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
    return DriveUpload(fileId: 'f$uploads', md5: md5Override ?? md5.convert(bytes).toString(), link: 'https://drive.google.com/file/d/f$uploads/view');
  }

  /// When null, the real md5 of the bytes is returned, as Drive does.
  String? md5Override;
  bool failUploads = false;
  final uploadedFolders = <String>[];
}
