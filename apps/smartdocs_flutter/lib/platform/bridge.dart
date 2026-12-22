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

/// Lightweight handle to a user-selected file whose bytes are loaded on demand
/// so large folder imports (up to 500 files / 512 MiB) stay low-RAM.
class StagedFile {
  const StagedFile({
    required this.index,
    required this.name,
    required this.path,
    required this.mime,
    required this.size,
  });

  final int index;
  final String name;
  final String path;
  final String mime;
  final int size;
}

class PickedBatch {
  const PickedBatch({
    required this.files,
    required this.readBytes,
    required this.dispose,
  });

  final List<StagedFile> files;
  final Future<Uint8List?> Function(int index) readBytes;
  final void Function() dispose;

  factory PickedBatch.fromList(List<PickedFile> list) => PickedBatch(
        files: [
          for (var i = 0; i < list.length; i++)
            StagedFile(
              index: i,
              name: list[i].name,
              path: list[i].path,
              mime: list[i].mime,
              size: list[i].bytes.length,
            ),
        ],
        readBytes: (index) async => (index >= 0 && index < list.length) ? list[index].bytes : null,
        dispose: () {},
      );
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

/// A straightened page from the page fixer, at the photo's own resolution.
class FixedPage {
  const FixedPage({required this.jpeg, required this.width, required this.height, this.asPdf = true});

  final Uint8List jpeg;
  final int width;
  final int height;

  /// Saved as an A4 PDF page (true) or as a JPG photo (false).
  final bool asPdf;
}

abstract class PlatformBridge {
  /// Images and PDFs the user chose. [folder] opens a folder picker and
  /// returns every image and PDF inside it, sub-folders included.
  Future<List<PickedFile>> pickFiles({bool folder = false});

  /// Streams user-selected files one at a time without loading every file into
  /// memory upfront. Returns null when the user cancels or no files match.
  Future<PickedBatch?> pickBatch({bool folder = false});

  /// Shares lightweight `"lowercasedName|size"` hints of files already in the
  /// active vault so the folder picker can flag & auto-uncheck likely duplicates.
  void setKnownFileHints(List<String> keys);

  Future<Uint8List?> pickBackup();

  /// One picture (JPG, PNG or WebP, up to 15 MB) for a profile photo or a
  /// company logo; null when the person cancels.
  Future<Uint8List?> pickPicture();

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

  /// Opens Google's popup and returns a one-time code that the
  /// `drive-token` Edge Function turns into a lasting Drive link.
  Future<String> driveCode();

  /// Draws the first [maxPages] pages of a PDF as JPEG images, [width] pixels
  /// wide, for showing the real document inside the app.
  Future<List<Uint8List>> renderPdfPages(Uint8List bytes, {int maxPages = 3, int width = 900});

  /// Moves a file this app created in Google Drive into [folders] (made when
  /// missing) and renames it to [name].
  Future<void> driveMove({
    required String token,
    required String fileId,
    required List<String> folders,
    required String name,
  });

  /// Sends a file this app created in Google Drive to Drive's trash, where
  /// it can still be restored for 30 days.
  Future<void> driveTrash({required String token, required String fileId});

  /// Opens the file in a viewer inside the app (PDF pages, photo, or the
  /// text read from a Word file). Returns false where no viewer exists.
  Future<bool> showPreview({
    required String name,
    required String mime,
    required Uint8List bytes,
    String text = '',
    bool textMode = false,
  });

  /// Opens the page fixer on a photo: the person sets the paper's corners,
  /// turns and cleans it. Null when they cancel or it is not a photo.
  Future<FixedPage?> fixPage({required String name, required String mime, required Uint8List bytes});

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

  /// A fresh OneDrive access token from the kept refresh token, without a
  /// pop-up; null when there is none or Microsoft refused it.
  Future<String?> oneDriveRenew();

  /// Whether a OneDrive refresh token is kept on this device.
  bool get oneDriveRenewable;

  /// Forgets the kept OneDrive refresh token (Disconnect).
  void oneDriveForget();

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

  /// Emits the newly deployed version/build string whenever a live web update is detected.
  Stream<String> get updates;

  /// Manually checks for a newly deployed build; returns version/build label if available, else null.
  Future<String?> checkForUpdate();

  /// Clears app/service-worker HTTP caches (preserving vault files & settings) and reloads.
  Future<void> clearCacheAndReload();

  /// Lets the app breathe between files of a batch. On the web this avoids
  /// timers, which Chrome slows to once a second (later once a minute) while
  /// the app is minimized or the screen is off.
  Future<void> yieldTask();

  /// While on, keeps the screen awake (app open) and asks the browser not to
  /// freeze the page, so a batch keeps going. Harmless where unsupported.
  void keepWorking(bool on);

  /// True while the app is minimized, behind another app or the screen is off.
  bool get pageHidden;

  /// Fires each time the app comes back on screen.
  Stream<void> get pageShown;
}

PlatformBridge createBridge() => impl.createPlatformBridge();
