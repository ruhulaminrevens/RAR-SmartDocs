# ADR 0015 — Google Drive that stays connected

Status: accepted (2026-12-21)

## Context

The app reached Google Drive with Google Identity Services' token client: a
browser-only access token that lasts about an hour. After v0.3.10 the token
survives a reload, but the owner still had to connect Drive again every hour,
which he found tiresome.

## Decision

When the person is signed in to SmartDocs, Drive is linked once with the
authorization-code flow (GIS code client, popup, `redirect_uri=postmessage`,
scope `drive.file openid email`). The new `drive-token` Edge Function:

- `link`: exchanges the code with the app's OAuth client secret and keeps the
  refresh token in Supabase Vault (`app_private.drive_links`, one per user);
- `token`: returns a fresh hour-long access token from the refresh token;
- `unlink`: revokes at Google and deletes the Vault secret.

The browser only ever holds short-lived access tokens. The app asks for a new
one at start and five minutes before the old one ends, so Drive stays
connected for as long as Google keeps the grant. Signed-out use keeps the old
hour-long browser token, and so does a server without the client secret.

## Consequences

- The owner adds the Edge Function secret `GOOGLE_CLIENT_SECRET` (from the
  same OAuth client) in Supabase. Without it the function answers
  `not_configured` and the app falls back quietly.
- While the Google OAuth consent screen is in "Testing", Google ends refresh
  tokens after 7 days; publishing the app (drive.file is a non-sensitive
  scope) removes that limit.
- Disconnect in the app now also unlinks on the server.
