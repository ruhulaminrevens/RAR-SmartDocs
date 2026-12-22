
import 'package:flutter/foundation.dart';

import '../domain/categories.dart';
import 'models.dart';

/// What the screens read and do. [LiveRepository] (local_vault.dart) works
/// on the user's real files; [SampleRepository] is the demo. Every action
/// returns a short message for the user, or null when nothing needs saying.
abstract class DocumentRepository extends ChangeNotifier {
  bool get isSample;
  Workspace get workspace;
  List<DocCategory> get categories;

  /// No documents yet: the screens show how to start instead of zeros.
  bool get isEmpty;

  /// Shown while files are being read, classified or uploaded.
  String? get busyMessage;

  /// Determinate progress (0.0..1.0) during multi-file intake, or null when indeterminate.
  double? get busyProgress => null;

  /// True when the current bulk operation supports user cancellation.
  bool get canCancelBusy => false;

  /// Requests graceful cancellation after the active file finishes.
  void cancelBusy() {}

  List<PipelineStage> pipeline();
  List<Kpi> kpis();
  List<IntakeItem> intake();
  List<Renewal> renewals();
  int vaultHealthPercent();
  String vaultHealthNote();

  /// Items waiting for a person, plus the ones decided in this session so
  /// the screen can show what happened to them.
  List<ReviewItem> reviewQueue();
  int get waitingCount;
  List<VaultFolder> folders();
  List<VaultDocument> documents();
  StorageStatus storage();
  Future<Uint8List?> preview(String id);

  Future<String?> addFiles({bool folder = false});
  Future<String?> approve(String id, {String? categoryCode, String? year, DateTime? expiry, bool editExpiry = false});
  Future<String?> reject(String id);
  Future<String?> downloadOriginal(String id);
  Future<String?> openInCloud(String id);
  Future<String?> removeFromVault(String id);
  Future<String?> exportZip();
  Future<String?> connectCloud();
  Future<String?> syncToCloud();

  /// Photograph pages with the camera and file them as one PDF.
  Future<String?> scanDocument() async => _demoNote;

  /// Downloads a calendar file with expiry reminders: for one document, or
  /// for every filed document that has an expiry date.
  Future<String?> exportReminders({String? id}) async => _demoNote;

  /// Removed documents, kept for 30 days so a mistake can be undone.
  List<VaultDocument> trash() => const [];
  Future<String?> restoreFromTrash(String id) async => null;
  Future<String?> deleteForever(String id, {bool alsoCloud = false}) async => null;

  /// Deletes every Trash item for good; [alsoCloud] also sends their Google
  /// Drive copies to Drive's own trash.
  Future<String?> emptyTrash({bool alsoCloud = false}) async => null;

  /// Leaves several waiting files out of the vault at once.
  Future<String?> rejectMany(Iterable<String> ids) async {
    for (final id in ids.toList()) {
      await reject(id);
    }
    return null;
  }

  /// Moves several filed documents to Trash at once.
  Future<String?> removeMany(Iterable<String> ids) async {
    for (final id in ids.toList()) {
      await removeFromVault(id);
    }
    return null;
  }

  /// The first pages of a stored PDF as images (empty when it has none here).
  Future<List<Uint8List>> pdfPages(String id, {int maxPages = 3, int width = 900}) async => const [];

  /// Opens the file in the app's own viewer, without downloading it. With
  /// [textMode] its words can be selected and copied at once.
  Future<String?> openPreview(String id, {bool textMode = false}) async => _demoNote;

  /// Straightens a photographed page and sets it on A4 (or keeps it as a
  /// JPG). The photo as it came goes to Trash, so it can be restored.
  Future<String?> fixPage(String id) async => _demoNote;

  /// Gives a document a name of the person's own; blank goes back to the
  /// automatic "Category - Subject - Date" name.
  Future<String?> renameDocument(String id, String name) async => _demoNote;

  /// The page fixer works on photos.
  static bool canFixPage(String mime) =>
      mime.startsWith('image/') && !RegExp('svg|gif|hei[cf]', caseSensitive: false).hasMatch(mime);

  /// Files the given documents under [categoryCode], from the review queue or
  /// the vault; their names and cloud copies follow.
  Future<String?> moveDocuments(List<String> ids, String categoryCode) async => _demoNote;

  /// Corrects a filed document's category, year and expiry after approval;
  /// its name, folder and cloud copy follow.
  Future<String?> editFiled(String id, {required String categoryCode, String? year, DateTime? expiry}) async => _demoNote;

  /// Categories the user made for this vault.
  List<DocCategory> get customCategories => const [];

  /// Adds a category of the user's own to this vault.
  ({DocCategory? category, String? error}) createCategory(String name) => (category: null, error: _demoNote);

  /// Messages from work the user did not start with a button (a drop).
  final notice = ValueNotifier<String?>(null);
}

const _demoNote = 'Demo-তে এটা কাজ করে না। উপরে "My vault"-এ গিয়ে নিজের file দিয়ে চেষ্টা করুন।';

/// Synthetic data for the design preview. Names are illustrative only and
/// no real document, path or account identifier is stored in this repository.
class SampleRepository extends DocumentRepository {
  SampleRepository();

  final _decided = <String, Decision>{};

  @override
  bool get isSample => true;

  @override
  List<DocCategory> get categories => companyCategories;

  @override
  bool get isEmpty => false;

  @override
  String? get busyMessage => null;

  @override
  String vaultHealthNote() => '1,248 of 1,273 files have a verified copy and checksum in Drive.';

  @override
  int get waitingCount => reviewQueue().where((r) => r.decision == Decision.waiting).length;

  @override
  StorageStatus storage() => const StorageStatus(
        provider: 'Google Drive',
        configured: true,
        connected: true,
        filesInVault: 1273,
        bytesInVault: 5700 * 1024 * 1024,
        waitingForCloud: 0,
        inCloud: 1248,
      );

  @override
  Future<Uint8List?> preview(String id) async => null;

  @override
  Future<String?> approve(String id, {String? categoryCode, String? year, DateTime? expiry, bool editExpiry = false}) async {
    _decided[id] = Decision.filed;
    notifyListeners();
    return null;
  }

  @override
  Future<String?> reject(String id) async {
    _decided[id] = Decision.rejected;
    notifyListeners();
    return null;
  }

  @override
  Future<String?> addFiles({bool folder = false}) async => _demoNote;
  @override
  Future<String?> downloadOriginal(String id) async => _demoNote;
  @override
  Future<String?> openInCloud(String id) async => _demoNote;
  @override
  Future<String?> removeFromVault(String id) async => _demoNote;
  @override
  Future<String?> exportZip() async => _demoNote;
  @override
  Future<String?> connectCloud() async => _demoNote;
  @override
  Future<String?> syncToCloud() async => _demoNote;

  @override
  Workspace get workspace => const Workspace(
        name: 'Example Trading Ltd.',
        kind: 'company',
        activeSeats: 6,
        seatLimit: 10,
      );

  @override
  List<PipelineStage> pipeline() => [
        PipelineStage(label: 'Capture', count: 64, note: 'today'),
        PipelineStage(label: 'Read (OCR)', count: 58, note: 'বাংলা + English'),
        PipelineStage(label: 'Classify', count: 51, note: 'auto-filed'),
        PipelineStage(label: 'Review', count: waitingCount, note: waitingCount > 0 ? 'needs you' : 'clear', needsUser: waitingCount > 0),
        PipelineStage(label: 'Verify & file', count: 44, note: 'in Drive'),
      ];

  @override
  List<Kpi> kpis() => [
        Kpi(label: 'Verified in vault', value: '1,248', note: '+36 this week', trend: [30, 42, 38, 55, 48, 70, 82]),
        Kpi(label: 'Waiting for your review', value: '$waitingCount', note: waitingCount > 0 ? 'Pending decisions' : 'Queue clear', trend: [20, 35, 60, 40, 50, 30, 45]),
        Kpi(label: 'Renewals in 60 days', value: '3', note: '1 due in 12 days', trend: [10, 10, 20, 20, 40, 60, 90]),
        Kpi(label: 'Duplicates prevented', value: '86', note: 'Saved 412 MB in Drive', trend: [60, 45, 70, 52, 66, 58, 74]),
      ];

  @override
  List<IntakeItem> intake() => const [
        IntakeItem(fileName: 'IMG-20261220-WA0012.jpg', source: IntakeSource.whatsapp, sourceLabel: 'WhatsApp', filedAs: 'Trade License · 2026', confidence: 98, status: DocStatus.review),
        IntakeItem(fileName: 'BSTI_Certificate_Product_A.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'BSTI', confidence: 99, status: DocStatus.verified),
        IntakeItem(fileName: 'scan_0098.pdf', source: IntakeSource.phoneCamera, sourceLabel: 'Phone camera', filedAs: 'Fire License · 2026', confidence: 97, status: DocStatus.verified),
        IntakeItem(fileName: 'TIN_certificate.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · OneDrive', filedAs: 'TIN', confidence: 99, status: DocStatus.verified),
        IntakeItem(fileName: 'Invoice_DEC_0441.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'Finance › Invoices › 2026/12', confidence: 93, status: DocStatus.uploading),
        IntakeItem(fileName: 'photo_2026-11-03.jpg', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'Unclear', confidence: 41, status: DocStatus.review),
      ];

  @override
  List<Renewal> renewals() => const [
        Renewal(title: 'Trade License 2026', entity: 'Example Trading Ltd.', daysLeft: 12),
        Renewal(title: 'Fire License', entity: 'Example Trading Ltd.', daysLeft: 41),
        Renewal(title: 'BSTI · Product A', entity: 'Example Holdings', daysLeft: 58),
      ];

  @override
  int vaultHealthPercent() => 98;

  @override
  List<ReviewItem> reviewQueue() => [
        for (final r in _sampleQueue)
          ReviewItem(
            id: r.id,
            fileName: r.fileName,
            sourceLabel: r.sourceLabel,
            suggestion: r.suggestion,
            confidence: r.confidence,
            fields: r.fields,
            destination: r.destination,
            newName: r.newName,
            restricted: r.restricted,
            categoryCode: r.categoryCode,
            decision: _decided[r.id] ?? Decision.waiting,
          ),
      ];

  static const _sampleQueue = <ReviewItem>[
        ReviewItem(
          id: 'r1',
          fileName: 'IMG-20261220-WA0012.jpg',
          sourceLabel: 'WhatsApp',
          suggestion: 'Trade License · 2026',
          confidence: 98,
          fields: [
            ExtractedField(label: 'Company', value: 'Example Trading Ltd.', confidence: 98),
            ExtractedField(label: 'Document type', value: 'Trade License', confidence: 98),
            ExtractedField(label: 'Year', value: '2026', confidence: 96),
            ExtractedField(label: 'Issued by', value: 'Dhaka North City Corporation', confidence: 90),
            ExtractedField(label: 'Expiry date', value: '30 Jun 2027', confidence: 74),
          ],
          destination: ['Google Drive', 'SmartDocs', 'Example Trading Ltd.', 'Trade License', '2026'],
          categoryCode: 'trade-license',
          newName: 'Example_Trading_Trade_License_2026.jpg',
        ),
        ReviewItem(
          id: 'r2',
          fileName: 'photo_2026-11-03.jpg',
          sourceLabel: 'Office PC',
          suggestion: 'Unclear',
          confidence: 41,
          fields: [
            ExtractedField(label: 'Company', value: '', confidence: 30),
            ExtractedField(label: 'Document type', value: 'Other', confidence: 41),
          ],
          destination: ['Google Drive', 'SmartDocs', 'Example Trading Ltd.', 'Other Documents'],
          newName: 'photo_2026-11-03.jpg',
        ),
        ReviewItem(
          id: 'r3',
          fileName: 'NID_scan_back.jpg',
          sourceLabel: 'Phone camera',
          suggestion: 'NID · restricted',
          confidence: 88,
          restricted: true,
          fields: [
            ExtractedField(label: 'Document type', value: 'National ID (back)', confidence: 88),
          ],
          destination: ['Google Drive', 'SmartDocs', 'Example Trading Ltd.', 'NID'],
          categoryCode: 'nid',
          newName: 'NID_back.jpg',
        ),
        ReviewItem(
          id: 'r4',
          fileName: 'Agreement_draft_v3.pdf',
          sourceLabel: 'OneDrive',
          suggestion: 'Other',
          confidence: 62,
          fields: [
            ExtractedField(label: 'Document type', value: 'Agreement', confidence: 62),
          ],
          destination: ['Google Drive', 'SmartDocs', 'Example Trading Ltd.', 'Other Documents'],
          newName: 'Agreement_draft_v3.pdf',
        ),
      ];

  @override
  List<VaultFolder> folders() => const [
        VaultFolder(name: 'Example Trading Ltd.', depth: 0, count: 4),
        VaultFolder(name: 'BIDA', depth: 1, key: 'bida'),
        VaultFolder(name: 'RJSC', depth: 1, key: 'rjsc'),
        VaultFolder(name: 'TIN', depth: 1, key: 'tin'),
        VaultFolder(name: 'BIN (VAT)', depth: 1, key: 'bin'),
        VaultFolder(name: 'Trade License', depth: 1, key: 'trade-license', count: 3),
        VaultFolder(name: '2025', depth: 2, key: 'trade-license/2025'),
        VaultFolder(name: '2026', depth: 2, key: 'trade-license/2026', count: 3),
        VaultFolder(name: 'Fire License', depth: 1, key: 'fire-license'),
        VaultFolder(name: 'Factory License', depth: 1, key: 'factory-license'),
        VaultFolder(name: 'BSTI', depth: 1, key: 'bsti'),
        VaultFolder(name: 'Import License', depth: 1, key: 'import-license'),
        VaultFolder(name: 'IRC', depth: 1, key: 'irc'),
        VaultFolder(name: 'Trademark', depth: 1, key: 'trademark'),
        VaultFolder(name: 'NID', depth: 1, restricted: true, key: 'nid'),
        VaultFolder(name: 'Other Documents', depth: 1, key: 'other-documents', count: 1),
      ];

  @override
  List<VaultDocument> documents() => const [
        VaultDocument(
          id: 'd1',
          folderKey: 'trade-license/2026',
          fileName: 'Example_Trading_Trade_License_2026.jpg',
          entity: 'Example Trading Ltd.',
          docType: 'Trade License',
          expires: '30 Jun 2027',
          status: DocStatus.verified,
          originalName: 'IMG-20261220-WA0012.jpg',
          size: '1.8 MB',
          history: [
            HistoryEvent(title: 'Verified in Google Drive', detail: 'sha256 3f9a…c21e matches', when: '20 Dec, 2:41 PM'),
            HistoryEvent(title: 'Approved by Demo Owner', detail: 'Trade License · 2026', when: '20 Dec, 2:40 PM'),
            HistoryEvent(title: 'Received from WhatsApp', detail: 'IMG-20261220-WA0012.jpg', when: '20 Dec, 2:31 PM'),
          ],
        ),
        VaultDocument(
          id: 'd2',
          folderKey: 'trade-license/2026',
          fileName: 'Example_Holdings_Trade_License_2026.pdf',
          entity: 'Example Holdings',
          docType: 'Trade License',
          expires: '30 Jun 2027',
          status: DocStatus.verified,
          originalName: 'TL_EH_2026.pdf',
          size: '640 KB',
          history: [
            HistoryEvent(title: 'Verified in Google Drive', detail: 'sha256 9b12…07ad matches', when: '3 Feb, 11:02 AM'),
            HistoryEvent(title: 'Auto-filed by rule', detail: 'Trade License · 2026', when: '3 Feb, 11:01 AM'),
          ],
        ),
        VaultDocument(
          id: 'd3',
          folderKey: 'trade-license/2026',
          fileName: 'Example_Retail_Trade_License_2026.pdf',
          entity: 'Example Retail',
          docType: 'Trade License',
          expires: 'Not confirmed',
          status: DocStatus.review,
          originalName: 'scan_0041.pdf',
          size: '820 KB',
          history: [
            HistoryEvent(title: 'Expiry date needs a check', detail: 'AI was 61% sure of the date', when: '18 Feb, 4:15 PM'),
          ],
        ),
        VaultDocument(
          id: 'd4',
          folderKey: 'other-documents',
          fileName: 'Trade_License_2026_fee_receipt.pdf',
          entity: 'Example Trading Ltd.',
          docType: 'Receipt',
          expires: '—',
          status: DocStatus.verified,
          originalName: 'receipt.pdf',
          size: '210 KB',
          history: [
            HistoryEvent(title: 'Verified in Google Drive', detail: 'sha256 51c0…8e3f matches', when: '12 Jan, 9:30 AM'),
          ],
        ),
      ];
}
