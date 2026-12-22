import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'domain/scan_pdf.dart';
import 'domain/sdec_cipher.dart';
import 'platform/bridge.dart';

const MethodChannel defaultAndroidSafChannel = MethodChannel('com.freebangla.smartdocs/saf');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SmartDocsApp(bridge: NativeVault(await getApplicationSupportDirectory())));
}

const types = {
  'pdf': 'application/pdf',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
  'vcf': 'text/vcard',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
};

const _blockedSegments = {
  'windows',
  'program files',
  'program files (x86)',
  'programdata',
  'system volume information',
  'appdata',
  'android',
  'recovery',
  'perflogs',
};

bool _isBlockedSegment(String segment) =>
    segment.startsWith('.') || segment.startsWith(r'$') || _blockedSegments.contains(segment.toLowerCase());

bool _isUnderSystemTemp(FileSystemEntity entity) {
  final tempPath = Directory.systemTemp.path.replaceAll('\\', '/').toLowerCase();
  final target = entity.path.replaceAll('\\', '/').toLowerCase();
  return target == tempPath || target.startsWith('$tempPath/');
}

/// Read-only batch discovery over user-selected roots (Windows folders or
/// mobile multi-select). Blocks system/hidden directories, never follows
/// symlinks, preserves relative subfolder paths (never absolute disk paths),
/// and enforces 50 MiB per-file and 90 MiB / 500-file batch caps.
Future<List<PickedFile>> readBatch(List<FileSystemEntity> roots) async {
  final out = <PickedFile>[];
  var size = 0;

  Future<void> visit(FileSystemEntity item, int depth, List<String> relParts, {required bool rootInTemp}) async {
    final parts = item.uri.pathSegments.where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty || depth > 32) return;
    if (depth == 0) {
      if (!rootInTemp && parts.any(_isBlockedSegment)) return;
      if (rootInTemp && _isBlockedSegment(parts.last)) return;
    } else if (_isBlockedSegment(parts.last)) {
      return;
    }
    final kind = await FileSystemEntity.type(item.path, followLinks: false);
    if (kind == FileSystemEntityType.directory && item is Directory) {
      if (parts.last.toLowerCase() == 'users' || item.parent.path == item.path) return;
      await for (final child in item.list(followLinks: false)) {
        final childParts = child.uri.pathSegments.where((e) => e.isNotEmpty).toList();
        if (childParts.isEmpty) continue;
        final nextRel = depth == 0 ? <String>[childParts.last] : <String>[...relParts, childParts.last];
        await visit(child, depth + 1, nextRel, rootInTemp: rootInTemp);
      }
    } else if (kind == FileSystemEntityType.file && item is File) {
      final name = parts.last;
      final mime = types[name.split('.').last.toLowerCase()];
      if (mime == null || !name.contains('.')) return;
      final length = await item.length();
      if (length < 1 || length > 50 * 1024 * 1024) return;
      size += length;
      if (size > 90 * 1024 * 1024 || out.length >= 500) {
        throw StateError('Select a smaller batch (90 MiB, 500 files).');
      }
      final bytes = await item.readAsBytes();
      if (bytes.length != length) throw StateError('File changed during import.');
      final relPath = relParts.isEmpty ? name : relParts.join('/');
      out.add(PickedFile(name: name, path: relPath, mime: mime, bytes: bytes));
    }
  }

  for (final root in roots) {
    await visit(root, 0, const [], rootInTemp: _isUnderSystemTemp(root));
  }
  return out;
}

class NativeVault implements PlatformBridge {
  NativeVault(
    this.root, {
    MethodChannel? safChannel,
    bool? isAndroidOverride,
  })  : _safChannel = safChannel ?? defaultAndroidSafChannel,
        _isAndroidOverride = isAndroidOverride;

  final Directory root;
  final MethodChannel _safChannel;
  final bool? _isAndroidOverride;
  int _tmpCounter = 0;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  File _file(String key) => File.fromUri(root.uri.resolve(sha256.convert(utf8.encode(key)).toString()));

  File _tempFor(File target) => File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpCounter++}.tmp');

  @override
  String? readSetting(String key) {
    final f = _file('setting:$key');
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  @override
  void writeSetting(String key, String value) {
    final f = _file('setting:$key');
    final tmp = _tempFor(f);
    tmp.writeAsStringSync(value, flush: true);
    tmp.renameSync(f.path);
  }

  @override
  Future<void> saveOriginal(String id, Uint8List bytes) async {
    final f = _file('file:$id');
    if (await f.exists()) {
      if (sha256.convert(await f.readAsBytes()).toString() != sha256.convert(bytes).toString()) {
        throw StateError('Original conflict');
      }
      return;
    }
    final tmp = await _tempFor(f).writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<Uint8List?> loadOriginal(String id) async {
    final f = _file('file:$id');
    if (!await f.exists()) return null;
    return f.readAsBytes();
  }

  @override
  Future<void> deleteOriginal(String id) async {
    final f = _file('file:$id');
    if (await f.exists()) await f.delete();
  }

  Future<PickedBatch?> _pickAndroidSafTree() async {
    final payload = await _safChannel.invokeMapMethod<String, dynamic>('pickTree');
    if (payload == null) return null;
    final token = (payload['token'] as String?) ?? '';
    final rawFiles = (payload['files'] as List?) ?? const [];
    final staged = <StagedFile>[
      for (final item in rawFiles)
        if (item is Map)
          StagedFile(
            index: (item['index'] as num).toInt(),
            name: (item['name'] as String?) ?? 'file',
            path: (item['path'] as String?) ?? 'file',
            mime: (item['mime'] as String?) ?? 'application/octet-stream',
            size: (item['size'] as num?)?.toInt() ?? 0,
          ),
    ];
    if (token.isEmpty || staged.isEmpty) {
      if (token.isNotEmpty) {
        unawaited(_safChannel.invokeMethod<void>('clearTree', {'token': token}).catchError((_) {}));
      }
      return null;
    }
    return PickedBatch(
      files: staged,
      readBytes: (index) => _safChannel.invokeMethod<Uint8List>('readTreeFile', {'token': token, 'index': index}),
      dispose: () => unawaited(_safChannel.invokeMethod<void>('clearTree', {'token': token}).catchError((_) {})),
    );
  }

  Future<List<PickedFile>> _pickMultiFiles() async {
    final batch = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: types.keys.toList(),
    );
    return readBatch([
      for (final f in batch?.files ?? <PlatformFile>[])
        if (f.path != null) File(f.path!),
    ]);
  }

  @override
  Future<List<PickedFile>> pickFiles({bool folder = false}) async {
    if (folder && _isAndroid) {
      try {
        final batch = await _pickAndroidSafTree();
        if (batch == null) return [];
        final out = <PickedFile>[];
        try {
          for (final h in batch.files) {
            final bytes = await batch.readBytes(h.index);
            if (bytes != null && bytes.isNotEmpty) {
              out.add(PickedFile(name: h.name, path: h.path, mime: h.mime, bytes: bytes));
            }
          }
        } finally {
          batch.dispose();
        }
        return out;
      } on MissingPluginException {
        return _pickMultiFiles();
      }
    }
    if (folder && Platform.isWindows) {
      final path = await FilePicker.platform.getDirectoryPath();
      if (path == null) return [];
      return readBatch([Directory(path)]);
    }
    return _pickMultiFiles();
  }

  @override
  Future<PickedBatch?> pickBatch({bool folder = false}) async {
    if (folder && _isAndroid) {
      try {
        return await _pickAndroidSafTree();
      } on MissingPluginException {
        final fallback = await _pickMultiFiles();
        return fallback.isEmpty ? null : PickedBatch.fromList(fallback);
      }
    }
    final list = await pickFiles(folder: folder);
    return list.isEmpty ? null : PickedBatch.fromList(list);
  }

  @override
  void setKnownFileHints(List<String> keys) {}

  @override
  Future<Uint8List?> pickBackup() async {
    final file = (await FilePicker.platform.pickFiles())?.files.firstOrNull;
    if (file == null || file.path == null || file.size > 128 * 1024 * 1024) return null;
    return File(file.path!).readAsBytes();
  }

  @override
  Future<Uint8List?> pickPicture() async {
    final file = (await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    ))?.files.firstOrNull;
    if (file == null || file.path == null) return null;
    if (file.size > 15 * 1024 * 1024) throw StateError('Picture too large');
    return File(file.path!).readAsBytes();
  }

  @override
  void download(String fileName, Uint8List bytes, String mime) {
    unawaited(_saveDownload(fileName, bytes));
  }

  Future<void> _saveDownload(String fileName, Uint8List bytes) async {
    try {
      final path = await FilePicker.platform.saveFile(fileName: fileName, bytes: bytes);
      if (path != null && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
        await File(path).writeAsBytes(bytes, flush: true);
      }
    } catch (_) {
      // User cancelled or OS save dialog unavailable.
    }
  }

  @override
  String get driveClientId => '';

  @override
  bool get oneDriveConfigured => false;

  @override
  String get pageUrl => 'https://files.freebangla.com/';

  @override
  void replacePageUrl(String url) {}

  @override
  Stream<void> get sessionChanges => const Stream.empty();

  @override
  Stream<List<PickedFile>> get drops => const Stream.empty();

  @override
  Future<String> extractText(PickedFile file) async => '';

  @override
  Future<List<ScanPage>> scanPages() async => [];

  @override
  Future<String> installApp() async => 'Installed locally';

  @override
  Future<StorageQuota?> storageQuota() async => null;

  @override
  void openLink(String url) => throw UnsupportedError('Offline preview');

  @override
  Future<String> driveSignIn() async => throw UnsupportedError('Offline preview');

  @override
  Future<DriveUpload> driveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<String> driveCode() async => throw UnsupportedError('Offline preview');

  @override
  Future<List<Uint8List>> renderPdfPages(Uint8List bytes, {int maxPages = 3, int width = 900}) async => const [];

  @override
  Future<void> driveTrash({required String token, required String fileId}) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<void> driveMove({
    required String token,
    required String fileId,
    required List<String> folders,
    required String name,
  }) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<bool> showPreview({
    required String name,
    required String mime,
    required Uint8List bytes,
    String text = '',
    bool textMode = false,
  }) async =>
      false;

  @override
  Future<FixedPage?> fixPage({required String name, required String mime, required Uint8List bytes}) async => null;

  @override
  Future<List<CloudBackupEntry>> driveListBackups({
    required String token,
    required List<String> folders,
  }) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<Uint8List> driveDownloadFile({
    required String token,
    required String fileId,
    required int maxBytes,
  }) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<String> oneDriveSignIn() async => throw UnsupportedError('Offline preview');

  @override
  Future<String?> oneDriveRenew() async => null;

  @override
  bool get oneDriveRenewable => false;

  @override
  void oneDriveForget() {}

  @override
  Future<CloudUpload> oneDriveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async =>
      throw UnsupportedError('Offline preview');

  @override
  Future<Uint8List> encryptBackup(Uint8List plaintext, String passphrase) =>
      Isolate.run(() => sdecEncrypt(plaintext, passphrase));

  @override
  Future<Uint8List> decryptBackup(Uint8List ciphertext, String passphrase) =>
      Isolate.run(() => sdecDecrypt(ciphertext, passphrase));

  @override
  Stream<String> get updates => const Stream.empty();

  @override
  Future<String?> checkForUpdate() async => null;

  @override
  Future<void> clearCacheAndReload() async {}

  @override
  Future<void> yieldTask() => Future<void>.delayed(Duration.zero);

  @override
  void keepWorking(bool on) {}

  @override
  bool get pageHidden => false;

  @override
  Stream<void> get pageShown => const Stream.empty();
}
