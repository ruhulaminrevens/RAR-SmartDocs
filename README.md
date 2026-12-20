# RAR SmartDocs

Universal Company & Personal Document Management Platform

**Current state: Architecture / initialization — no application build or live integration yet.**

RAR SmartDocs will help individuals and small organizations discover approved files on Windows, macOS, Android and iOS (within each platform's file-access limits), use it from any browser, categorize PDF/images using Bengali-English OCR and rules, review uncertain classifications, and securely store verified copies in user-owned Google Drive, OneDrive or another approved provider. Originals are preserved by default.

| Start here | Purpose |
|---|---|
| [Master Development Blueprint](docs/MASTER_DEVELOPMENT_BLUEPRINT.md) | Complete requirements, architecture, Mermaid diagrams, database design, UI/UX, workflow, phased tasks, QA and release gates |
| [CLAUDE.md](CLAUDE.md) | Claude Code startup and assignment |
| [AGENTS.md](AGENTS.md) | Engineering, safety, privacy and task protocol |
| [Project State](docs/PROJECT_STATE.md) | Current verified checkpoint, blockers and next task |
| [RAR AI Project OS](https://github.com/ruhulaminrevens/RAR-AI-Project-OS) | Central engineering framework; adoption pending S000 |

## Planned sequence
1. Verify framework and engineering foundation.
2. Windows read-only scanner, local indexing, OCR, rule-based filing and review.
3. Multi-tenant authorization, metadata and verified Google Drive upload.
4. Additional cloud provider, Android and iOS apps (scanner/share/camera, WhatsApp share), macOS scanner, and optional authorized WhatsApp Business API.
5. Web dashboard, security, backups, measurements, private pilot and signed release evidence.

## Start with Claude
Give Claude this repo, central Project OS link, and explicit task **S000**. It must read project instructions and blueprint, verify branch and published compatible framework revision, preview adoption, and record a scoped checkpoint. No production deployment or automatic main merge.

**Privacy:** Public repository: synthetic fixtures only. Never commit private document content, local paths, Drive account/root IDs, access tokens or personal identity data. Actual selected folders and storage credentials belong to private runtime configuration.
