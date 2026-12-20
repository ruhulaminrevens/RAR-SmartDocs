# Phase 01 evidence — 2026-12-20

Branch `feat/phase-01-foundation` (stacked on `docs/master-blueprint`). Environment: Linux container, Node 22.24.0, PostgreSQL 16.16 (local throwaway cluster), psql 16.16. Synthetic users only.

| Check | Command | Result |
|---|---|---|
| Contract tests (policy ↔ migration, templates, path segments) | `node --test packages/contracts/test/*.test.mjs` | **PASS** 9/9 |
| Migration applies on clean DB | `bash scripts/db-test.sh` | **PASS** |
| Seat limit, roles, invitations, RLS isolation, audit scope | same (`supabase/tests/foundation.test.sql`) | **PASS** 39/39 |
| Two users accept the last seat at the same moment | `bash scripts/db-concurrency-test.sh` | **PASS** (second accept blocked on the workspace lock, then refused `seat_limit_reached`; 3 active) |
| Tests catch a broken seat check | changed `>=` to `>` in the trigger temporarily | 6 tests **FAIL** as expected, change reverted |
| Secret scan (RAR AI Project OS v3.2.0) | `rar.py --root . scan` | **REVIEWED**: 4 filename-only flags (`.env.example` placeholders, 3 SQL files that mention tokens/auth); no secret values |
| GitHub Actions CI | `.github/workflows/ci.yml` | runs on the draft PR; see PR checks |
| Apply on a real Supabase project | — | **NOT_RUN** (needs owner's project; shim used instead) |
| Supabase Auth sign-in (email/Google/Microsoft) | — | **NOT_RUN** (configured with the first client shell) |
| Flutter / Dart | — | **NOT_RUN** (SDK not installed in this phase) |
| RAR AI Project OS adopt apply | — | **BLOCKED** on owner approval (ADR 0002) |
