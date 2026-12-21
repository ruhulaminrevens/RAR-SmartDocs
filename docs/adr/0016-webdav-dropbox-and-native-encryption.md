# ADR 0016 — WebDAV / Nextcloud, Dropbox & Native SDEC v1 Encryption

- **Date**: 2026-12-21
- **Status**: Proposed (PR #14)
- **Scope**: Multi-Cloud Storage Manager (`WebDAV / Nextcloud` & `Dropbox`) and Native (`Windows` / `Android`) Web-compatible encrypted backup support.

## Context
Users want to keep original documents in their own storage without vendor lock-in:
1. Self-hosted private clouds and office NAS servers (Nextcloud, Synology/QNAP WebDAV, ownCloud).
2. Alternative personal/business cloud storage (Dropbox) alongside Google Drive and Microsoft OneDrive.
3. Native desktop/mobile preview (`lib/native_main.dart`, merged via PR #10) previously lacked client-side backup encryption, preventing encrypted `.smartdocs.enc` backups created on Web from being opened on Native (or vice versa).

## Decision
1. **WebDAV / Nextcloud Adapter (`lib/cloud/storage_providers.dart`)**:
   - Enforces `https://` URLs (rejects embedded credentials and cloud metadata hosts `169.254.169.254` / `metadata.google.internal`).
   - Creates nested folders via `MKCOL` (`RAR SmartDocs/<Workspace>/<Category>/[Year]`), uploads via `PUT`, and verifies integrity by reading back the uploaded bytes (`GET`) and comparing `SHA-256` against the document's content digest.
   - Password / App Password stays in session memory only and is never written to `localStorage` or settings; only non-secret URL & username hints persist per vault.
2. **Dropbox Adapter (`lib/cloud/storage_providers.dart`)**:
   - Uses Dropbox API v2 (`users/get_current_account` + `files/upload`) with ASCII-safe `\uXXXX` escaping in `Dropbox-API-Arg` headers for Bengali/Unicode filenames and UTF-8 JSON response decoding.
   - Verifies every upload against Dropbox's official 4 MiB block-hash (`content_hash`) specification.
   - Access token stays in session memory only and is cleared on disconnect, restore, or HTTP 401.
3. **Pure-Dart SDEC v1 Cipher (`lib/domain/sdec_cipher.dart`) for Native & Tests**:
   - Implements FIPS-197 AES-256 + NIST SP 800-38D GCM (with 37-byte AAD-authenticated header) + RFC 2898 PBKDF2-HMAC-SHA256 (310,000 iterations default; 10,000 minimum enforced on both Web and Native) using only existing standard/Dart `crypto` dependencies (zero new packages).
   - Wired into `NativeVault.encryptBackup` and `NativeVault.decryptBackup` via `Isolate.run` so key derivation and encryption never block the UI thread.
   - Verified byte-for-byte identical against official NIST SP 800-38D Test Case 16, RFC 6070 PBKDF2-HMAC-SHA256 vectors, OpenSSL, and live Chromium Web Crypto (`window.smartdocsDecrypt`).

## Security & Privacy
- No raw passwords, access tokens, or passphrases are stored in settings, backups, or Supabase.
- Restoring a backup strips WebDAV/Dropbox remote links and clears active cloud sessions.
- No database migrations or OAuth scope expansions are introduced.

## Verification & NOT_RUN
- **Automated**: Unit tests (`storage_and_cipher_test.dart`, `native_test.dart`, `local_vault_test.dart`), `flutter analyze`, full web release build, and headless Chrome `browser_smoke.py` (including Native → Web SDEC v1 interop decryption).
- **NOT_RUN**: Live uploads against a user's personal Nextcloud/NAS or Dropbox account, and physical Windows/Android device installation QA.

## Rollback
Revert the PR #14 merge commit; existing Google Drive, OneDrive, local IndexedDB, and Web Crypto encrypted backups remain untouched.
