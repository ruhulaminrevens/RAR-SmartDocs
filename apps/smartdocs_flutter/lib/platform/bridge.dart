/// Everything the app needs from the platform it runs on: picking files,
/// reading text out of them, keeping originals on the device, and Google
/// Drive. The web build talks to the browser (bridge_web.dart); tests and
/// other platforms use the in-memory version until native adapters exist.
library;

import 'dart:async';
import 'dart:typed_data';

import '../domain/scan_pdf.dart';
import 'bridge_memory.dart' if (dart.library.js_interop) 'bridge_web.dart' as impl;

class PickedFile {
  const PickedFile({required this.name, required this.path, required this.mime, required this.bytes});

  final String name;

  /// Path inside the folder the user picked ("Downloads/WhatsApp/x.jpg"),
  /// or just the name for single files. Never an absolute disk path.
  final String path;
  final String mime;
  final Uint8List bytes;
}

class DriveUpload {
  const DriveUpload({required this.fileId, required this.md5, required this.link});

  final String fileId;
  final String md5;
  final String link;
}

class CloudUpload {
  const CloudUpload({required this.fileId, required this.sha256, required this.link});

  final String fileId;
  final String sha256;
  final String link;
}

class CloudBackupEntry {
  const CloudBackupEntry({
    required this.id,
    required this.name,
    required this.size,
    required this.modifiedAt,
    required this.encrypted,
    this.md5 = '',
  });

  final String id;
  final String name;
  final int size;
  final DateTime modifiedAt;
  final bool encrypted;
  final String md5;
}

class StorageQuota {
  const StorageQuota({required this.usedBytes, required this.quotaBytes});

  final int usedBytes;
  final int quotaBytes;
}

abstract class PlatformBridge {
  /// Images and PDFs the user chose. [folder] opens a folder picker and
  /// returns every image and PDF inside it, sub-folders included.
  Future<List<PickedFile>> pickFiles({bool folder = false});

  Future<Uint8List?> pickBackup();

  /// Photographs pages with the camera (or picks photos on a computer) and
  /// returns them as JPEGs in order, turned and cleaned up as the person
  /// chose. Empty when they cancel.
  Future<List<ScanPage>> scanPages();
  Future<String> installApp();

  /// Files dropped onto the window.
  Stream<List<PickedFile>> get drops;

  /// Text from a PDF's text layer, or OCR (Bangla + English) for an image.
  /// Empty when nothing can be read. Runs on the device.
  Future<String> extractText(PickedFile file);

  /// Small settings and the document list (JSON), kept in the browser.
  Stream<void> get sessionChanges;
  String? readSetting(String key);
  void writeSetting(String key, String value);

  /// Original bytes, kept on this device (IndexedDB in the browser).
  Future<void> saveOriginal(String id, Uint8List bytes);
  Future<Uint8List?> loadOriginal(String id);
  Future<void> deleteOriginal(String id);

  void download(String fileName, Uint8List bytes, String mime);
  void openLink(String url);

  /// Address of the page the app runs on (sign-in links and invite links
  /// come back to it), and a way to tidy it once they are read.
  String get pageUrl;
  void replacePageUrl(String url);

  /// Google OAuth Client ID baked into the build, or empty.
  String get driveClientId;

  /// Asks Google for a token limited to files this app creates.
  Future<String> driveSignIn();

  /// Creates [folders] under My Drive when missing, then uploads.
  Future<DriveUpload> driveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  });

  /// Lists SmartDocs backup snapshots stored under [folders] in Google Drive.
  Future<List<CloudBackupEntry>> driveListBackups({
    required String token,
    required List<String> folders,
  });

  /// Downloads a specific backup file from Google Drive up to [maxBytes].
  Future<Uint8List> driveDownloadFile({
    required String token,
    required String fileId,
    required int maxBytes,
  });

  /// Whether OneDrive AppFolder integration is available in this runtime.
  bool get oneDriveConfigured;

  /// Signs in to Microsoft OneDrive (least-scope AppFolder PKCE) for this session.
  Future<String> oneDriveSignIn();

  /// Uploads an individual file under OneDrive AppFolder/[folders]/[name] and
  /// returns a SHA-256 verified result.
  Future<CloudUpload> oneDriveUpload({
    required String token,
    required List<String> folders,
    required String name,
    required String mime,
    required Uint8List bytes,
  });

  /// Estimated local device/browser storage usage and quota, if available.
  Future<StorageQuota?> storageQuota();

  /// Client-side authenticated encryption (SDEC v1 envelope: PBKDF2-HMAC-SHA256 + AES-256-GCM).
  Future<Uint8List> encryptBackup(Uint8List plaintext, String passphrase);

  /// Client-side authenticated decryption of an SDEC v1 encrypted backup.
  Future<Uint8List> decryptBackup(Uint8List ciphertext, String passphrase);
}

PlatformBridge createBridge() => impl.createPlatformBridge();
