/// Plain view models for the web app shell. The database contract lives in
/// supabase/migrations; these types only describe what the screens show.
library;

import 'dart:typed_data';

/// uploading: waiting in line for the cloud; sending: going up right now.
enum DocStatus { verified, filed, review, uploading, sending, failed }

enum IntakeSource { whatsapp, pc, phoneCamera, upload }

enum Decision { waiting, filed, rejected }

class Workspace {
  const Workspace({
    required this.name,
    required this.kind,
    required this.activeSeats,
    required this.seatLimit,
  });

  final String name;
  final String kind; // 'company' or 'personal'
  final int activeSeats;
  final int seatLimit;
}

class PipelineStage {
  const PipelineStage({
    required this.label,
    required this.count,
    required this.note,
    this.needsUser = false,
  });

  final String label;
  final int count;
  final String note;
  final bool needsUser;
}

class Kpi {
  const Kpi({
    required this.label,
    required this.value,
    required this.note,
    required this.trend,
  });

  final String label;
  final String value;
  final String note;

  /// Seven relative values (0–100) for the small trend bars.
  final List<int> trend;
}

class IntakeItem {
  final String id;
  const IntakeItem({
    this.id = '',
    this.space = '',
    required this.fileName,
    required this.source,
    required this.sourceLabel,
    required this.filedAs,
    required this.confidence,
    required this.status,
  });

  /// The vault it is in, when several are shown together.
  final String space;
  final String fileName;
  final IntakeSource source;
  final String sourceLabel;
  final String filedAs;
  final int confidence; // 0–100
  final DocStatus status;
}

class Renewal {
  const Renewal({required this.title, required this.entity, required this.daysLeft});

  final String title;
  final String entity;
  final int daysLeft;
}

class ExtractedField {
  const ExtractedField({required this.label, required this.value, required this.confidence});

  final String label;
  final String value;
  final int confidence;
}

class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.fileName,
    required this.sourceLabel,
    required this.suggestion,
    required this.confidence,
    required this.fields,
    required this.destination,
    required this.newName,
    this.restricted = false,
    this.categoryCode = 'other-documents',
    this.mime = '',
    this.textSnippet = '',
    this.decision = Decision.waiting,
    this.duplicateOf,
    this.readNote,
    this.expiry,
    this.filingStatus,
    this.space = '',
  });

  /// The vault it is in, when several are shown together.
  final String space;

  /// Why no text could be read, when the reader failed.
  final String? readNote;
  final DateTime? expiry;
  final DocStatus? filingStatus;

  final String id;
  final String fileName;
  final String sourceLabel;
  final String suggestion;
  final int confidence;
  final List<ExtractedField> fields;
  final List<String> destination;
  final String newName;
  final bool restricted;
  final String categoryCode;
  final String mime;

  /// First part of the text read from the file (empty for the demo).
  final String textSnippet;
  final Decision decision;
  final String? duplicateOf;

  bool get isPdf => mime == 'application/pdf';
  bool get isImage => mime.startsWith('image/');

  /// Fields the reviewer should double-check before approving.
  List<ExtractedField> get weakFields =>
      fields.where((f) => f.confidence < 80).toList(growable: false);
}

class VaultFolder {
  const VaultFolder({required this.name, required this.depth, this.restricted = false, this.key = '', this.count = 0});

  final String name;
  final int depth;
  final bool restricted;

  /// Category code, or "code/year" for a year sub-folder. Empty for the root.
  final String key;
  final int count;
}

class HistoryEvent {
  const HistoryEvent({required this.title, required this.detail, required this.when});

  final String title;
  final String detail;
  final String when;
}

enum OcrSyncPolicy {
  nonSensitiveOnly(
    'Sensitive docs local-only',
    'NID, Passport, Bank, Medical, Deed ও Visa-এর OCR লেখা Supabase-এ যাবে না (Recommended)।',
  ),
  none(
    'Never sync OCR text',
    'কোনো নথিরই OCR লেখা Supabase-এ যাবে না; শুধু নাম, ধরন ও মেয়াদ sync হবে।',
  ),
  all(
    'All documents',
    'প্রতিটি নথির সর্বোচ্চ ৪,০০০ অক্ষর OCR লেখা team search-এর জন্য sync হবে (আলাদা করে বন্ধ না করলে)।',
  );

  const OcrSyncPolicy(this.label, this.note);
  final String label;
  final String note;
}

enum CloudProvider {
  local('Local only'),
  googleDrive('Google Drive'),
  oneDrive('OneDrive'),
  webDav('WebDAV / Nextcloud'),
  dropbox('Dropbox');

  const CloudProvider(this.label);
  final String label;
}

enum BackupSchedule {
  manual('Manual only', 0),
  daily('Daily', 1),
  weekly('Weekly', 7),
  monthly('Monthly', 30);

  const BackupSchedule(this.label, this.days);
  final String label;
  final int days;
}

class VaultDocument {
  const VaultDocument({
    required this.fileName,
    required this.entity,
    required this.docType,
    required this.expires,
    required this.status,
    required this.originalName,
    required this.size,
    required this.history,
    this.id = '',
    this.spaceId = '',
    this.folderKey = '',
    this.mime = '',
    this.driveLink,
    this.oneDriveLink,
    this.webDavLink,
    this.dropboxPath,
    this.googleDriveVerified = false,
    this.oneDriveVerified = false,
    this.webDavVerified = false,
    this.dropboxVerified = false,
    this.ocrPrivate = false,
    this.ocrProtectedByPolicy = false,
    this.hasOriginal = false,
    this.searchText = '',
    this.expiryDate,
    this.cloudProblem,
    this.categoryCode = '',
    this.year,
  });

  /// Why the last cloud copy failed, in plain words, or null.
  final String? cloudProblem;

  /// Category code and filing year, for editing a filed document.
  final String categoryCode;
  final String? year;
  final String id;

  /// The vault it is in, when several are shown together ([entity] is its name).
  final String spaceId;
  final String folderKey;
  final String mime;
  final String? driveLink;
  final String? oneDriveLink;
  final String? webDavLink;
  final String? dropboxPath;
  final bool googleDriveVerified;
  final bool oneDriveVerified;
  final bool webDavVerified;
  final bool dropboxVerified;
  final bool ocrPrivate;
  final bool ocrProtectedByPolicy;

  /// The original bytes are kept in this browser and can be downloaded.
  final bool hasOriginal;
  final String searchText;
  final DateTime? expiryDate;
  final String fileName;
  final String entity;
  final String docType;
  final String expires;
  final DocStatus status;
  final String originalName;
  final String size;
  final List<HistoryEvent> history;
}

class StorageStatus {
  const StorageStatus({
    required this.provider,
    required this.configured,
    required this.connected,
    required this.filesInVault,
    required this.bytesInVault,
    required this.waitingForCloud,
    required this.inCloud,
    this.oneDriveConfigured = false,
    this.oneDriveConnected = false,
    this.inOneDrive = 0,
    this.waitingForOneDrive = 0,
    this.webDavConnected = false,
    this.inWebDav = 0,
    this.waitingForWebDav = 0,
    this.dropboxConnected = false,
    this.inDropbox = 0,
    this.waitingForDropbox = 0,
    this.primaryProvider = CloudProvider.googleDrive,
    this.secondaryProvider = CloudProvider.local,
  });

  final String provider;

  /// The build has a Google OAuth Client ID.
  final bool configured;

  /// Signed in to Google Drive (or primary cloud) during this session.
  final bool connected;
  final int filesInVault;
  final int bytesInVault;
  final int waitingForCloud;
  final int inCloud;
  final bool oneDriveConfigured;
  final bool oneDriveConnected;
  final int inOneDrive;
  final int waitingForOneDrive;
  final bool webDavConnected;
  final int inWebDav;
  final int waitingForWebDav;
  final bool dropboxConnected;
  final int inDropbox;
  final int waitingForDropbox;
  final CloudProvider primaryProvider;
  final CloudProvider secondaryProvider;
}

/// Bytes for a preview, or null when the original is not on this device.
typedef PreviewLoader = Future<Uint8List?> Function(String id);

/// One recent change in the vault, for the dashboard's activity list.
class ActivityItem {
  const ActivityItem({required this.docId, required this.fileName, required this.title, required this.detail, required this.when, required this.waiting, this.space = ''});
  final String docId;

  /// The vault it is in, when several are shown together.
  final String space;
  final String fileName;
  final String title;
  final String detail;
  final DateTime when;

  /// The document still waits in the review queue.
  final bool waiting;
}

/// Counts that need the owner's eye on the dashboard.
class AttentionCounts {
  const AttentionCounts({this.waiting = 0, this.expired = 0, this.expiringSoon = 0, this.uploadPending = 0, this.uploadFailed = 0});
  final int waiting;
  final int expired;
  final int expiringSoon;
  final int uploadPending;
  final int uploadFailed;
  int get total => waiting + expired + expiringSoon + uploadPending + uploadFailed;
}
