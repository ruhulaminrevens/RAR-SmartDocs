# Public build configuration

`public.json` is passed to every build with `--dart-define-from-file`.
Only values that end up visible in the browser belong here.

- `DRIVE_CLIENT_ID`: Google OAuth 2.0 Client ID (type "Web application")
  from the owner's Google Cloud project, with `https://files.freebangla.com`
  as an authorised JavaScript origin. A Client ID is not a secret: Google
  shows it to every visitor of the sign-in popup. Never put a client
  secret, API key with billing, or token here.
