# ADR 0017 — In-app assistant that answers on the device

- **Date**: 2026-12-26
- **Status**: Proposed (owner's pick 2026-12-26: "SmartDocs-এ নতুন bot")
- **Scope**: web and native app shell; `lib/domain/assistant.dart`, `lib/ui/widgets/assistant_panel.dart`.

## Context
The owner wants every app's bot to know its own system and answer correctly while keeping privacy, as a child of his RAR-AI assistant (RAR-AI repo, ADR17 and ADR18). SmartDocs had no bot, only a Members card that opens the RAR-AI chat in a new tab. Its documents include identity, health and bank papers.

## Decision
1. A rules-based assistant answers from the open vault's own lists through `DocumentRepository`: documents and the review queue (name, category in English and Bangla, company, folder, expiry, read text), renewals, the review count and cloud copy counts. It finds documents by name, category or read text; says where they are filed and when they expire; lists what expires within 60 days; counts documents; reports the review queue and cloud copies; and follows "it / এটা" to the documents just shown. Bangla, English and romanized Bangla; both Unicode spellings of য়, ড় and ঢ় are treated as one.
2. Nothing leaves the device: no network call, no AI, no storage. The chat lives only while the window is open. Read text is used to find a document and never shown in an answer.
3. A small ✨ button sits at the bottom right of the shell (above the phone dock, and above the update banner when it shows). Opening a document from an answer goes through the same path as search.
4. Asking RAR-AI is left for later. It would need a SmartDocs server door like the Finance Suite's `rar-ai-ask` (owner's deploy and approval), and would send only how-to questions with no document data.

## Consequences
- Answers are as good as the vault's metadata: a document with no expiry date has none to tell.
- Rollback: remove the button from `lib/ui/shell.dart` and the two files. No storage or schema change.
