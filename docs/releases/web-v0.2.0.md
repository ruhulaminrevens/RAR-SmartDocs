# RAR SmartDocs Web 0.2.0 · Preview

[Open the web app](https://files.freebangla.com/)

- Search Vault and waiting reviews with Ctrl/Cmd + K. Match filenames, categories, Bengali digits or stored text. Press Enter for the first result.
- Import only selected files from a folder or drop. Each batch accepts up to 100 files and 128 MiB, with a 50 MiB individual limit. Files over the limit stay outside the batch. OCR fallback covers the first two scanned PDF pages, with text extraction for up to five pages.
- Correct category, year and expiry in Review → Edit details. Recover a rejected file by importing it again.
- Filter by type and verification state, sort by name or expiry, and export every matching result across pages as a ZIP.
- Sources & storage groups import, backup, workspace and mail options. The local browser vault is independent from team membership. Signing out does not clear it. Use separate browser profiles on shared devices.

## Scope
Web preview only. No Windows installer or Android package. Drive and email require authorized accounts and provider configuration. Live account flows and real document accuracy are outside automated test coverage. Browser storage has finite capacity. Keep originals and export regular backups. Drive connection syncs filed items including later approvals during this session. Review detected expiry dates before relying on them.

The archive contains static hosting files built for a root URL. Host over HTTPS on an authorized origin. Opening index.html via file:// is unsupported. No database or mail server changes in this release.
