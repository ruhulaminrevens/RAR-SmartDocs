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
}

PlatformBridge createBridge() => impl.createPlatformBridge();
