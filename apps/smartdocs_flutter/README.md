# SmartDocs web app (Flutter)

Web first. Android, iOS, Windows and macOS builds come later from the same code (owner decision, 20 Dec 2026).

## Screens
- **Command center**: intake pipeline (capture → OCR → classify → review → verify), KPIs, live intake list, vault health, renewals.
- **Review queue**: document preview with detected fields, per-field AI confidence, destination folder and new file name, approve / change / reject.
- **Vault**: folder tree, document cards or list, download, open in Drive, remove, ZIP export.
- **Sources & storage**: add files, scan a folder, WhatsApp guidance, Google Drive connect, workspace name and type (company or personal).

**My vault** works on the user's real files, all in the browser (ADR 0005): files, folders and drag-drop in; SHA-256 duplicate check; PDF text (pdf.js) and Bangla + English OCR (tesseract.js), both vendored in `web/vendor`; rule classifier (`lib/domain`); originals in IndexedDB; Google Drive upload with md5 verification once `config/public.json` has a Client ID. **Demo** shows `SampleRepository` (synthetic, labelled).

## Design
Follows RAR AI Project OS `DESIGN_GUIDE.md`: Deep Navy base (P07) with Electric Purple / Signal Cyan accents (P02), status always shown with words, 44 px touch targets, reduced-motion support (MOTION-11 hover lift, MOTION-12 reduced motion). Fonts are bundled (OFL, see `assets/fonts/licenses`).

## Run
```bash
cd apps/smartdocs_flutter
flutter pub get
flutter test
flutter run -d chrome
flutter build web --release --no-web-resources-cdn --dart-define-from-file=config/public.json
```
CI (`.github/workflows/ci.yml`, job `web-app`) runs analyze, tests and the web build, and uploads the built site as the `smartdocs-web` artifact.
