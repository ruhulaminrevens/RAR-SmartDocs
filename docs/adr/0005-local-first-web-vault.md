# ADR 0005 — Local-first web vault (first working version)

- Status: **Accepted** for the web preview. Owner asked on 20 Dec 2026 to "complete development".
- Builds on: ADR 0004 (web app shell), blueprint §4.2–§4.5, S200–S220, S400–S420.

## Decision
The web app works on the user's real files before sign-in and the server exist:

| Part | How | Where it runs |
|---|---|---|
| Intake | File picker, folder picker (`webkitdirectory`), drag-and-drop of files or folders. Images and PDFs only, 50 MB cap per file. | Browser |
| Duplicate check | SHA-256 of the bytes is the document id; same bytes are skipped and counted. | Browser |
| Text | PDF text layer via pdf.js; OCR for images via tesseract.js with `ben` + `eng`. Both vendored under `web/vendor` (see its README), no third-party CDN. | Browser |
| Classification | Rule engine `lib/domain/classifier.dart`: keywords from the contract templates in file name and text, Bangla digits and nukta letters normalised, year and expiry date extraction. ≥ 85 % confidence files itself; NID/medical and unclear files go to Review. | Browser |
| Vault | Document list in `localStorage`, originals in IndexedDB. Folder tree `RAR SmartDocs / <workspace> / <category> / <year>`. ZIP export with the same tree. | Browser |
| Cloud | Google Drive with Google Identity Services, scope `drive.file` (app sees only what it creates). Multipart upload, then Drive's `md5Checksum` must equal the local md5 or the file is marked failed. Needs the owner's OAuth Client ID in `config/public.json`. | Browser → Google |

Nothing goes to an app server. The original file on the user's disk is never changed.

## Consequences
- Clearing browser data clears the local vault; the UI says so and offers ZIP export and Drive.
- Single user per browser until sign-in (S310) is wired to Supabase; seat limits stay enforced in the database migration already tested.
- OCR quality depends on the scan; low-confidence results go to Review, never auto-filed.
- Personal WhatsApp: import is through saved files (WhatsApp Desktop/Web download folder). Automatic import of every message needs WhatsApp Business Cloud API (ADR-010).

## Evidence
`test/classifier_test.dart`, `test/local_vault_test.dart`, `test/app_test.dart` (41 tests), CI web build, live check on the preview domain.
