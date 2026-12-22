import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../domain/scan_pdf.dart';
import 'bridge.dart';

PlatformBridge createPlatformBridge() => WebBridge();

@JS('smartdocsBackup')
external JSPromise<JSUint8Array?> _backup();

@JS('smartdocsPickPicture')
external JSPromise<JSUint8Array?> _pickPicture();

@JS('smartdocsInstall')
external JSPromise<JSString> _install();

@JS('smartdocsPick')
external JSPromise<JSArray<_Record>> _pick(JSBoolean folder);

@JS('smartdocsPickStream')
external JSPromise<JSString> _pickStream(JSBoolean folder);

@JS('smartdocsReadStaged')
external JSPromise<JSUint8Array?> _readStaged(JSString token, JSNumber index);

@JS('smartdocsClearStaged')
external void _clearStaged(JSString token);

@JS('smartdocsSetKnownFiles')
external void _setKnownFiles(JSArray<JSString> keys);

@JS('smartdocsScan')
external JSPromise<JSArray<_ScanRecord>> _scan();

extension type _ScanRecord(JSObject _) implements JSObject {
  external JSUint8Array get bytes;
  external JSNumber get width;
  external JSNumber get height;
}

@JS('smartdocsOnDrop')
external void _onDrop(JSFunction callback);

@JS('smartdocsPdfText')
external JSPromise<JSString> _pdfText(JSUint8Array bytes);

@JS('smartdocsOcr')
external JSPromise<JSString> _ocr(JSUint8Array bytes, JSString type);

@JS('smartdocsLandingUrl')
external JSString? get _landingUrl;

@JS('smartdocsLastTextError')
external JSString? get _lastTextError;

@JS('smartdocsIdbPut')
external JSPromise<JSAny?> _idbPut(JSString id, JSUint8Array bytes);

@JS('smartdocsIdbGet')
external JSPromise<JSUint8Array?> _idbGet(JSString id);

@JS('smartdocsIdbDelete')
external JSPromise<JSAny?> _idbDelete(JSString id);

@JS('smartdocsDownload')
external void _download(JSString name, JSUint8Array bytes, JSString type);

@JS('smartdocsDriveToken')
external JSPromise<JSString> _driveToken(JSString clientId);

@JS('smartdocsDriveUpload')
external JSPromise<JSString> _driveUpload(JSString token, JSString folders, JSString name, JSString type, JSUint8Array bytes);

@JS('smartdocsDriveCode')
external JSPromise<JSString> _driveCode(JSString clientId);

@JS('smartdocsPdfPages')
external JSPromise<JSArray<JSUint8Array>> _pdfPages(JSUint8Array bytes, JSNumber maxPages, JSNumber width);

@JS('smartdocsDriveTrash')
external JSPromise<JSAny?> _driveTrash(JSString token, JSString fileId);

@JS('smartdocsDriveMove')
external JSPromise<JSAny?> _driveMove(JSString token, JSString fileId, JSString folders, JSString name);

@JS('smartdocsPreview')
external JSPromise<JSAny?> _preview(JSString name, JSString type, JSUint8Array bytes, JSString text, JSBoolean textMode);

@JS('smartdocsFixPage')
external JSPromise<_FixRecord?> _fixPage(JSString name, JSString type, JSUint8Array bytes);

extension type _FixRecord(JSObject _) implements JSObject {
  external JSUint8Array get bytes;
  external JSNumber get width;
  external JSNumber get height;
  external JSString get format;
}

@JS('smartdocsDriveListBackups')
external JSPromise<JSString> _driveListBackups(JSString token, JSString folders);

@JS('smartdocsDriveDownload')
external JSPromise<JSUint8Array> _driveDownload(JSString token, JSString fileId, JSNumber maxBytes);

@JS('smartdocsOneDriveToken')
external JSPromise<JSString> _oneDriveToken();

@JS('smartdocsOneDriveRenew')
external JSPromise<JSString> _oneDriveRenew();

@JS('smartdocsOneDriveRenewable')
external JSBoolean _oneDriveRenewable();

@JS('smartdocsOneDriveForget')
external void _oneDriveForget();

@JS('smartdocsOneDriveUpload')
external JSPromise<JSString> _oneDriveUpload(JSString token, JSString folders, JSString name, JSString type, JSUint8Array bytes);

@JS('smartdocsStorageQuota')
external JSPromise<JSString> _storageQuota();

@JS('smartdocsEncrypt')
external JSPromise<JSUint8Array> _encrypt(JSUint8Array bytes, JSString passphrase);

@JS('smartdocsDecrypt')
external JSPromise<JSUint8Array> _decrypt(JSUint8Array bytes, JSString passphrase);

@JS('smartdocsOnUpdate')
external void _onUpdate(JSFunction callback);

@JS('smartdocsCheckUpdate')
external JSPromise<JSString> _checkUpdate();

@JS('smartdocsClearCacheAndReload')
external JSPromise<JSAny?> _clearCacheAndReload();

@JS('smartdocsYield')
external JSPromise<JSAny?> _yield();

@JS('smartdocsKeepWorking')
external void _keepWorking(JSBoolean on);

@JS('smartdocsPageHidden')
external JSBoolean _pageHidden();

@JS('smartdocsOnPageShown')
external void _onPageShown(JSFunction callback);

extension type _Record(JSObject _) implements JSObject {
  external JSString get name;
  external JSString get path;
  external JSString get type;
  external JSUint8Array get bytes;
}

PickedFile _toPicked(_Record r) =>
    PickedFile(name: r.name.toDart, path: r.path.toDart, mime: r.type.toDart, bytes: r.bytes.toDart);

class WebBridge implements PlatformBridge {
  @override
  Future<Uint8List?> pickBackup() async => (await _backup().toDart)?.toDart;

  @override
  Future<Uint8List?> pickPicture() async => (await _pickPicture().toDart)?.toDart;

  @override
  Future<String> installApp() async => (await _install().toDart).toDart;

  @override
  Future<List<ScanPage>> scanPages() async => [
        for (final r in (await _scan().toDart).toDart)
          ScanPage(jpeg: r.bytes.toDart, width: r.width.toDartInt, height: r.height.toDartInt),
      ];

  WebBridge() {
    web.window.addEventListener('storage', ((web.StorageEvent event) {
      if (event.key == 'smartdocs.cloud.session.v1' || event.key == null) {
        _sessionChanges.add(null);
      }
    }).toJS);
    _onDrop(((JSArray<_Record> records) {
      _drops.add(records.toDart.map(_toPicked).toList());
    }).toJS);
    _onUpdate(((JSString version) {
      _updates.add(version.toDart);
    }).toJS);
  }

  final _updates = StreamController<String>.broadcast();

  final _sessionChanges = StreamController<void>.broadcast();
  @override
  Stream<void> get sessionChanges => _sessionChanges.stream;

  final _drops = StreamController<List<PickedFile>>.broadcast();

  static const _clientId = String.fromEnvironment('DRIVE_CLIENT_ID');

  @override
  Future<List<PickedFile>> pickFiles({bool folder = false}) async {
    final records = await _pick(folder.toJS).toDart;
    return records.toDart.map(_toPicked).toList();
  }

  @override
  Future<PickedBatch?> pickBatch({bool folder = false}) async {
    final raw = (await _pickStream(folder.toJS).toDart).toDart;
    final parsed = jsonDecode(raw) as Map<String, dynamic>;
    final token = (parsed['token'] as String?) ?? '';
    final list = (parsed['files'] as List?) ?? const [];
    if (token.isEmpty || list.isEmpty) return null;
    final files = [
      for (final item in list)
        if (item is Map<String, dynamic>)
          StagedFile(
            index: (item['index'] as num).toInt(),
            name: (item['name'] as String?) ?? 'file',
            path: (item['path'] as String?) ?? 'file',
            mime: (item['type'] as String?) ?? 'application/octet-stream',
            size: (item['size'] as num?)?.toInt() ?? 0,
          ),
    ];
    if (files.isEmpty) {
      _clearStaged(token.toJS);
      return null;
    }
    return PickedBatch(
      files: files,
      readBytes: (index) async => (await _readStaged(token.toJS, index.toJS).toDart)?.toDart,
      dispose: () => _clearStaged(token.toJS),
    );
  }

  @override
  void setKnownFileHints(List<String> keys) {
    _setKnownFiles([for (final k in keys) k.toJS].toJS);
  }

  @override
  Stream<List<PickedFile>> get drops => _drops.stream;

  @override
  Future<String> extractText(PickedFile file) async {
    var text = '';
    if (file.mime == 'application/pdf') {
      text = (await _pdfText(file.bytes.toJS).toDart).toDart;
    } else if (file.mime.startsWith('image/') && !file.mime.contains('hei')) {
      text = (await _ocr(file.bytes.toJS, file.mime.toJS).toDart).toDart;
    } else {
      return '';
    }
    final error = _lastTextError?.toDart ?? '';
    if (text.trim().isEmpty && error.isNotEmpty) throw StateError(error);
    return text;
  }

  @override
  String? readSetting(String key) => web.window.localStorage.getItem('smartdocs.$key');

  @override
  void writeSetting(String key, String value) => web.window.localStorage.setItem('smartdocs.$key', value);

  @override
  Future<void> saveOriginal(String id, Uint8List bytes) async => _idbPut(id.toJS, bytes.toJS).toDart;

  @override
  Future<Uint8List?> loadOriginal(String id) async => (await _idbGet(id.toJS).toDart)?.toDart;

  @override
  Future<void> deleteOriginal(String id) async => _idbDelete(id.toJS).toDart;

  @override
  void download(String fileName, Uint8List bytes, String mime) => _download(fileName.toJS, bytes.toJS, mime.toJS);

  @override
  void openLink(String url) => web.window.open(url, '_blank', 'noopener');

  bool _landingRead = false;

  /// The address the page was opened with (saved before Flutter started,
  /// since its router rewrites the part after "#"), until the app tidies it.
  @override
  String get pageUrl => (!_landingRead ? _landingUrl?.toDart : null) ?? web.window.location.href;

  @override
  void replacePageUrl(String url) {
    _landingRead = true;
    web.window.history.replaceState(null, '', url);
  }

  @override
  String get driveClientId => _clientId;

  @override
  Future<String> driveSignIn() async => (await _driveToken(_clientId.toJS).toDart).toDart;

  @override
  Future<DriveUpload> driveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    final raw = (await _driveUpload(token.toJS, jsonEncode(folders).toJS, name.toJS, mime.toJS, bytes.toJS).toDart).toDart;
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return DriveUpload(fileId: m['id'] as String, md5: (m['md5'] as String?) ?? '', link: (m['link'] as String?) ?? '');
  }

  @override
  Future<String> driveCode() async => (await _driveCode(_clientId.toJS).toDart).toDart;

  @override
  Future<List<Uint8List>> renderPdfPages(Uint8List bytes, {int maxPages = 3, int width = 900}) async {
    final pages = await _pdfPages(bytes.toJS, maxPages.toJS, width.toJS).toDart;
    return [for (final p in pages.toDart) p.toDart];
  }

  @override
  Future<void> driveTrash({required String token, required String fileId}) async {
    await _driveTrash(token.toJS, fileId.toJS).toDart;
  }

  @override
  Future<void> driveMove({
    required String token,
    required String fileId,
    required List<String> folders,
    required String name,
  }) async {
    await _driveMove(token.toJS, fileId.toJS, jsonEncode(folders).toJS, name.toJS).toDart;
  }

  @override
  Future<bool> showPreview({
    required String name,
    required String mime,
    required Uint8List bytes,
    String text = '',
    bool textMode = false,
  }) async {
    unawaited(_preview(name.toJS, mime.toJS, bytes.toJS, text.toJS, textMode.toJS).toDart);
    return true;
  }

  @override
  Future<FixedPage?> fixPage({required String name, required String mime, required Uint8List bytes}) async {
    final r = await _fixPage(name.toJS, mime.toJS, bytes.toJS).toDart;
    if (r == null) return null;
    return FixedPage(
      jpeg: r.bytes.toDart,
      width: r.width.toDartInt,
      height: r.height.toDartInt,
      asPdf: r.format.toDart != 'jpg',
    );
  }

  @override
  Future<List<CloudBackupEntry>> driveListBackups({
    required String token,
    required List<String> folders,
  }) async {
    final raw = (await _driveListBackups(token.toJS, jsonEncode(folders).toJS).toDart).toDart;
    final items = jsonDecode(raw) as List;
    return [
      for (final item in items)
        if (item is Map<String, dynamic>)
          CloudBackupEntry(
            id: item['id'] as String,
            name: (item['name'] as String?) ?? 'backup.smartdocs',
            size: (item['size'] as num?)?.toInt() ?? 0,
            modifiedAt: DateTime.tryParse((item['modifiedTime'] as String?) ?? '') ?? DateTime.now(),
            encrypted: (item['encrypted'] as bool?) ?? false,
            md5: (item['md5'] as String?) ?? '',
          ),
    ];
  }

  @override
  Future<Uint8List> driveDownloadFile({
    required String token,
    required String fileId,
    required int maxBytes,
  }) async =>
      (await _driveDownload(token.toJS, fileId.toJS, maxBytes.toJS).toDart).toDart;

  @override
  bool get oneDriveConfigured => true;

  @override
  Future<String> oneDriveSignIn() async => (await _oneDriveToken().toDart).toDart;

  @override
  Future<String?> oneDriveRenew() async {
    try {
      final t = (await _oneDriveRenew().toDart).toDart;
      return t.isEmpty ? null : t;
    } catch (_) {
      return null;
    }
  }

  @override
  bool get oneDriveRenewable {
    try {
      return _oneDriveRenewable().toDart;
    } catch (_) {
      return false;
    }
  }

  @override
  void oneDriveForget() {
    try {
      _oneDriveForget();
    } catch (_) {}
  }

  @override
  Future<CloudUpload> oneDriveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    final raw = (await _oneDriveUpload(token.toJS, jsonEncode(folders).toJS, name.toJS, mime.toJS, bytes.toJS).toDart).toDart;
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return CloudUpload(fileId: m['id'] as String, sha256: (m['sha256'] as String?) ?? '', link: (m['link'] as String?) ?? '');
  }

  @override
  Future<StorageQuota?> storageQuota() async {
    try {
      final raw = (await _storageQuota().toDart).toDart;
      if (raw.isEmpty) return null;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final used = (m['used'] as num?)?.toInt();
      final quota = (m['quota'] as num?)?.toInt();
      if (used == null || quota == null || quota <= 0) return null;
      return StorageQuota(usedBytes: used, quotaBytes: quota);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List> encryptBackup(Uint8List plaintext, String passphrase) async =>
      (await _encrypt(plaintext.toJS, passphrase.toJS).toDart).toDart;

  @override
  Future<Uint8List> decryptBackup(Uint8List ciphertext, String passphrase) async =>
      (await _decrypt(ciphertext.toJS, passphrase.toJS).toDart).toDart;

  @override
  Stream<String> get updates => _updates.stream;

  @override
  Future<String?> checkForUpdate() async {
    final v = (await _checkUpdate().toDart).toDart.trim();
    return v.isEmpty ? null : v;
  }

  @override
  Future<void> clearCacheAndReload() async {
    await _clearCacheAndReload().toDart;
  }

  @override
  Future<void> yieldTask() async {
    try {
      await _yield().toDart;
    } catch (_) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  void keepWorking(bool on) {
    try {
      _keepWorking(on.toJS);
    } catch (_) {
      // An older cached bridge script: nothing to keep awake.
    }
  }

  @override
  bool get pageHidden {
    try {
      return _pageHidden().toDart;
    } catch (_) {
      return false;
    }
  }

  StreamController<void>? _shown;

  @override
  Stream<void> get pageShown {
    var c = _shown;
    if (c == null) {
      c = _shown = StreamController<void>.broadcast();
      try {
        _onPageShown((() => c!.add(null)).toJS);
      } catch (_) {
        // An older cached bridge script.
      }
    }
    return c.stream;
  }
}
