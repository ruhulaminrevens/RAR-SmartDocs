# RAR SmartDocs — Project State / Handover

## 26 December 2026 · In-app assistant (v0.4.16)

- [ADR 0017](adr/0017-in-app-assistant.md). ✨ button at the bottom right opens a chat that answers from the open vault on this device: where a document is, when it expires, what expires within 60 days, how many documents, the review queue and cloud copies. Bangla, English and romanized Bangla; "এটা" means the documents just shown. Opening a document from an answer uses the search path.
- No network, no AI, nothing stored; the chat is gone when the window closes. Asking RAR-AI (the parent assistant) needs a SmartDocs server door and the owner's approval; not built.
- Tests: `test/assistant_test.dart` (9 unit tests on synthetic documents, 1 widget test in the demo). Built and tested only in CI on the PR: this change was written in a container without the Flutter SDK.
- Rollback: revert the commit. No storage format change.

## 22 December 2026 · Personal as the head of all companies, company switcher, logos (v0.4.15)

- **Head view (`lib/data/head.dart`)**: while the first Personal vault is open, the read models (documents, folders, review queue, KPIs, renewals, activity, trash, export) cover every local vault. Documents of another vault carry the id `vaultId::documentId`. Reads go to a read-only copy of that vault; changes open the owning vault, run there with the app busy, and close it. Nothing is copied or merged in storage. Team vaults are not included (the group panel covers them). Cloud sync, storage counts and backups stay per vault.
- **Rule for later changes**: a method that takes a document id must route ids of other vaults (`HeadView._elsewhere`), and the vault on screen is only ever written through the live repository object.
- **Switcher and Move**: the top-bar company name switches vault in place. Move has Category and Company tabs, also from the Review queue. `moveToVault` saves the target before removing from the source.
- **Pictures (`lib/data/pictures.dart`)**: profile photo and vault logos are 256 px PNGs kept on this device only; not in backups, not synced.
- **Known limits**: renaming a vault does not rename its Drive folder. OneDrive, WebDAV and Dropbox copies do not follow a move to another company; Google Drive copies do.
- Rollback: revert the commit. No storage format change, so older builds read the same vaults.
## RAR-AI launcher · review on 5b716cb

Members → company workspace, web only. Require matching signed-in owner/admin membership. No document access or automatic submission. Native platforms use a stub. Check owner/admin visibility and absence for personal, sample, viewer, loading, error and signed-out states after switching teams. Flutter build and real tenant tests pending at handover. Remove the card and platform imports to roll back.

## 21 December 2026 · Mobile Browser Folder Fallback & Native Android SAF Folder Scan (v0.3.6)

- **Mobile Web `Scan a folder` Fallback (`web/smartdocs_bridge.js`)**: Detects Android/iOS mobile browsers or browsers lacking `webkitdirectory` and automatically launches the multi-select Gallery/File Manager picker with an inline note inside `Choose documents` (zero dead-end on phones; desktop `webkitdirectory` unchanged).
- **Native Android SAF Recursive Folder Scan (`android_saf/MainActivity.kt`, `lib/native_main.dart`, `.github/workflows/native-preview.yml`)**: Uses Android Storage Access Framework (`ACTION_OPEN_DOCUMENT_TREE` + `DocumentsContract`) via `MethodChannel('com.freebangla.smartdocs/saf')` to recursively scan user-selected phone folders (Downloads, Documents, WhatsApp Media, SD card) without `MANAGE_EXTERNAL_STORAGE`, streaming 1 file at a time into `PickedBatch` (up to 500 files / 512 MiB, blocking hidden/system folders). Compiled into the Android debug APK on CI.

## 21 December 2026 · Auto-Update Popup, Clear Cache & Reload, and One-Time "What's new" Board (v0.3.5)

- **Automatic release detection (`web/version.json`, `web/sw.js`, `web/smartdocs_bridge.js`, `.github/workflows/pages.yml`)**: Every GitHub Pages deploy stamps `version.json` with `currentAppVersion` + commit SHA (never cached by `sw.js`). Open tabs detect new deploys automatically on visibility return / 3-minute interval / SW updates and float a compact bottom **`Update & reload`** banner.
- **Safe Clear Cache & Reload**: Clears only Service Worker / app HTTP caches (preserving `IndexedDB` vault originals, `localStorage` vault metadata/settings, and Android `smartdocs-share` cache), sets `whats_new.pending = 1`, unregisters stale SW, and reloads cleanly.
- **One-Time "What's new" Board (`lib/domain/releases.dart`, `lib/ui/widgets/whats_new.dart`, `lib/ui/shell.dart`, `lib/ui/screens/setup.dart`)**: Opens automatically **once** after reload/upgrade with a gradient header, scrollable version cards, and `CURRENT` badge; also accessible anytime under **Settings → App** alongside **`Check for update`** and **`Clear cache & reload`**.

## 21 December 2026 · Smart Folder Importer v2 (Phase A + Phase B)

Upgraded bulk folder scanning (`web/smartdocs_bridge.js`, `web/index.html`, `lib/platform/bridge*.dart`, `lib/data/local_vault.dart`, `lib/ui/shell.dart`) for 10,000+ file directories (e.g. `Downloads`):
- **Phase A (Instant Triage Picker)**: Pre-scored English+Bangla `Smart docs` filter chip, `PDFs` / `Images` / `Recent 30d` chips, `Sort` (`Smart match` / `Newest` / `Largest` / `Name`), subfolder dropdown, `Skip tiny icons (<15 KB)` toggle, `In vault` duplicate pre-hints (`smartdocsSetKnownFiles`), debounced search, rich metadata rows (type badge, smart tag, size, date), and expanded limit (`500 files / 512 MiB` ceiling with smart 100-file initial selection).
- **Phase B (Streaming, OCR & Stability Engine)**: Zero-RAM-spike streaming file reads (`smartdocsPickStream` / `smartdocsReadStaged` / `smartdocsClearStaged`), OCR image downscale (`1600px` max) + grayscale/contrast preprocessing + `<120px` icon skip, PDF selectable-text OCR short-circuit, batched vault persistence (every 10 files with rollback safety), per-file unreadable recovery, and determinate progress bar + `Cancel` button in `_BusyBar`.

## 21 December 2026 · WebDAV / Nextcloud, Dropbox & Native SDEC v1 Encryption (PR #14)

[ADR 0016](adr/0016-webdav-dropbox-and-native-encryption.md) (built on `main` after PR #10 merged at `e8d7a36`):
- **WebDAV / Nextcloud (Self-hosted / Office NAS)**: HTTPS-only `WebDavClient` with `MKCOL` folder hierarchy (`RAR SmartDocs/<Workspace>/<Category>/[Year]`), `PUT` upload, and `GET` readback `SHA-256` verification. Password stays in session memory only; only non-secret server URL and username hints persist per vault.
- **Dropbox (Alternative Cloud)**: API v2 `DropboxClient` with Unicode-escaped `Dropbox-API-Arg`, `content_hash` verification, and session-only access token.
- **Unified Multi-Cloud Storage Manager**: `Primary Storage`, `Secondary Backup Cloud`, `Auto-Sync`, and `Sync & migrate all clouds` now orchestrate Google Drive, OneDrive, WebDAV / Nextcloud, and Dropbox.
- **Native Web-compatible Encrypted Backups (`SDEC` v1)**: Pure-Dart FIPS-197 AES-256-GCM + PBKDF2-HMAC-SHA256 (`lib/domain/sdec_cipher.dart`) wired into `NativeVault` (`lib/native_main.dart`) via `Isolate.run`, verified byte-for-byte compatible with OpenSSL and Chrome Web Crypto (`window.smartdocsDecrypt`).
- **Pending live verification (NOT_RUN)**: Live user Nextcloud/NAS & Dropbox account sign-in/upload (CORS check on user NAS), and physical Windows/Android device QA.

## 21 December 2026 · Native offline adapter (PR #10 merged to main `e8d7a36`)

Native preview uses `lib/native_main.dart` with no cloud config (offline preview). Local app support storage, user-selected Windows document folders or mobile multi-select, 500 files / 90 MiB, preserving relative subfolder paths while blocking system/hidden directories and symlinks. Merged to `main` (`e8d7a36`). Pending physical Windows/Android QA, native OCR, native OAuth cloud integration, and code signing. Do not use real documents or distribute preview builds. Web entry point unchanged.

## 21 December 2026 · Multi-Cloud Storage Manager, Encrypted Backups & OCR Privacy

[ADR 0015](adr/0015-multi-cloud-storage-and-privacy.md) (merged to `main` via PR #12 `71ea2d9`):
- **Team Vault OCR privacy**: Per-vault `OcrSyncPolicy` (defaults to `nonSensitiveOnly`, keeping NID/Passport/Bank/Medical/Deed/Visa/Birth/Marriage OCR text local-only) + per-document `Keep OCR local` toggle in Vault detail panel; scrubs previously synced `ocr_text` on next sync. No DB migration required.
- **OneDrive individual file organization & dual-cloud sync**: Per-vault Primary Storage (`Google Drive` / `OneDrive` / `Local only`), Secondary Backup Cloud, Auto-Sync toggle, and `Sync & migrate all clouds`. OneDrive files into `Apps/RAR SmartDocs/<Workspace>/<Category>/[Year]` via least-scope `Files.ReadWrite.AppFolder` with SHA-256 verification (simple PUT ≤ 4 MiB, Graph chunked upload session > 4 MiB). No OAuth scope expansion.
- **Client-side encrypted backups (`SDEC` v1) & Google Drive in-app restore**: Web Crypto `PBKDF2-HMAC-SHA256` (310,000 iterations) + `AES-256-GCM` (AAD-authenticated 37-byte header) for `.smartdocs.enc` local and cloud backups; Google Drive in-app backup version picker with MD5 check; browser storage quota bar; backup schedule reminders (`manual`/`daily`/`weekly`/`monthly`); compact 460px desktop toast with close button.
- **Pending live verification (NOT_RUN)**: Real personal Google/Microsoft OAuth sign-in, OneDrive live upload/restore on `https://files.freebangla.com/`, and physical Windows/Android device QA on PR #10.

## OneDrive web backup · development

Settings → Backup → Cloud backup → OneDrive, Google Drive or Both clouds. Selection and last verification persist per vault on this device. One snapshot, independent results, manual retry. Google restore uses a downloaded .smartdocs file via Restore backup. OneDrive restore uses Choose backup. Local vaults only, no background sync. Each operation uses an account picker with delegated Files.ReadWrite.AppFolder and PKCE. Unencrypted originals and metadata, 128 MiB cap. Upload is verified by readback. The digest detects damage, not malicious replacement. Personal and work account consent, upload and restore with synthetic data pending on the registered HTTPS origin. No changes to native PR #10.

Date: 2026-12-20. This is the initial documentation checkpoint, not a software release.

## 21 December 2026 · filtered register (S620 web)

Vault → Expiry range → CSV report. Upcoming windows include today through day 7, 30, 60 or 90. Expired and undated records are separate. Export covers all filtered pages of the active vault, excluding OCR text, Drive links and file bytes. Treat the CSV as private. Tests in register_test.dart cover date boundaries, spreadsheet quoting and row scope. No migration. Revert the register commit to roll back.

## 21 December 2026 · company groups

[ADR 0014](adr/0014-company-groups.md): many companies at once, one invite link for several companies, automatic routing to the named sister company, and an All companies panel (search + 90-day expiries). Migration `group_invitations` applied to the hosted project.

## 21 December 2026 · team vaults

[ADR 0013](adr/0013-team-vaults.md): cloud workspaces appear as team vaults; members share one document list (details and read text, not file bytes). Migration `team_documents` applied to the hosted project rar-smartdocs; advisors show only the intended RPC notices.

## 21 December 2026 · camera scan, share target, reminders, Trash

[ADR 0012](adr/0012-scan-share-reminders-trash.md): camera scan to PDF, Android "Share → SmartDocs" for the installed app, offline start, expiry reminders as a calendar file, and a 30-day Trash. Native apps, OneDrive, WhatsApp Business auto-import and team-shared documents wait on owner decisions or accounts (listed in the ADR).

## 21 December 2026 · smart folders

[ADR 0010](adr/0010-smart-folders.md) covers the next action, smart views and mobile navigation after PR #7. Smart folders একই vault-এর filed নথি দেখায়। মূল ফাইল ও folder অপরিবর্তিত। The preview ZIP remains older. No provider changes. Local Node contract tests passed (9). Flutter checks run on GitHub Actions because the local SDK is unavailable. See [branch CI](https://github.com/ruhulaminrevens/RAR-SmartDocs/actions/workflows/ci.yml?branch=feat%2Fsmartdocs-scan-workspace) and Pages history for actual status.

## 21 December 2026 · archive interface

UI change based on merged PR #6 (4ee50e1). [ADR 0009](adr/0009-archive-interface.md) records the design audit, responsive behaviour and rollback. No database, permission or release version change. Previous release ZIP predates this UI.

Local checks: 9 Node contract tests passed. Flutter SDK unavailable locally. Use the [task checks](https://github.com/ruhulaminrevens/RAR-SmartDocs/actions/workflows/ci.yml?branch=feat%2Fdocument-workspace-design) for the CI result and Pages history for deployment. New widget coverage includes real queue counts in the sample view, empty workspace shortcuts, dark mode and recovery from no matches. Live sign-in and external drives are outside this UI task.

## 21 December 2026 · earlier web handover

Web 0.3.0 preview is on main. PR #6 follows main ceaf254 and adjusts mobile navigation, settings and vault editing. See [ADR 0008](adr/0008-personal-workspaces.md) and [PR checks](https://github.com/ruhulaminrevens/RAR-SmartDocs/pull/6/checks). Latest release ZIP is the earlier 0.3.0 preview. No change to stored document formats or permissions in this UI patch.

The hosted ten_seats migration is present. Read-only inspection found default 10, no non-ten workspace rows and an enabled membership limit trigger. Membership is distinct from sharing files. Real email/OAuth, native installers and multi-device shared files are outside this UI check.

## Verified baseline
- Working repository: https://github.com/ruhulaminrevens/RAR-SmartDocs
- Existing default branch: main; initial README was present.
- Repository visibility: PUBLIC when checked. Do not commit actual documents, private paths, account IDs, cloud root identifiers, secrets or real identity data.
- Central Project OS README advertises v3.2.0; actual published compatible tag must be verified and pinned during S000. No integration performed.
- Documentation prepared on docs/master-blueprint. Use git/PR to check actual head and merge status rather than this static page.
- User requested Windows/Android file scanning, WhatsApp import, content-aware filing, cloud storage, personal/company users, search and security; architecture described in master blueprint.

## State matrix
| Area | Status | Evidence |
|---|---|---|
| Master blueprint | Documentation prepared | docs/MASTER_DEVELOPMENT_BLUEPRINT.md |
| Agent instructions | Documentation prepared | AGENTS.md, CLAUDE.md |
| OS adoption | Preview done; apply waits for owner | docs/adr/0002-project-os-adoption.md (pinned v3.2.0 `ca35a832d2ff`) |
| Stack decision | Proposed | docs/adr/0001-stack-and-platforms.md |
| Toolchain / scaffold | Minimal monorepo + CI | package.json, pnpm-workspace.yaml, .github/workflows/ci.yml |
| Workspaces, seats, roles, invitations (S300/S310 part) | Implemented, tested on PostgreSQL 16 | supabase/migrations, docs/qa/phase-01-evidence.md |
| Windows scanner | NOT_STARTED | S100 series |
| OCR/classification | Browser version done (see web vault row); desktop/Android adapters not started | S200 series |
| Entities/categories/grants, documents, API | NOT_STARTED | S300 continuation, S320, S330 |
| Cloud storage | Drive adapter written (browser); OneDrive manual backup in review | S400 series |
| Android/WhatsApp | NOT_STARTED | S500 series |
| Web app shell (Flutter) | Command center, Review, Vault, Sources & storage; demo data kept as a "Demo" switch | apps/smartdocs_flutter, docs/adr/0004-web-app-shell.md |
| Web vault, local-first (S200–S220 web part) | Real intake (files, folder, drag-drop), SHA-256 dedupe, pdf.js text, tesseract.js OCR (ben+eng), rule classifier, auto-file ≥ 85 %, Review approve/change/reject, ZIP export; unit + widget tests | docs/adr/0005-local-first-web-vault.md |
| Google Drive (S410–S420 web part) | Code + tests with a mock; live use waits for owner's OAuth Client ID | lib/platform/bridge_web.dart, web/smartdocs_bridge.js |
| Preview hosting | GitHub Pages at files.freebangla.com (owner DNS CNAME) | .github/workflows/pages.yml |
| Pilot/release/production | NOT_STARTED | S700 series |

Phase 01 (2026-12-20, branch feat/phase-01-foundation): first SQL migration and shared contracts exist and pass local tests. No migration has been applied to a real Supabase project. No native scan, cloud upload, live API, installer, APK or deployment has been performed. Diagrams and schema are conceptual pending implementation review; do not report as runtime PASS.

## 20 Dec 2026 — sign-in and members (ADR 0006)
| Item | State |
|---|---|
| Supabase project `rar-smartdocs` (ap-south-1), owner-approved | Created, both migrations applied, advisor shows only the intended RPC notices |
| Email-link sign-in, Members (invite / role / remove / leave), Audit log screens | Built, 53 Flutter tests + 43 DB checks pass |
| Owner dashboard steps: Site URL + redirect, custom SMTP | Waiting on owner |

## Web 0.2.0 preview candidate

The current web client extends the Flutter preview on feat/web-app-shell (baseline 92a2357). See [release scope](releases/web-v0.2.0.md). Browser vault data is local, independent from the Supabase team directory. No hosted database changes in this update. The current public configuration includes a Google OAuth client ID and Supabase public settings. Their presence does not demonstrate live account access.

CI on 1e1435d passed 73 Flutter tests, the web build and the contracts/database job. Check [PR 4](https://github.com/ruhulaminrevens/RAR-SmartDocs/pull/4) for subsequent browser checks, disconnect coverage and final status. Live OAuth, mail delivery, native packages and medical/legal document accuracy remain unverified. Check GitHub Releases and Pages for publication status.

## Earlier foundation checkpoint
Phase 01 merged (PR #1, #2). Web app shell in progress on feat/web-app-shell; mobile apps later by owner decision. Owner decisions open: Project OS adopt apply (ADR 0002), Flutter web vs React (ADR-012), Apple Developer Program for iOS/macOS distribution (ADR-011), which Supabase project to use for the first real migration.

Next safe task after approval: S300 continuation (entities, categories, access grants seeded from packages/contracts/templates), then S100 local domain + SQLite.

## Handover template
- Actual baseline branch + SHA:
- Task ID / status:
- Files changed:
- Acceptance criteria and true command results:
- Risks / NOT_RUN / blockers:
- Owner approvals required:
- PR / remote SHA:
- Next safe task:
