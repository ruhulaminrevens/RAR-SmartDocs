# ADR 0003 — Phase 01 data foundation (S300/S310)

- Status: **Accepted for review** (implemented on `feat/phase-01-foundation`)
- Date: 2026-12-20
- Blueprint: §1.1, §5.2, §5.3, §6

## Decision
- Tables: `workspaces`, `workspace_members`, `invitations`, `audit_events` (`supabase/migrations/20261220000100_foundation_workspaces.sql`).
- Seat limit is a generated column (personal 3, company 10) and is enforced by a `BEFORE INSERT/UPDATE` trigger that locks the workspace row, so two people accepting the last seat at the same moment cannot both get in.
- Clients have `SELECT` only, filtered by RLS. All writes go through `SECURITY DEFINER` RPCs with `search_path = ''`: `create_workspace`, `create_invitation`, `accept_invitation`, `revoke_invitation`, `change_member_role`, `remove_member`.
- Invitations store only `sha256(token)`; the raw token is returned once. Acceptance requires the signed-in user's email to match the invitation.
- Role rules: owner invites any non-owner role; admin invites uploader/viewer only and cannot change admins or the owner; the owner cannot be removed; any non-owner may leave.
- Audit: owner/admin see all events of their workspace, uploaders see their own, viewers none.

## Not in this ADR
Owner transfer, suspended status flow, entities/categories/grants tables (S300 continuation), device registration, documents and jobs (S320).

## Tests
`supabase/tests/foundation.test.sql` (39 checks) and `scripts/db-concurrency-test.sh`; results in `docs/qa/phase-01-evidence.md`. Tests use a test-only Supabase shim (`supabase/tests/00_supabase_shim.sql`) on plain PostgreSQL. Applying to a real Supabase project has not been done.
