# ADR 0002 — RAR AI Project OS adoption (S000)

- Status: **Preview done, apply waits for owner approval**
- Date: 2026-12-20

## Evidence
- Central repository: `ruhulaminrevens/RAR-AI-Project-OS`
- Newest tag: `v3.2.0` → commit `ca35a832d2ff3c26527bd423c862f6f02af57113` (`VERSION` file reads `3.2.0`). README marks v3.1.0 as its rollback target.
- Command (run from outside both repositories, framework checked out at the tag):
  `python3 rar.py --root <RAR-SmartDocs checkout> adopt --profile supabase-pwa --risk high`
- Result: preview only, nothing written.
  - 41 template files would be added (`.rar-ai/*`, `GEMINI.md`, `.agents/skills/*`, `.claude/skills/*`, `.rar-ai/tasks/README.md`).
  - `managed_conflicts`: `AGENTS.md`, `CLAUDE.md`. `adopt --apply` writes missing files only and leaves these two untouched; they must be merged by hand.
  - The `flutter` profile gives the same file list and conflicts.

## Decision
Pin **v3.2.0 (`ca35a832d2ff`)** as the framework baseline. Profile `supabase-pwa` with risk `high` (personal and company identity documents).

`adopt --apply` is not run yet, because this repository's AGENTS.md requires owner approval before apply. The skill set also brings marketing roles (SEO, copywriter, conversion) that this product does not need; owner may prefer to keep them for consistency across projects.

## Next
After owner approval: run `adopt --apply` on a task branch, merge AGENTS.md/CLAUDE.md conflicts by hand, then `doctor` and `scan`, and commit as one reviewable change.
