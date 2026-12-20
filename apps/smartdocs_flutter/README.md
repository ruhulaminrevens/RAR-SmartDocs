# SmartDocs web app (Flutter)

Web first. Android, iOS, Windows and macOS builds come later from the same code (owner decision, 20 Dec 2026).

## Screens
- **Command center**: intake pipeline (capture → OCR → classify → review → verify), KPIs, live intake list, vault health, renewals.
- **Review queue**: document preview with detected fields, per-field AI confidence, destination folder and new file name, approve / change / reject.
- **Vault**: Drive folder tree, document cards or list, selected document details and history.

Data comes from `SampleRepository` (clearly marked sample data). A Supabase-backed `DocumentRepository` replaces it once the Supabase project is chosen.

## Design
Follows RAR AI Project OS `DESIGN_GUIDE.md`: Deep Navy base (P07) with Electric Purple / Signal Cyan accents (P02), status always shown with words, 44 px touch targets, reduced-motion support (MOTION-11 hover lift, MOTION-12 reduced motion). Fonts are bundled (OFL, see `assets/fonts/licenses`).

## Run
```bash
cd apps/smartdocs_flutter
flutter pub get
flutter test
flutter run -d chrome
flutter build web --release --no-web-resources-cdn
```
CI (`.github/workflows/ci.yml`, job `web-app`) runs analyze, tests and the web build, and uploads the built site as the `smartdocs-web` artifact.
