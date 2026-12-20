# ADR 0006 — Sign-in, members and audit log on Supabase

- Status: **Accepted**. Owner approved a new free Supabase project on 20 Dec 2026.
- Builds on: ADR 0003 (Phase 01 data foundation), ADR 0005 (local-first web vault), blueprint S300/S310.

## Decision
- A separate Supabase project `rar-smartdocs` (region ap-south-1) holds only accounts, workspaces, members, invitations and the audit log. It shares nothing with the owner's other projects.
- Migrations `20261220000100_foundation_workspaces.sql` and `20261220000200_member_directory.sql` are applied to it as they are in this repo. `list_members()` lets members of one workspace see each other's sign-in email and role, and nobody else.
- Sign-in is password-less: Supabase Auth emails a link that returns to the page (`redirect_to` = the page address). The app reads the session from the link, removes it from the address bar and keeps it in browser storage, renewing it with the refresh token.
- Invitations: an owner or admin makes an invite for one email and role. The database returns a one-time token (only its SHA-256 is stored); the app shows the link `…/?invite=<token>` once, with Copy and "send on WhatsApp". The invitee opens it, signs in with that email, and the app calls `accept_invitation`. Seat limits (company 10, personal 3) and role rules are enforced in the database.
- The app talks to Supabase over HTTPS with the publishable key (`config/public.json`). All writes go through the SECURITY DEFINER functions from ADR 0003; tables are read-only to clients under RLS.
- Documents stay where ADR 0005 put them (each browser, then the owner's Drive). Sharing files between members is a later step.

## Owner setup (dashboard, one time)
1. Authentication → URL Configuration: Site URL `https://files.freebangla.com`, Redirect URL `https://files.freebangla.com/**`.
2. Authentication → Emails → SMTP: a real mail server (for example a Hostinger mailbox). Supabase's built-in mailer only sends to the project team's own addresses, so invited members get no sign-in email without it.

## Evidence
`supabase/tests/foundation.test.sql` (43 checks incl. the directory), `test/cloud_account_test.dart` (11), `test/app_test.dart` (members flow and layout at three widths).
