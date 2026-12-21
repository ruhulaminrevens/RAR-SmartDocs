# ADR 0013 · Team vaults (shared document list)

Date: 21 December 2026 · Status: accepted (owner chose "Team sync বানান")

## Decision

Every cloud workspace the signed-in person belongs to appears as a **team vault** next to this device's own vaults. Members see the same document list on every device.

- **What is shared:** the document's details only: name, type, year, expiry, status, confidence, the text read from it (OCR, first 4,000 characters), and the Drive link if the person who added it keeps a Drive copy. Table `public.documents`, migration `20261221000200_team_documents.sql`.
- **What is not shared:** the file's bytes. They stay on the device that added the file and in that person's own Google Drive. Teammates open a file through its Drive link (Drive asks the owner for access when the file is not shared with them). Adding the same file on another device attaches it there too.
- **Roles (enforced in the database):** owner and admin do everything; uploader adds, reviews waiting documents and edits, trashes or deletes only what they added; viewer reads only. Clients have read-only table access; every write goes through `save_document` / `delete_document` (SECURITY DEFINER, checks `auth.uid()` and role). Delete for good requires Trash first.
- **Sync:** pull every row, take the server's version of anything not changed here since the last sync, then push local changes. A change the server refuses is undone on the next pull. Pull on open and every 45 seconds while a team vault is open; push 0.6 seconds after a change. Offline changes wait and go up later.
- A device's own vaults are never sent to the server.

## Not yet

- Sharing the Drive files themselves with members (needs a per-member Drive permission step).
- Automatic 30-day emptying of a team vault's Trash on the server (owners and admins delete for good by hand).
- Hiding restricted types (NID, passport) from viewers.

## Checks

22 database tests (RLS isolation, roles, Trash-before-delete, input checks, removed member loses access); 10 client tests with two simulated devices on one shared server (appear elsewhere, review, Trash and delete, viewer, refused change undone, offline, sign-out).
