# ADR 0012 · Camera scan, share target, offline start, reminders and Trash

Date: 21 December 2026 · Status: accepted (owner asked to complete the remaining web features)

## Decision

The web app gains five things that a browser can do well today:

1. **Camera scan.** Photograph one or more pages (or pick photos), turn or drop pages, optional "document look" (greyscale + contrast). Pages become one PDF in Dart (`lib/domain/scan_pdf.dart`, JPEG pages embedded as DCTDecode, A4 width). The PDF then goes through the normal intake: hash, OCR, classify, review.
2. **Share target.** `manifest.json` declares a `share_target`. Once the app is installed on Android (Chrome), "Share → SmartDocs" from WhatsApp, Files or Gallery posts the files to `/share`; `web/sw.js` keeps them in a cache and opens `/?share=…`; the bridge hands them to the vault like a drop. This meets owner requirement R1 for personal WhatsApp without reading chats.
3. **Offline start.** `web/sw.js` fetches every same-site file from the network first and keeps the last copy for offline use, one copy per path, so a release always shows up. Flutter's own service worker is not registered (`web/flutter_bootstrap.js`), because it would replace ours.
4. **Expiry reminders.** "Add reminders to calendar" (Renewals) and "Reminder" (a document) download an `.ics` file: an all-day event on the expiry date with alerts 30 and 7 days before. Works with Google Calendar, Outlook and phone calendars, with no server and no new permission.
5. **Trash.** Remove now moves a document to Trash for 30 days, with Restore and Delete forever. Originals stay until the item leaves Trash.

## Not in this step (and why)

- Native Android / iOS / Windows / macOS apps and full-drive scans: owner decision to do web first; iOS and macOS need the Apple Developer Program (ADR-011).
- OneDrive: needs an Azure app registration owned by the owner.
- Automatic WhatsApp import: only through WhatsApp Business Platform with a verified business number (Meta approval).
- Team-shared documents across devices: needs the document schema and API (S320/S330); originals stay on each device until then.

## Checks

Unit tests for the PDF writer, calendar file, scan intake, Trash and reminders; browser smoke test covers the scan dialog (pick, turn, JPEG) and the service worker share path at 360 and 1440 px.
