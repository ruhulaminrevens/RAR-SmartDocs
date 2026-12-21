# 0010 · Smart folders and scan workspace

21 December 2026 · based on b0d9258 · Flutter web

[Project OS design guide](https://github.com/ruhulaminrevens/RAR-AI-Project-OS/blob/5edeb7f03c13b749da3ca65b846a42f94eb623db/template/.rar-ai/DESIGN_GUIDE.md) used for design review only. No changes to the framework, no sync or new runtime dependencies.

## Decision

The previous home page gave equal weight to instructions and primary work. The first action now depends on state. Import when empty, review when pending, check storage when a filed copy lacks verification, otherwise browse. The scanner is illustrative. Actual operations still use the busy indicator. Never infer Drive verification or OCR progress from an animation.

Smart folders group the first path segment of existing category keys. Year subfolders count once. Travel groups passport, visa, tickets and travel. Personal highlights Identity and Records. Business prioritises Licences and Business. All categories remain available in the Vault. Export uses the active result filter. A folder does not set a category on import, copy a file, change permissions or cross a workspace boundary.

## Design evidence

- CRAFT-01/02 · P06 blue primary and navy scanning surface, light and dark page tokens, aligned keyboard hint, active destination and coloured folder icons. Desktop keeps its scrollable left rail. Small screens get thumb navigation plus a closable drawer.
- CRAFT-03/04 · Active repository supplies counts and actions. Pending, filed and PDF searches can be combined with text. An empty folder explains how it fills. Demo remains labelled.
- CRAFT-05 · Short ease-out sweep on pointer entry with a static reduced-motion state. Standard controls, selected semantics and text labels. Hide the phone dock with the keyboard or on short screens.
- CRAFT-06 · Run the repo CI for Flutter layout tests, build and Chrome startup/import at 360 and 1440. Check the deployed home and folder view separately. No benchmark or assistive-device certification claimed.
- CRAFT-07 · Original vector artwork drawn locally. No third-party code, fonts or remote illustrations added.

Rollback by reverting the UI commit. No dataset conversion or database migration.
