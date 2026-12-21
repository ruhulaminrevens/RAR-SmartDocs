/// Release history shown in the one-time "What's new" popup after updates
/// and under Settings → App. Keep [currentAppVersion] in sync with the top
/// entry of [releaseNotes].
library;

class ReleaseNote {
  const ReleaseNote({
    required this.version,
    required this.date,
    required this.highlights,
  });

  final String version;
  final String date;
  final List<String> highlights;
}

const currentAppVersion = '0.3.6';

const releaseNotes = <ReleaseNote>[
  ReleaseNote(
    version: '0.3.6',
    date: '2026-12-21',
    highlights: [
      'Mobile web fallback for "Scan a folder": Android and iPhone browsers automatically open the multi-select Gallery / File Manager picker instead of stalling on unsupported folder inputs.',
      'Native Android APK now supports real recursive phone folder scanning via Android Storage Access Framework (SAF / ACTION_OPEN_DOCUMENT_TREE) with 1-file-at-a-time streaming and zero broad storage permissions.',
    ],
  ),
  ReleaseNote(
    version: '0.3.5',
    date: '2026-12-21',
    highlights: [
      'Automatic update detection: whenever a new release is deployed, a compact "Update & reload" popup appears at the bottom so you can clear stale app cache and reload with one click (your vault files stay safe).',
      'One-time "What\'s new" board after updates, plus "Check for update", "What\'s new", and "Clear cache & reload" controls under Settings → App.',
    ],
  ),
  ReleaseNote(
    version: '0.3.4',
    date: '2026-12-21',
    highlights: [
      'Smart Folder Importer v2 for large folders (10,000+ files): instant Smart Docs / PDF / Image / Recent 30d filter chips, sorting (Smart match, Newest, Largest, Name), subfolder selector, and "In vault" duplicate pre-hints.',
      'Low-RAM 1-file-at-a-time streaming intake (up to 500 files / 512 MiB), 3–5× faster OCR with automatic image downscaling & tiny-icon skip, batched saves, and a live progress bar with Cancel.',
    ],
  ),
  ReleaseNote(
    version: '0.3.3',
    date: '2026-12-21',
    highlights: [
      'Added WebDAV / Nextcloud (Self-hosted / Office NAS) with SHA-256 readback verification and Dropbox (API v2 with content_hash verification) to Multi-Cloud Storage Manager.',
      'Native Windows & Android builds now support Web-compatible SDEC v1 AES-256-GCM encrypted backups (.smartdocs.enc).',
    ],
  ),
  ReleaseNote(
    version: '0.3.2',
    date: '2026-12-21',
    highlights: [
      'Team Vault Role-Based Privacy: sensitive categories (NID, Passport, Bank, Medical, Deed, Visa, Birth/Marriage, Identity) are enforced as Owner & Admin only via Supabase RLS.',
    ],
  ),
  ReleaseNote(
    version: '0.3.1',
    date: '2026-12-21',
    highlights: [
      'Multi-Cloud Storage Manager with Primary & Secondary backup cloud selection, OneDrive AppFolder category filing, Team Vault OCR privacy policy, client-side AES-256-GCM encrypted backups, Google Drive in-app restore, and compact desktop notifications.',
    ],
  ),
];
