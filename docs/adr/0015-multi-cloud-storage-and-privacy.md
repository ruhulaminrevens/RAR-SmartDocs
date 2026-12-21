# ADR 0015 — Multi-Cloud Storage Manager, Encrypted Backups & Team OCR Privacy

Date: 2026-12-21  
Status: Proposed (implemented on `feat/multi-cloud-storage-manager`, pending owner review & live OAuth smoke test)

## Context
RAR SmartDocs keeps document originals in each user's own device and cloud storage so server storage stays minimal and privacy-first. After PR #11 added manual OneDrive/Google Drive snapshot backups, three gaps remained:
1. **Team Vault OCR privacy**: Team vaults synced up to 4,000 characters of OCR text to Supabase even for sensitive categories (`NID`, `Passport`, `Bank`, `Medical`, `Deed`, `Visa`, `Birth/Marriage`).
2. **OneDrive individual file organization & dual-cloud sync**: OneDrive only accepted `.smartdocs` vault snapshots; users could not choose Primary Storage + Secondary Backup cloud with automatic category/year folder organization and checksum verification.
3. **Backup encryption & Google Drive in-app restore**: Snapshots were unencrypted, and Google Drive restore required manually downloading `.smartdocs` files.

## Decision
1. **Team Vault OCR Privacy (no DB schema migration required)**
   - Introduce per-vault `OcrSyncPolicy` (`nonSensitiveOnly` default, `none`, `all`) and per-document `ocrPrivate` toggle.
   - Default `nonSensitiveOnly` withholds `ocr_text` (`''`) for all `restricted: true` categories during `syncTeam()` while preserving local OCR text on the scanning device for local search.
   - Toggling a document or vault policy changes `_hashOf(d)`, scrubbing previously synced `ocr_text` on Supabase on the next sync.

2. **OneDrive Individual File Organization & Dual-Cloud Sync (no OAuth scope expansion)**
   - Reuse the existing least-scope Microsoft Graph `Files.ReadWrite.AppFolder` PKCE flow (`Apps/RAR SmartDocs/<Workspace>/<Category>/[Year]/<FileName>`).
   - Support simple PUT (≤ 4 MiB) and Graph chunked upload sessions (> 4 MiB, up to 128 MiB) with SHA-256 verification (via Graph `file.hashes.sha256Hash` or verified readback).
   - Per-vault `primaryStorage`, `secondaryStorage`, `autoSync`, and `syncAllClouds()` (provider migration) isolated per workspace.

3. **Client-Side Encrypted Backups (`SDEC` v1) & Google Drive In-App Restore**
   - Binary envelope `SDEC` v1 (`37`-byte header: `"SDEC"`, version `1`, uint32 BE iterations, 16-byte salt, 12-byte IV) authenticated as AAD.
   - Production web uses browser-native Web Crypto API: `PBKDF2-HMAC-SHA256` (310,000 iterations) + `AES-256-GCM` (128-bit tag). Passphrases (min 8 chars) are never persisted.
   - Backward-compatible restore supports `.smartdocs`, `.smartdocs.enc`, and `.json` from this device, OneDrive, and **Google Drive in-app version picker** (with MD5 check).
   - Add browser storage quota display (`navigator.storage.estimate()`) and backup schedule reminder (`manual`, `daily`, `weekly`, `monthly`).

## Security & Privacy Boundaries
- Zero OAuth scope expansion (`drive.file` and `Files.ReadWrite.AppFolder` unchanged).
- No secrets, passphrases, or real documents persisted or committed.
- Restored documents always strip imported `cloud*` / `oneDrive*` metadata and disconnect active cloud sessions until user review.

## Rollback
Revert the PR commit(s) on `main`. Legacy localStorage entries, Supabase `public.documents` rows, and existing unencrypted `.smartdocs` backups remain fully compatible.
