# ADR 0001 — Stack and platforms (S010)

- Status: **Proposed** (owner to confirm the two marked items)
- Date: 2026-12-20
- Blueprint: §2, §3, §12 (ADR-001, ADR-011, ADR-012, ADR-013)

## Context
Owner requirement R8 (blueprint §1.3): the app must run on Android, iPhone/iPad, Windows PC/laptop, MacBook and in a browser. One developer maintains it. The first pilot is Windows-first, then cloud, then mobile.

## Decision
| Layer | Choice | Pinned in this repo |
|---|---|---|
| Clients | Flutter (stable channel) for Android, iOS, Windows, macOS and Web — **owner to confirm** (ADR-012) | version pinned when `apps/smartdocs_flutter` is created (S100/S130); not installed in Phase 01 |
| Desktop scanner | Dart isolate core + thin native helpers (ADR-013) | S100+ |
| Database / auth | Supabase PostgreSQL + Supabase Auth (email, Google, Microsoft sign-in) | migrations target PostgreSQL 15+; tested on 16 |
| API | Fastify + TypeScript modular monolith | S330 |
| Shared contracts | `packages/contracts` JSON + dependency-free ESM helpers | Node ≥ 22.12, pnpm 10.28 |
| CI | GitHub Actions (free for this public repository) | `.github/workflows/ci.yml` |
| Engineering framework | RAR AI Project OS v3.2.0 | see ADR 0002 |

**Apple distribution — owner decision (ADR-011).** Development and CI builds for iOS/macOS can use GitHub's macOS runners at no cost on a public repository. Putting the app on iPhones through TestFlight/App Store, or shipping a notarized macOS installer, needs a paid Apple Developer Program membership. Without it, macOS builds run only after the user overrides Gatekeeper, and iOS builds install only on the developer's own device for a short period.

## Consequences
- One UI codebase; web is a Flutter web build (re-checked at the S600 accessibility/performance gate, React fallback documented in the blueprint).
- Platform file-access limits stay as written in blueprint §1.3 and §4.5; no whole-device scan on iOS or from a browser.
- No paid service is required for Phase 01.
