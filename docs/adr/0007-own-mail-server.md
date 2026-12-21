# ADR 0007 — Owner's own mail server for sign-in and invite email

- Status: **Accepted**. Owner asked on 20 Dec 2026 to "turn on an SMTP configuration system in the app".
- Builds on: ADR 0006.

## Why
Supabase's built-in mailer sends about two messages an hour and only to the project team's own addresses, so invited members never get a link.

## Decision
- **Settings in the app.** Sources & storage → Email server (SMTP): server, port, username, password, "From" address and name, plus Save and "Test email". Shown only to platform admins (`app_private.platform_admins`, added by SQL by whoever runs the Supabase project).
- **Storage.** `app_private.mail_settings` (one row). The password is stored with `vault.create_secret`; only `public.mail_config_for_service()`, executable by the service role alone, returns it. `get_mail_settings()` never returns it.
- **Sending.** Edge Function `supabase/functions/mail` (verify_jwt off; it checks callers itself):
  - `signin` (no session): makes a magic link with the Auth admin API and mails it. The link points to the site as `?signin=<token_hash>&type=…`; the app exchanges it at `/auth/v1/verify`, so mail scanners that open links cannot use up the token.
  - `invite` (signed in): only for a pending invitation the caller manages (`invitation_for_mail`), and only to the invited address.
  - `test` (platform admin): sends to the admin's own address and returns the server's error text.
- **Limits.** `mail_rate_check`: one message a minute and six an hour per address, 300 an hour in total. Edge Functions cannot reach ports 25 or 587, so only 465 (SSL) and 2525 are accepted.
- **Fallback.** With no server set, the app uses Supabase's built-in mailer as before.

## Evidence
`supabase/tests/foundation.test.sql` (61 checks, incl. 18 for mail), `test/cloud_account_test.dart` (22), `test/app_test.dart` (Setup form).
