# 0008 · Active vault, account and team

21 December 2026 · Web preview

## Decision

The header names the active device vault. A signed-in account suppresses Demo, including after a magic link opens in another tab. Profile data and documents remain browser-local. The guest vault is still available on sign-out. Separate browser profiles are recommended on shared devices.

Personal is free. A business vault contains the personal categories plus compliance documents. Trade license, BIN and registration detection can open a separate local business vault. Check OCR names. Team setup is explicit and does not publish local copies. Both workspace kinds have a hard limit of ten active members including the owner.

## Mobile design

Show the current vault with a single edit action. Creation and renaming are separate dialogs. Never preselect Business on a page showing a personal vault. On narrow layouts use one section picker, allow full-length labels to wrap, and leave room for 48 logical pixel controls. Keep UI copy concise in Bangla and English. Show costs and sharing scope where users make the decision.

Design references supplied by owner: [writing](https://github.com/petergyang/no-ai-slop) and [mobile layout and accessibility](https://github.com/miqdadbadjuber/anti-slop). No third-party code or global skills installed.

## Checks

Run Flutter widget tests for sign-in, cross-tab logout, header height, theme selection, backup, app links, creation, switching and renaming. Use the compiled web smoke test for initial render and batch selection. Keep unencrypted backup files private. Do not use private documents for QA.
