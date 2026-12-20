# ADR 0004 — Web app first, Flutter, premium dark design

- Status: **Accepted** by owner on 20 Dec 2026 ("Build web app"; mobile "pore build korun")
- Blueprint: ADR-001, ADR-012

## Decision
- Build the browser app first with Flutter (confirms ADR-012: one Flutter codebase; Android, iOS, Windows and macOS later).
- Visual direction from RAR AI Project OS v3.2.0 `DESIGN_GUIDE.md`: P07 Deep Navy base, P02 Electric Purple / Signal Cyan accents, Space Grotesk headings, Inter body, Noto Sans Bengali for Bangla, JetBrains Mono for file names and hashes. Owner asked for "modern, futuristic, professional, premium".
- Fonts bundled as assets (OFL) so Bangla renders without a font CDN.
- `DocumentRepository` interface with `SampleRepository`; screens never call Supabase directly. Supabase implementation waits for the owner's Supabase project choice.
- Not yet: sign-in screen, real uploads, device scanner, storage connection, routing by URL.

## Craft record (RAR DESIGN_GUIDE §7)
| Check | Result | Evidence |
|---|---|---|
| CRAFT-01 Direction | PASS (owner review pending) | Design preview canvas + this ADR |
| CRAFT-02 Visual system | PASS | `lib/theme/tokens.dart`, `app_theme.dart` |
| CRAFT-03 Functional integrity | PARTIAL | Approve flow, selection, view toggle work; other actions show "পরের ধাপে আসছে" |
| CRAFT-04 Copy | PASS | Sample data labelled on screen |
| CRAFT-05 Accessibility & motion | PARTIAL | Status words + colour, tooltips on icon buttons, semantics on rings; reduced-motion test in `test/app_test.dart`; no screen-reader run yet |
| CRAFT-06 Browser & performance | NOT_RUN locally | CI web build; real-browser check pending |
| CRAFT-07 Provenance | PASS | Fonts' sources and licenses in `assets/fonts/licenses` |
