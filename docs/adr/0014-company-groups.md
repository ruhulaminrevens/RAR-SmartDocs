# ADR 0014 · Company groups (sister companies under one login)

Date: 21 December 2026 · Status: accepted (owner chose "Group সুবিধা বানান")

Owner's case: one office login runs about ten sister companies (Nabiad Chawkbazar, Nabiad Baroipara, NZ Corporation, …). Files must stay in free cloud storage (Google Drive), not in Supabase, and the database must stay small.

## Decision

A group is simply every company workspace the person belongs to. No new table.

1. **Many companies at once:** Members → Add team → one name per line creates one company workspace each (existing names are skipped). The person is owner of each.
2. **One invite, several companies:** the invite form lists the other companies the person manages; one invitation per company is made with the same email and role, and the invitee opens one link. `accept_my_invitations()` (migration `20261221000300_group_invitations.sql`) then accepts every other pending, unexpired invitation for that verified email; a full company is skipped and stays pending.
3. **Automatic company routing:** a document added to a company vault that names another of the person's companies in full (file name or read text) goes to that company's team vault. Longest name wins, two different companies named means it stays, and personal vaults never route to a company.
4. **All companies panel:** Command center shows one search box and the next 90 days' expiries across every company (RLS limits rows to the person's own companies). Tapping a result opens that company's vault.

## Storage

Supabase keeps only the document list and read text (about 5 KB per document; the free 500 MB database holds roughly 100,000 documents). Files go to the owner's Google Drive as `RAR SmartDocs / <Company> / <Type> / <Year>`. OneDrive waits on the owner's Microsoft app registration.

## Checks

5 database tests for group invitations; client tests for routing (sister company, two companies named, nested names, personal vault), group search and renewals, opening a company, many companies at once, multi-company invite and the accept-all link; a phone-width widget test of the panel.
