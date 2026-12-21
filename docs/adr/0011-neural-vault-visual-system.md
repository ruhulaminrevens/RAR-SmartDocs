# ADR 0011 — "Neural vault" visual system

Date: 2026-12-21 · Status: proposed (owner review)

## Context
The owner rated the live web app 60/100: "basic, old school, no modern touch, no futuristic or smart vibe", and pointed to the RAR AI Project OS design guide.

## Decision
Keep every screen, flow and test; change the visual layer only.

- Palette: RAR guide pair P02, Electric Purple `#6D35FF` and Signal Cyan `#5DD8FF`, on a deep-space surface `#05070F`. Light theme keeps the same accents on `#F4F5FD`.
- Dark is the default theme. System default and Light stay in Settings → Appearance.
- App-wide aurora backdrop (two soft light fields and a faint grid that fades by 60 % height). Static: one paint, nothing moves.
- Glass panels: translucent fill, gradient hairline edge, soft depth shadow; highlighted panels glow.
- Primary buttons use a violet-to-blue gradient that keeps white text above 4.5:1 across its width.
- Headline figures (KPIs) use a readable gradient; status chips have a glowing dot plus words, never colour alone.
- Sidebar and phone dock show the active item with a gradient pill and a cyan signal dot.
- Search reads as a smart command bar (sparkle icon, Ctrl K).
- Buttons now use Inter explicitly; before, OutlinedButton fell back to the platform font.

## Checks
- Text colours measured against both panel and background: dark 6.4–18.4:1, light 5.6–18.0:1.
- All existing widget tests pass, including 360/390/800/1024 layout checks and reduced motion.

## Rollback
Revert this commit; no data, storage or database change.

## Motion (Dec 2026)

- One easing curve for the whole app, `kGlide` (fast start, long soft landing).
- Mouse-wheel notches glide to their target instead of jumping (`SmoothWheel`); trackpads and touch keep their native feel, with elastic overscroll everywhere (`AppScrollBehavior`).
- Changing screens fades the new screen in with a slight lift; the old screen leaves at once, so two screens never take taps together.
- Page sections fade up one after another on first show (`Reveal`); folder cards lift on hover (`HoverLift`).
- Reduced motion turns all of this off.
