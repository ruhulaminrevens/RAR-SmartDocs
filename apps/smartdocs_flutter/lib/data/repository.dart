import 'models.dart';

/// What the screens need. A Supabase-backed implementation replaces
/// [SampleRepository] once the owner picks the Supabase project.
abstract interface class DocumentRepository {
  bool get isSample;
  Workspace get workspace;
  List<PipelineStage> pipeline();
  List<Kpi> kpis();
  List<IntakeItem> intake();
  List<Renewal> renewals();
  int vaultHealthPercent();
  List<ReviewItem> reviewQueue();
  List<VaultFolder> folders();
  String selectedFolderPath();
  List<VaultDocument> documents();
}

/// Synthetic data for the design preview. Names are illustrative only and
/// no real document, path or account identifier is stored in this repository.
class SampleRepository implements DocumentRepository {
  const SampleRepository();

  @override
  bool get isSample => true;

  @override
  Workspace get workspace => const Workspace(
        name: 'NABIAD Distribution Ltd.',
        kind: 'company',
        activeSeats: 6,
        seatLimit: 10,
      );

  @override
  List<PipelineStage> pipeline() => const [
        PipelineStage(label: 'Capture', count: 64, note: 'today'),
        PipelineStage(label: 'Read (OCR)', count: 58, note: 'বাংলা + English'),
        PipelineStage(label: 'Classify', count: 51, note: 'auto-filed'),
        PipelineStage(label: 'Review', count: 7, note: 'needs you', needsUser: true),
        PipelineStage(label: 'Verify & file', count: 44, note: 'in Drive'),
      ];

  @override
  List<Kpi> kpis() => const [
        Kpi(label: 'Verified in vault', value: '1,248', note: '+36 this week', trend: [30, 42, 38, 55, 48, 70, 82]),
        Kpi(label: 'Waiting for your review', value: '7', note: 'Oldest: 2 days', trend: [20, 35, 60, 40, 50, 30, 45]),
        Kpi(label: 'Renewals in 60 days', value: '3', note: '1 due in 12 days', trend: [10, 10, 20, 20, 40, 60, 90]),
        Kpi(label: 'Duplicates prevented', value: '86', note: 'Saved 412 MB in Drive', trend: [60, 45, 70, 52, 66, 58, 74]),
      ];

  @override
  List<IntakeItem> intake() => const [
        IntakeItem(fileName: 'IMG-20261220-WA0012.jpg', source: IntakeSource.whatsapp, sourceLabel: 'WhatsApp', filedAs: 'Trade License · 2026', confidence: 98, status: DocStatus.review),
        IntakeItem(fileName: 'BSTI_Certificate_Signal_Coil.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'BSTI', confidence: 99, status: DocStatus.verified),
        IntakeItem(fileName: 'scan_0098.pdf', source: IntakeSource.phoneCamera, sourceLabel: 'Phone camera', filedAs: 'Fire License · 2026', confidence: 97, status: DocStatus.verified),
        IntakeItem(fileName: 'TIN_certificate.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · OneDrive', filedAs: 'TIN', confidence: 99, status: DocStatus.verified),
        IntakeItem(fileName: 'Invoice_DEC_0441.pdf', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'Finance › Invoices › 2026/12', confidence: 93, status: DocStatus.uploading),
        IntakeItem(fileName: 'photo_2026-11-03.jpg', source: IntakeSource.pc, sourceLabel: 'Office PC · Downloads', filedAs: 'Unclear', confidence: 41, status: DocStatus.review),
      ];

  @override
  List<Renewal> renewals() => const [
        Renewal(title: 'Trade License 2026', entity: 'NABIAD Distribution Ltd.', daysLeft: 12),
        Renewal(title: 'Fire License', entity: 'NABIAD Distribution Ltd.', daysLeft: 41),
        Renewal(title: 'BSTI · Signal Coil', entity: 'NZ Corporation', daysLeft: 58),
      ];

  @override
  int vaultHealthPercent() => 98;

  @override
  List<ReviewItem> reviewQueue() => const [
        ReviewItem(
          id: 'r1',
          fileName: 'IMG-20261220-WA0012.jpg',
          sourceLabel: 'WhatsApp',
          suggestion: 'Trade License · 2026',
          confidence: 98,
          fields: [
            ExtractedField(label: 'Company', value: 'NABIAD Distribution Ltd.', confidence: 98),
            ExtractedField(label: 'Document type', value: 'Trade License', confidence: 98),
            ExtractedField(label: 'Year', value: '2026', confidence: 96),
            ExtractedField(label: 'Issued by', value: 'Dhaka North City Corporation', confidence: 90),
            ExtractedField(label: 'Expiry date', value: '30 Jun 2027', confidence: 74),
          ],
          destination: ['Google Drive', 'Document Group', 'TRADE LIC', '2026'],
          newName: 'NABIAD_Trade_License_2026.jpg',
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
          destination: ['Google Drive', 'Document Group', 'Other Documents'],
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
          destination: ['Google Drive', 'Document Group', 'NID'],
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
          destination: ['Google Drive', 'Document Group', 'Other Documents'],
          newName: 'Agreement_draft_v3.pdf',
        ),
      ];

  @override
  List<VaultFolder> folders() => const [
        VaultFolder(name: 'Document Group', depth: 0),
        VaultFolder(name: 'BIDA', depth: 1),
        VaultFolder(name: 'RJSC', depth: 1),
        VaultFolder(name: 'TIN', depth: 1),
        VaultFolder(name: 'BIN', depth: 1),
        VaultFolder(name: 'TRADE LIC', depth: 1),
        VaultFolder(name: '2025', depth: 2),
        VaultFolder(name: '2026', depth: 2),
        VaultFolder(name: 'FIRE LIC', depth: 1),
        VaultFolder(name: 'FACTORY LIC', depth: 1),
        VaultFolder(name: 'BSTI', depth: 1),
        VaultFolder(name: 'IMPORT LIC', depth: 1),
        VaultFolder(name: 'IRC', depth: 1),
        VaultFolder(name: 'TRADEMARK', depth: 1),
        VaultFolder(name: 'NID', depth: 1, restricted: true),
        VaultFolder(name: 'Other Documents', depth: 1),
      ];

  @override
  String selectedFolderPath() => 'Document Group › TRADE LIC › 2026';

  @override
  List<VaultDocument> documents() => const [
        VaultDocument(
          fileName: 'NABIAD_Trade_License_2026.jpg',
          entity: 'NABIAD Distribution Ltd.',
          docType: 'Trade License',
          expires: '30 Jun 2027',
          status: DocStatus.verified,
          originalName: 'IMG-20261220-WA0012.jpg',
          size: '1.8 MB',
          history: [
            HistoryEvent(title: 'Verified in Google Drive', detail: 'sha256 3f9a…c21e matches', when: '20 Dec, 2:41 PM'),
            HistoryEvent(title: 'Approved by Ruhul Amin', detail: 'Trade License · 2026', when: '20 Dec, 2:40 PM'),
            HistoryEvent(title: 'Received from WhatsApp', detail: 'IMG-20261220-WA0012.jpg', when: '20 Dec, 2:31 PM'),
          ],
        ),
        VaultDocument(
          fileName: 'NZ_Corporation_Trade_License_2026.pdf',
          entity: 'NZ Corporation',
          docType: 'Trade License',
          expires: '30 Jun 2027',
          status: DocStatus.verified,
          originalName: 'TL_NZ_2026.pdf',
          size: '640 KB',
          history: [
            HistoryEvent(title: 'Verified in Google Drive', detail: 'sha256 9b12…07ad matches', when: '3 Feb, 11:02 AM'),
            HistoryEvent(title: 'Auto-filed by rule', detail: 'Trade License · 2026', when: '3 Feb, 11:01 AM'),
          ],
        ),
        VaultDocument(
          fileName: 'Nabiad_ChawkBazar_Trade_License_2026.pdf',
          entity: 'Nabiad ChawkBazar',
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
          fileName: 'Trade_License_2026_fee_receipt.pdf',
          entity: 'NABIAD Distribution Ltd.',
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
