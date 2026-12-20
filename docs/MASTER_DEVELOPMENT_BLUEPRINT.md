# RAR SmartDocs — Master Development Blueprint

**Universal Company & Personal Document Management Platform**  
**Document status:** Architecture proposal / implementation baseline for owner review  
**Date:** 20 December 2026 · **Owner:** Ruhul Amin  
**Application repository:** [RAR-SmartDocs](https://github.com/ruhulaminrevens/RAR-SmartDocs)  
**Engineering framework:** [RAR AI Project OS](https://github.com/ruhulaminrevens/RAR-AI-Project-OS)

> এই document-টি project requirements, design, data model, workflows, task dependencies ও acceptance criteria-এর source of truth। এটি কোনো completed implementation, production deployment বা verified runtime নয়। Architecture-এর পরিবর্তন হলে ADR-এ reason, trade-off ও owner decision লিখতে হবে।

## 1. Executive summary / Vision

PC, phone, WhatsApp, camera ও cloud drive-এ ছড়িয়ে থাকা PDF, images ও supported office documents-কে একটি secure digital archive-এ organize করা। User শুধু approved folder/file import করবে; engine document content বুঝে company/person, document type, business unit, period, date ও relevant metadata শনাক্ত করবে, duplicate check করবে এবং সঠিক cloud destination-এ **verified copy** রাখবে। Original files প্রথমে untouched থাকবে। ভুল classification হলে review, correction ও audit trail থাকবে।

**Core promise:** Capture/import once → discover and classify → review if needed → verify cloud copy → find anywhere.

**Non-goals:** Full ERP/accounting, unrestricted access to private WhatsApp chats, silent surveillance, arbitrary data exfiltration, automatic destructive cleanup, infinite storage, paid AI dependency, publicly shared confidential files.

### 1.1 Personas and workspace model
| Mode | Owner-inclusive user limit | Example |
|---|---:|---|
| Personal | 1–10 active seats | Individual/family |
| Company | 1–10 active seats | Small distribution/manufacturing/office teams |
| Platform | One login can join multiple authorized workspaces | Separate personal and work vaults; no implicit cross-workspace access |

Seat limit includes owner, enforced transactionally for accepted memberships; pending invitations expire and do not bypass capacity. Workspace switch always visible; user must explicitly approve destination workspace when importing. Company legal/business units may exist under workspace; personal family-member entity access is explicit.

### 1.2 Success criteria
- Practical first pilot: approved Downloads folder and an approved existing local cloud folder; Windows read-only inventory first.
- New PDF/image routed by rule with suggested destination; uncertain files land in review without uploading to a wrong folder.
- Every stored file has immutable version, checksum, provider ID and provenance.
- Search by name, type, entity, year, tag, verified OCR text; permissions apply to results, previews and export.
- Disconnect, retry, offline recovery and duplicate import tested; originals stay intact.
- Personal/company separation: negative isolation tests prove no cross-tenant exposure.
- No paid AI provider required for MVP. Cost/quotas reported; no automatic purchase.

### 1.3 Owner requirements traceability (owner-এর নিজের চাওয়া → design)
Owner-এর original request (20 Dec 2026) থেকে প্রতিটি চাওয়া, কোথায় design করা আছে এবং platform-এর আসল সীমা কী, তা এখানে। কোনো চাওয়া কোনো platform-এ পুরোপুরি সম্ভব না হলে সেটা এখানে খোলাখুলি লেখা থাকবে, পরে "পারবে" বলে promise করা যাবে না।

| # | Owner requirement | Design section | Feasibility / honest limit |
|---|---|---|---|
| R1 | WhatsApp-এর সাথে connect | §4.5, S510, S540, S555 | Personal WhatsApp: Android ও iOS-এ **Share to SmartDocs**; Android-এ ফোনে save হওয়া WhatsApp media folder user নিজে pick করলে scan। Personal WhatsApp-এর chat বা private app storage কোনো official API দিয়ে পড়া যায় না, তাই auto-import শুধু **WhatsApp Business Platform (Cloud API)** দিয়ে, একটি আলাদা verified business number-এ আসা media-র জন্য। |
| R2 | পুরো ফোনের file manager scan করে images/PDF app-এ তোলা | §4.5, S500–S530, S550–S559 | Android: user-picked folders (SAF) default; পুরো shared storage scan শুধু `MANAGE_EXTERNAL_STORAGE` + Google Play policy approval পেলে। iOS: Apple কোনো app-কে পুরো phone scan করতে দেয় না; user Files app থেকে folder/file pick করবে, Photos থেকে selected images, এবং Share Sheet। |
| R3 | PC/Laptop-এর সব drive scan করে images/PDF app-এ তোলা | §4.2, S110–S149, S150–S159 | Windows: user-approved roots, whole drive (C:/D:/E:) opt-in, system/AppData/temp/credential folders বাদ। macOS: user-approved folders/volumes (sandbox হলে security-scoped bookmark)। Browser নিজে disk scan করতে পারে না; Chromium-এ user একটি folder pick করে one-time import করতে পারবে, অন্য browser-এ file upload। |
| R4 | নতুন file upload করলেই সঠিক জায়গায় চলে যাবে | §4.3, S200–S249, ADR-003 | Rules + OCR দিয়ে category/destination suggest হবে। High-confidence + per-category approved rule থাকলে **auto-file**; বাকিগুলো review queue-তে যাবে যাতে ভুল folder-এ upload না হয়। Auto-file default off থাকবে যতক্ষণ না owner-এর labeled sample দিয়ে precision মাপা হয় (target ≥95%)। |
| R5 | Company ও personal দুই ধরনের document | §1.1, §3.2 templates | Company template (BD compliance, Finance, HR …) ও Personal template আলাদা; categories configurable। |
| R6 | Company 1–10, personal 1–10 access user | §1.1, §5.3, S300–S310 | Owner সহ active seat count, DB transaction-এ enforce; Phase 01 migration-এ implemented ও tested। |
| R7 | File থাকবে user-এর নিজের Google Drive / OneDrive / নিরাপদ alternative-এ | §3, §5.4, S400–S450 | BYOS: Google Drive primary, OneDrive/SharePoint next; optional Dropbox, S3-compatible (Cloudflare R2, Backblaze B2) বা নিজের NAS। App metadata আলাদা DB-তে; file bytes user-এর storage-এ। |
| R8 | Android, Apple (iPhone/iPad), Windows PC/Laptop, Browser, MacBook — সব জায়গায় চলবে | §2, §3, ADR-011, ADR-012 | Flutter দিয়ে Android, iOS, Windows, macOS ও Web; প্রতিটি platform-এর file access সীমা R2/R3-এ। iOS distribution ও macOS notarization-এর জন্য Apple Developer Program লাগবে (owner decision, ADR-011)। |

## 2. Scope and prioritization

### MVP: thin but complete end-to-end vertical slice (Windows + private pilot)
1. Local selected-root scan (read-only, preview/import opt-in; PDF/JPEG/PNG/WebP/TIFF plus supported Office metadata/text after parser QA).
2. SQLite persistent local inventory, SHA-256 streamed hashing, cancel/resume, duplicate detection.
3. PDF embedded text first; Bengali/English OCR fallback (Tesseract with verified models, sandboxed/paged processing).
4. Deterministic rule classifier, suggested filename/category, human review, feedback rules, local search.
5. Authenticated workspace, bounded seats, RBAC, audit and signed/authorized metadata API.
6. Storage abstraction + local mock, then Google Drive; create or map authorized destination root, upload/verify, reconcile metadata.
7. Secure local queue; offline retry, explicit statuses, no loss on crash.
8. Searchable Windows archive and minimal web dashboard (metadata, preview via authorized short-lived API, review).

### Full product after MVP acceptance
- Android file picker / Storage Access Framework, share target, camera capture (crop, rotate, contrast, multi-page PDF); document-manager broad scan only if policy/permission approval and user consent.
- Windows watch mode, multiple volumes/USB/network share (opt-in), user-space background agent; full system scan not default.
- OneDrive / SharePoint and optional S3-compatible provider; explicit provider selection and migration.
- Online collaboration, device management, remote session revoke, OCR text search, versions, reminders and report export.
- WhatsApp Business integration only through officially authorized business webhook/media endpoint.
- Version comparison, fuzzy duplicate preview, split/merge PDF derivatives, scanner hardware optional.
- Optional local ML/AI provider plug-ins; use sandboxed extraction, masking/consent for remote AI; no automatic transmission of content.
- Explicit independent backup/restore and end-to-end encryption option after key-management ADR.
- **macOS app** (Flutter desktop): same scanner core as Windows on user-approved folders/volumes, FSEvents-based watch, iCloud Drive/OneDrive placeholder awareness (no forced download), sandbox security-scoped bookmarks when distributed through the Mac App Store.
- **iOS/iPadOS app** (Flutter): Files app document/folder picker with persisted security-scoped access, Photos picker (selected items), Share Extension ("Share to SmartDocs", including from WhatsApp), VisionKit document camera, on-device OCR adapter, background upload via URLSession where permitted. No unrestricted iOS filesystem scan is possible and none is promised.
- **Browser**: same workspace app as Flutter web build (see ADR-012): search, review, upload, File System Access API folder import on Chromium browsers, plain multi-file upload elsewhere. A browser cannot scan local drives on its own.

## 3. Proposed technical architecture

| Area | Decision / reason |
|---|---|
| Client apps (Android, iOS, Windows, macOS, Web) | One Flutter codebase (ADR-012); shared presentation/domain models; platform-specific file permissions and background behavior behind adapters |
| Desktop scan/watch (Windows + macOS) | Scanner core in Dart running in a background isolate (ADR-013): bounded directory walk, exclusions, streaming SHA-256, SQLite inventory. Thin platform helpers via FFI/platform channels only where Dart cannot see OS details (Windows reparse points and OneDrive/cloud placeholder attributes; macOS security-scoped bookmarks, iCloud placeholders, FSEvents). User-mode only, no admin elevation. A separate native background service (.NET on Windows / launch agent on macOS) only if measured need appears later |
| Android | Kotlin bridge, SAF URI grants & share intents, WorkManager for permissible durable background tasks; on-device OCR adapter |
| iOS / iPadOS | Swift bridge: UIDocumentPicker (folder + files) with security-scoped bookmarks, PHPicker, Share Extension writing to an App Group inbox, VisionKit scanner, background URLSession; on-device OCR adapter (Apple Vision text recognition where it supports Bengali, else Tesseract) |
| Web | Flutter web build of the same app (ADR-012); React + TypeScript kept as fallback only if Flutter web fails accessibility/performance gates in S600 |
| API | Fastify + TypeScript, explicit JSON schema/OpenAPI validation, modular monolith initially |
| Auth/DB | Supabase Auth + PostgreSQL, tenant RLS/transactions; application authorization in addition to DB |
| Local data | SQLite WAL-capable with migrations and safe checkpoint, app sandbox; encryption/OS protected keys as applicable |
| OCR | Local Tesseract with ben/eng models; native PDF text extraction; pinned vetted parser, bounds, no active content |
| Queue | Durable local job table + transactional outbox; server queue persisted in PostgreSQL with leases; no Redis requirement initially |
| Search | Local FTS and authorized PostgreSQL FTS (Bengali text normalization/token strategy via evaluation; no unsupported morphology claims) |
| Storage | BYOS (Google Drive, OneDrive, optional SharePoint/S3/NAS); app metadata separate, provider adapter contract |
| Crypto/secrets | OS secret store (Windows DPAPI/Credential Manager; Android Keystore); server vault/KMS + encrypted provider token storage where necessary |
| Deployment | Local-first dev; use existing/free-tier resources only within quotas, no paid plan without approval; split staging/prod |
| Quality | GitHub PR + local CI, synthetic fixtures, tenant tests, Playwright web accessibility, Flutter/integration, native Windows/Android real-device QA |

**Architecture decisions:** use language/tool versions supported by the actual environment; record exact pinned versions in lockfiles, tool manifests and ADRs before coding. Reuse coherent boundaries; do not create microservices before evidence. Avoid storing original binary documents in Supabase by default. Decide encryption and direct cloud access mode explicitly: native user access/searchability and strict app-only client encryption are different trade-offs.

### 3.1 Component diagram
~~~mermaid
flowchart TB
  subgraph SRC["Approved input sources"]
    W["Windows selected folders / watcher"]
    A["Android SAF / Share / Camera"]
    C["Cloud selected folder"]
    B["Authorized WhatsApp Business webhook"]
    M["Manual upload from web"]
  end
  subgraph DEV["Device-local processing"]
    Q["Durable staging + SQLite queue"]
    H["Validate MIME / size / hash / malware"]
    O["Extract text / Bengali-English OCR"]
    K["Rules + metadata + name suggestion"]
  end
  W --> Q
  A --> Q
  C --> Q
  Q --> H --> O --> K
  K --> F{"Confidence and scope approved?"}
  F -->|No| R["Review inbox"]
  R --> P["Authorized filing plan"]
  F -->|Yes| P
  B --> API
  M --> API
  P --> API["API: authenticated workspace + policy"]
  API --> DB[("PostgreSQL metadata / RLS / audit")]
  API --> J["Durable upload/reconciliation worker"]
  J --> AD["Storage provider adapter"]
  AD --> G["Google Drive"]
  AD --> OD["OneDrive / SharePoint"]
  AD --> S["S3-compatible / local mock"]
  J --> V["Read-back verification"]
  V --> DB
  DB --> UI["Windows / Android / Web search"]
~~~

Webhook and web upload go through the same validation/classification/review pipeline on an authorized processor; no direct bypass of pre-filing checks. Server-side processing is opt-in per workspace, with tenant isolation and staging TTL.

### 3.2 High-level folder layout (physical + virtual)
~~~text
SmartDocs/
  <workspace-safe-slug>/
    <entity-or-business-unit>/
      Legal-Compliance/
        Trade-License/
          2026/
        Tax-TIN/
        VAT-BIN/
        Company-Registration/
        Environmental-Clearance/
        Fire-License/
        Factory-License/
        Trademark/
        Product-Certification/
      Finance-Accounts/
        Invoices/2026/12/
        Bank/
        Tax-Return/
        Purchase-Orders/
      HR-Restricted/
      Operations/
      Misc-Review/
~~~
**Bangladesh company compliance template (generic, pilot-derived):** category codes `bida`, `rjsc`, `tin`, `bin`, `trade-license` (yearly sub-folders), `wholesale-license`, `import-license`, `irc`, `factory-license`, `fire-license`, `bsti`, `formulation-license`, `advertisement-license`, `trademark`, `membership`, `other-licenses`, `nid` (restricted), `other-documents`. The first pilot's existing cloud folders map to these codes at runtime by provider folder ID; the mapping is private configuration, never committed. Machine-readable copy: `packages/contracts/templates/` (added in Phase 01).

Personal template: Identity, Education, Health, Finance, Tax, Property, Insurance, Travel, Family, Receipts. Categories, nested folders, aliases and filing rules are configurable. Existing provider folder map is discovered and explicitly approved; **do not move existing folders by default**. Use provider object IDs, not names alone; some providers permit duplicates. Validate safe path segments, reserved names, length and Unicode normalization. Never store literal user paths/provider IDs in source control. 
Name template: {entity}_{doc_type}_{document_date-or-period}_{reference-safe}_{version}.{extension}; do not fabricate missing dates, do not expose full sensitive identity numbers in filename. Keep original filename separately. 
Generic compliance aliases may include Trade Lic, TIN, BIN, RJSC, BIDA, BSTI, Fire Lic, IRC, Factory Lic and Others; manual confirmation required where names overlap.

## 4. End-to-end workflows

### 4.1 First-time setup
~~~mermaid
flowchart TD
  A[Sign up / sign in] --> B{Create or join workspace}
  B --> C[Choose personal/company + settings]
  B --> D[Accept verified invitation]
  C --> E[Select document template]
  D --> F[Check assigned ACL]
  E --> G[Choose source roots and consent]
  F --> G
  G --> H[Read-only inventory preview]
  H --> I[Approve file batch + destination]
  I --> J[Classify and review]
  J --> K[Connect authorized storage]
  K --> L[Verified copy and dashboard]
~~~

### 4.2 Windows deep scan and incremental watcher
~~~mermaid
flowchart TD
  A[Select roots; show estimated scope] --> B[Inventory read-only]
  B --> C{Excluded or inaccessible?}
  C -->|Yes| D[Skip and record reason]
  C -->|No| E[Stat file and stream hash]
  E --> F{Stable bytes?}
  F -->|No| G[Wait / retry]
  F -->|Yes| H[Record candidate and duplicate check]
  H --> I[Preview batch]
  I --> J{User authorizes import?}
  J -->|No| K[Keep inventory only]
  J -->|Yes| L[Persistent processing queue]
  L --> M[Extract and classify]
  M --> N[Review or approved auto-file]
  N --> O[Verify stored copy]
  O --> P[Mark organized; preserve original]
  P --> Q[Watch approved folders if enabled]
~~~
- Scan metadata first; avoid downloading OneDrive online-only placeholders without permission. Honor symlink/reparse/junction opt-out and prevent traversal/loops. Skip system/cache/temp/credential directories, unsupported file types, private areas and unreadable files. Network/USB roots optional; drive removal handled gracefully.
- Bounded workers, paginated inventory, throttle CPU/IO, pause/cancel/resume, file stability window, periodic watcher reconciliation for missed events.
- On file changes compare size/mtime then recompute content hash. Check source identity and hash again before upload to prevent TOCTOU; if changed, create a new candidate version.
- Original file is never silently renamed/moved/deleted. Optional later local clean-up is a separate preview + explicit approval + verified recovery operation.

### 4.3 Document intelligence pipeline
~~~mermaid
flowchart TD
  A[Approved candidate] --> B[Inspect signatures / type / size]
  B --> C{Suspicious or unsupported?}
  C -->|Yes| Z[Quarantine or skip]
  C -->|No| H[SHA-256 scoped duplicate check]
  H --> I{Exact duplicate?}
  I -->|Yes| D[Link existing version / review]
  I -->|No| E[PDF embedded text or page OCR]
  E --> F[Normalize text and detect language]
  F --> G[Extract type, entity, issue/expiry dates, ref]
  G --> J[Rules + optional classifier]
  J --> K{Approved category rule and threshold?}
  K -->|No| R[Manual review: evidence and editable fields]
  K -->|Yes| P[Generate safe name and destination]
  R --> P
  P --> V[Upload + verify + atomic metadata publication]
  V --> S[Searchable archive + audit]
~~~
**Extraction policy:** multi-page PDFs, scan orientation and low-quality pages; password-protected items remain locked until user provides password locally; do not brute-force. Office documents parsed as non-executable content; macros never run; unexpected archives or executables quarantined. Preserve original bytes; image enhancements or searchable PDFs are separate derivatives/version relationships.

**Proposed score policy:** 0.95+ may be auto-filed only with explicit per-category rule, valid workspace/entity, allowed destination and no ambiguity; 0.70–0.949 review, lower score unclassified review. These defaults are configurable and unvalidated; calibrate on synthetic and owner-authorized labeled samples before enabling automatic filing. For NID/medical/HR/legal-sensitive docs require review or strict approved rule. Confidence is not a guarantee. Extracted dates/IDs store field-level evidence and confidence; expiry reminder only on confirmed or reviewed date. Corrected examples generate proposed rules; approve and version rules rather than training silently or mutating prior results.

### 4.4 Upload, idempotency and crash recovery
~~~mermaid
sequenceDiagram
  actor User
  participant App as Windows or mobile
  participant API as Authenticated API
  participant Q as Queue and metadata
  participant Storage as Provider
  User->>App: Approve filing plan
  App->>API: Create import with stable idempotency key
  API->>Q: Reserve scoped job transactionally
  Q-->>App: Job ID
  App->>Storage: Authorized resumable upload or proxied upload
  Storage-->>App: Object ID and metadata
  App->>API: Finalization request
  API->>Storage: Verify expected size and bytes/checksum
  alt Verified
    API->>Q: Atomic version, locator, event, transition
    API-->>App: READY
  else Uncertain or failure
    API->>Q: Pending verification / retry / review
    API-->>App: Not READY; preserve original
  end
~~~
Provider-specific checksum semantics differ: use supported equivalent checksum only if it verifies expected bytes; otherwise stream back SHA-256 when feasible. Do not equate HTTP success, filename or size alone with integrity. Store external ID and upload session using encrypted/limited lifetime state. Idempotency key bound to workspace/device/candidate version + operation; retry with bounded exponential backoff and jitter, quota handling, explicit dead-letter. Crash after upload before DB commit: reconcile via app-generated marker/provider object ID and manifest; avoid blind reupload. Do not log signed URLs/upload sessions. Handle eventual consistency, rename/move/delete outside app and storage disconnect explicitly; re-link only under authorization. Mark READY only after checks and committed metadata.

### 4.5 WhatsApp, Android and Apple limits
~~~mermaid
flowchart LR
  A["Personal WhatsApp"] --> B["User Share to SmartDocs"]
  A --> C["Media already accessible to user"]
  C --> D["Approved Android folder scan"]
  B --> E["Import inbox"]
  D --> E
  F["Authorized WhatsApp Business account"] --> G["Verified webhook / media retrieval"]
  G --> E
  E --> H["Review workspace + classification"]
~~~
Personal WhatsApp: no scraping chats, unauthorized session cloning or access to other apps' private storage. WhatsApp Business: signature verification, dedupe event ID, sender/workspace policy, media expiry, rate-limit, consent, secret rotation. No public phone number or token in repo. Android SAF/select folders and share target first; broad all-files permission only if core functionality justifies and Play policy approval. App cannot read all OS/private directories. Background scheduling best-effort, constraints, user-visible ongoing notification where required. 

**iOS / macOS:** iOS apps cannot list or read other apps' files or the whole device; SmartDocs only receives what the user picks in Files/Photos or shares into it (WhatsApp → Share → SmartDocs works the same way). A picked Files folder can be re-checked for new files when the app opens or runs in background, through its persisted security-scoped bookmark. macOS outside the App Store can read user-approved folders directly; App Store builds use sandbox bookmarks. Both need Apple code signing for distribution (ADR-011).

| WhatsApp path | Android | iOS | Desktop/Web | Needs |
|---|---|---|---|---|
| Share to SmartDocs | yes | yes (Share Extension) | WhatsApp Desktop → save file → watched folder | nothing extra |
| Saved media folder scan | yes, user picks the folder via SAF | no (WhatsApp storage is private) | n/a | user consent per folder |
| Auto-import every received file | only via Business Cloud API number | same | same | Meta business verification, dedicated number, webhook (ADR-010) |

Official reference: [Google Play all-files policy](https://support.google.com/googleplay/android-developer/answer/10467955?hl=en), [Meta WhatsApp Cloud API documentation](https://www.postman.com/meta/whatsapp-business-platform/documentation/wlk6lh4/whatsapp-cloud-api?entity=request-13382743-2309e8d8-c804-4053-a070-fc2d0371ba52).

### 4.6 Job state machine
~~~mermaid
stateDiagram-v2
  [*] --> DISCOVERED
  DISCOVERED --> SKIPPED
  DISCOVERED --> APPROVED
  APPROVED --> VALIDATING
  VALIDATING --> QUARANTINED
  VALIDATING --> CLASSIFYING
  CLASSIFYING --> REVIEW_REQUIRED
  CLASSIFYING --> FILE_PLANNED
  REVIEW_REQUIRED --> FILE_PLANNED: approved
  REVIEW_REQUIRED --> CANCELLED
  FILE_PLANNED --> UPLOADING
  UPLOADING --> VERIFYING
  VERIFYING --> READY
  UPLOADING --> RETRY_WAIT
  VERIFYING --> RETRY_WAIT
  RETRY_WAIT --> UPLOADING
  RETRY_WAIT --> FAILED: retry exhausted
  FAILED --> REVIEW_REQUIRED: authorized retry
  READY --> [*]
  SKIPPED --> [*]
  CANCELLED --> [*]
  QUARANTINED --> [*]
~~~
States are explicit, not inferred from UI; all permitted transitions enforced transactionally with row version/lease. Cancel any eligible pre-final state safely; assess pending external object cleanup through reconciliation. READY document availability independently tracks AVAILABLE, MISSING, OFFLINE, DISCONNECTED, TRASHED. Never mark unsuccessful verification as success.

## 5. Database design (logical schema, not executed migration)

### 5.1 ERD
~~~mermaid
erDiagram
  AUTH_USER ||--o{ WORKSPACE_MEMBER : joins
  WORKSPACE ||--o{ WORKSPACE_MEMBER : contains
  WORKSPACE ||--o{ INVITATION : issues
  WORKSPACE ||--o{ DEVICE : registers
  WORKSPACE ||--o{ ENTITY : contains
  WORKSPACE ||--o{ CATEGORY : defines
  WORKSPACE ||--o{ STORAGE_CONNECTION : owns
  STORAGE_CONNECTION ||--o{ FOLDER_MAPPING : maps
  CATEGORY ||--o{ FOLDER_MAPPING : targets
  WORKSPACE ||--o{ DOCUMENT : contains
  ENTITY ||--o{ DOCUMENT : identifies
  CATEGORY ||--o{ DOCUMENT : classifies
  DOCUMENT ||--o{ DOCUMENT_VERSION : versions
  DOCUMENT_VERSION ||--o{ STORAGE_OBJECT : stored_as
  STORAGE_CONNECTION ||--o{ STORAGE_OBJECT : locates
  DOCUMENT_VERSION ||--o{ EXTRACTED_FIELD : describes
  DOCUMENT_VERSION ||--o{ SEARCH_TEXT : indexes
  WORKSPACE ||--o{ SOURCE_ROOT : approves
  DEVICE ||--o{ SOURCE_ROOT : scans
  SOURCE_ROOT ||--o{ IMPORT_CANDIDATE : discovers
  IMPORT_CANDIDATE ||--o{ PROCESSING_JOB : queues
  PROCESSING_JOB ||--o{ REVIEW_ITEM : may_require
  WORKSPACE ||--o{ CLASSIFICATION_RULE : defines
  WORKSPACE ||--o{ ACCESS_GRANT : restricts
  WORKSPACE ||--o{ AUDIT_EVENT : records
  DOCUMENT ||--o{ REMINDER : schedules
~~~

### 5.2 Schema dictionary and invariants
PostgreSQL UUID primary keys; every tenant-scoped row has workspace_id NOT NULL, created_at timestamptz UTC, appropriate updated_at; use composite unique(workspace_id,id) and composite FKs for same-tenant relations. DB Auth users are not duplicated credentials. Local paths and raw scan candidates remain local; sync only minimum provenance, opaque source identifiers and approved metadata. Document and version IDs distinct.

| Table | Essential fields / constraints |
|---|---|
| workspaces | id, kind(personal/company), name, owner_id, status, seat_limit (kind-constrained), settings, policy_version |
| workspace_members | workspace_id,user_id,role,status; unique(workspace_id,user_id); active owner preserved, owner transfer transactional |
| invitations | workspace_id,email hash/normalized address as needed, token_hash, role, expires_at, status; one-time acceptance |
| entities | workspace_id,parent_id,kind,display_name,safe_slug,status; nested unit validation |
| categories | workspace_id,parent_id,display_name,code,classification policy, restricted flag; no cycles |
| access_grants | workspace_id,member_id or group, entity/category scope, permitted actions, expiry; deny-by-default restricted scope, explicit precedence |
| devices | workspace_id,user_id,device public identifier,platform,revoked_at,last_seen; device belongs to authorized user |
| source_roots | workspace_id,device_id,opaque_local_root_id,source_kind,consent_at,mode,status; encrypted local path mapping never public |
| storage_connections | workspace_id,provider,provider_account_id,root_object_id,status,encrypted_secret_ref,token expiry; no plaintext token in public schema |
| folder_mappings | workspace_id,connection_id,entity_id,category_id,period_key,provider_folder_id,policy_version; unique scoped mapping including null-safe keys |
| documents | workspace_id,entity_id,category_id,title,doc_type,issue_date,expiry_date,reference_masked,classification_status,availability,current_version_id,archived_at |
| document_versions | workspace_id,document_id,version_no,original_name,mime_type,byte_size,sha256,source_id,created_by,created_at; immutable; unique(doc_id,version_no); hash indexed by workspace |
| storage_objects | workspace_id,version_id,connection_id,provider_object_id,provider_version,expected_hash,verified_at,availability; unique(workspace_id,connection_id,provider_object_id) |
| extracted_fields | workspace_id,version_id,field_key,typed_value,confidence,source_page,evidence_range,reviewed_by; protect PII; constrain confidence to [0,1] |
| search_text | workspace_id,version_id,normalized_text,search_vector,language,extractor_revision; restricted access; no public fulltext endpoint |
| import_candidates | workspace_id,device_id,source_root_id,opaque_source_id,fingerprint,source_kind,byte_size,detected_mime,hash,state; local first |
| processing_jobs | workspace_id,candidate_id,operation,idempotency_key,state,attempts,next_run_at,lease_owner,lease_until,row_version,error_code; unique(workspace_id,idempotency_key) |
| review_items | workspace_id,job_id,suggestion,evidence,decision,decided_by,decided_at,row_version |
| classification_rules | workspace_id,rule_version,priority,conditions,action,threshold,enabled,approved_by; immutable revision log |
| audit_events | workspace_id,actor_user_id,device_id,action,resource_type,resource_id,request_id,redacted_change,occurred_at; append-only, no secrets |
| reminders | workspace_id,document_id,date_kind,scheduled_at,channel,status,send_key; no full identity data in notifications |
| tags / document_tags | workspace_id,tag_id,document_id; same workspace FK, unique association |
| outbox_events | workspace_id,aggregate_id,type,payload_redacted,created_at,processed_at,attempt; atomic with publication |
| backups / export_jobs | workspace_id,requestor_id,scope,destination,manifest_hash,status,verified_restore_at; explicit permissions |

No global cross-tenant deduplication, and no automatic deletion of near-duplicates. Documents may have identical bytes yet different approved filing contexts; surface exact matches for link/reuse decision. Use immutable version records and contextual pointers; don't globally UNIQUE(hash). Encrypt sensitive data when risk requires; balance indexing and field-level encryption. Current_version_id must reference same document/tenant; implement composite constraint or validated transaction. Keep trash soft-delete for configurable retention; permanent purge privileged, approved, provider-aware and audited.

### 5.3 SQL implementation contract
The following is a design sketch, not a migration to paste into production. Claude must create versioned SQL migrations, auth bootstrap RPCs and tests on isolated Supabase.
~~~sql
-- Sketch only: create order, auth FK, audit and policies need full migration.
create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('personal','company')),
  name text not null check (length(trim(name)) > 0),
  owner_id uuid not null references auth.users(id),
  seat_limit smallint generated always as
    (case when kind = 'personal' then 3 else 10 end) stored,
  created_at timestamptz not null default now()
);

create table public.workspace_members (
  workspace_id uuid not null references public.workspaces(id),
  user_id uuid not null references auth.users(id),
  role text not null check (role in ('owner','admin','uploader','viewer')),
  status text not null check (status in ('active','suspended')),
  primary key (workspace_id,user_id)
);

-- All protected tables: enable RLS and explicit per-operation policies.
-- A narrowly scoped authorization helper must check active membership + action +
-- category/entity grants; fixed search_path and grants; do not expose service_role.
-- Seat acceptance: lock workspace row, count active members incl owner, insert
-- within transaction, reject when full; prohibit direct untrusted member writes.
-- Bootstrap workspace + owner membership atomically with verified auth.uid().
~~~
- Access denied when membership is inactive/revoked, even via search, exports, file proxy, API filters, queue and reminders.
- Use narrow SECURITY DEFINER functions only when necessary; verify auth.uid and fixed search_path, schema-qualify identifiers, revoke public execute and grant explicitly. Do not blindly rely on JWT stale roles or client-supplied workspace_id.
- Service-role credentials never in clients; workers must validate scoped job + workspace. Audit append via server/internal RPC only, no direct actor spoofing.
- Index by workspace_id + common filters, job state/next_run_at, document expiry and FTS. Query cursor-based paging, no unbounded scans. Use EXPLAIN on synthetic representative dataset.
- Use migration up/down or forward-fix policy, dry run, backup/restore test; no production migration until approved.

### 5.4 API contract (v1, proposed)
| Endpoint | Purpose |
|---|---|
| POST /v1/workspaces | Atomic workspace + owner |
| GET /v1/workspaces | Authorized memberships |
| POST /v1/workspaces/:id/invitations | Issue seat-limited role invite |
| POST /v1/invitations/accept | Transactional accept |
| POST /v1/workspaces/:id/devices | Register device |
| GET/POST /v1/workspaces/:id/categories | Authorized category configuration |
| POST /v1/workspaces/:id/imports | Approved candidate + Idempotency-Key |
| GET /v1/workspaces/:id/jobs | Cursor-based queue state |
| POST /v1/workspaces/:id/reviews/:reviewId/decision | Approve/correct/reject; if-match revision |
| POST /v1/workspaces/:id/uploads/:id/finalize | Verify external object and finalize |
| GET /v1/workspaces/:id/documents | Secure filter + search |
| GET /v1/workspaces/:id/documents/:docId | Detail, versions, approved fields |
| GET /v1/workspaces/:id/documents/:docId/preview | Authorized streaming/short-lived access; no public URL |
| POST /v1/workspaces/:id/documents/:docId/trash | Soft deletion, audit |
| POST /v1/workspaces/:id/storage/connect | OAuth authorization initiation |
| GET /v1/oauth/:provider/callback | State + PKCE validation; bind actor/workspace |
| POST /v1/workspaces/:id/storage/:id/reconcile | Provider change reconciliation |
| GET /v1/workspaces/:id/audit | Owner/admin permitted redacted audit |
| POST /v1/integrations/whatsapp/webhook | Separate signed provider event; no tenant trust from payload |

Validate request/responses against schema, enforce rate/file size limits, distinguish 401/403/404/409/413/429, use consistent request ID and redacted errors. Avoid leaking resource existence across tenants. Never accept arbitrary provider URLs (SSRF); allowlist provider endpoints. CSRF/state/PKCE as applicable, OAuth redirects exact. 
Storage interface: authorize/refresh/revoke; listChanges(cursor), listChildren(parentId,pageToken), createFolder(parentId,name,marker), startUpload(metadata,idempotency), uploadChunk/resume, finalize, getMetadata, streamRead, trash/restore (capability check), quota and health. Translate provider limitations/errors (quota, conflict, expired token, not found, service outage). Least privilege: Drive file scope for app-created/user-selected files by default; broader legacy scan requires explicit scope and policy approval. OneDrive app-folder scope when compatible; selected legacy folder access requires appropriate delegated permission. Native folder visibility and app-only encryption choices explained at onboarding. Official refs: [Drive scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth), [Drive files](https://developers.google.com/workspace/drive/api/guides/about-files), [Graph app folder](https://learn.microsoft.com/en-us/graph/onedrive-sharepoint-appfolder).

## 6. Security, privacy and governance

| Threat | Required mitigation |
|---|---|
| Cross-tenant exposure / IDOR | RLS + API action check + composite FK + negative tests for search/preview/exports/jobs |
| User's whole PC/mobile scanned silently | Per-root read consent + batch preview + explicit background opt-in; no hidden scan; sensitive root exclusions |
| Provider ACL bypass | Private root, explicit provider ACL mapping; shared folder permissions independently checked; do not claim app RBAC revokes existing direct drive access |
| Token leakage | OAuth PKCE/state, least scopes, protected tokens/rotation/revoke; no secrets in logs, screenshots or commits |
| Malware/image/parser attack | File signature validation, size/pages/pixel limits, sandboxed parser, quarantine, preview safe rendering; antivirus where available, fail closed according to policy |
| Prompt injection in OCR | Treat extracted text as untrusted data; never execute embedded instructions, links or commands |
| Duplicate fee/storage growth | Hash scoped to workspace, idempotent transfer, report duplicate; explicit repair |
| Unintended overwrite/delete | Copy-first; versioned files; conflict review; preserve originals; approval and backup for purge |
| Network interruption | Durable local staging queue, verified uploads, backoff/reconciliation, lost-device handling |
| Confidential metadata leakage | Mask NID/reference, access-control search index/log/export, retention settings; never raw personal docs in public repo |
| Device theft | Local encrypted caches/OS key, session expiry, device revocation; explain offline cache wipe cannot be guaranteed remotely |
| Ransomware or provider account loss | Independent encrypted backup + manifest + tested restore; cloud sync alone is not backup |

MFA for owner/admin recommended before pilot; no permanent privilege escalation, mandatory reauthentication for storage connect or destructive actions. Role matrix below is workspace baseline; restricted-category/entity grants can further narrow access. Invitation roles cannot exceed inviter rights; owner-only transfer/storage/purge; approval needed for sensitive changes. No sharing outside workspace by default.

| Action | Owner | Admin | Uploader | Viewer |
|---|---|---|---|---|
| View/download authorized docs | yes | yes | yes | yes |
| Upload approved roots/files | yes | yes | yes | no |
| Approve / reclassify | yes | yes | no | no |
| Edit rules/categories | yes | yes | no | no |
| Manage non-owner members | yes | constrained | no | no |
| Soft trash / restore | yes | policy | no | no |
| Configure storage / permanent purge / transfer | yes, reauth + approval | no | no | no |
| Redacted audit access | yes | scoped | own activity | no |

**Public repository guard:** this repository is publicly visible at time of design. Use synthetic placeholders only. Real company Drive IDs, actual local Windows paths, license images, credentials, personal names/IDs and documents must stay in private local/user-owned configuration. Before onboarding real pilot documents, review repository visibility and secret scanning. Never place sensitive samples in Git history.

## 7. UI/UX design system and screen specification

Design goal: modern, calm productivity tool (not a visually copied third-party UI). Dense enough for finance/admin staff while friendly for mobile. Accessible responsive desktop/web; sticky left sidebar, independent scroll, nested active parent, drawer on narrow screens. No decorative filler KPIs. Use purpose-built icons, consistent typography, keyboard focus, reduced motion, high contrast, light/dark; Bangla/English labels localized without clipping. 
Palette proposal: neutral slate canvas, white/dark surfaces, blue primary, green verified, amber review, red error only when meaningful. UI design tokens spacing 4/8/12/16/24; typography scales; minimum target 44px where touch applicable; status labels not color-only. Provide skeletons and progress without fake percentages; optimistic only reversible metadata changes; never show sync done before verification.

### 7.1 Desktop / Web wireframe
~~~text
+----------------------------------------------------------------------------+
| SmartDocs | Workspace [Company v]     Search filename, text, type... [User]|
+------------------------+---------------------------------------------------+
| Overview               | Overview                          [Add documents]|
| Inbox / Review [n]      | +-----------+-----------+-----------+----------+ |
| Documents              | | Ready     | Review    | Expiring  | Sync     | |
|   Legal & Compliance   | +-----------+-----------+-----------+----------+ |
|   Finance              | Recent imports              | Document preview   |
|   HR (restricted)      | Name | Category | Status    | Page 1              |
| Devices & Scanner      | ......                        | Extracted fields    |
| Storage Connections    | [filter] [sort] [list/grid]  | Confidence/evidence |
| Renewals               |                              | [Review]/[Open]    |
| Audit / Members        | Queue: scanning / paused / verified              |
| Settings               | [Pause] [Retry] [Details]                       |
+------------------------+---------------------------------------------------+
~~~
### 7.2 Android wireframe
~~~text
+-----------------------------+
| SmartDocs    [Workspace v]  |
| Search documents            |
| [Scan] [Upload] [Import]    |
| Pending review | Sync state |
| Categories                  |
| Legal    Finance   Personal |
| Recent docs                 |
| PDF | title | status        |
| Image | title | status      |
| [Home] [Inbox] [+] [Files]  |
|        [Profile, settings]  |
+-----------------------------+
~~~
No top horizontal nav on desktop. Mobile uses compact bottom access for key actions and a drawer for full hierarchy; active current screen remains obvious.

### 7.3 Screen details / acceptance
| Screen | Controls and data | Expected behavior |
|---|---|---|
| Welcome / setup | Sign in, Workspace type, invite, template | No user data loaded until verified workspace |
| Dashboard | Ready, review, failures, expiry, storage health | Accurate counts; tenant-filtered, no fake demo values |
| Scanner | Approved roots, filters, read-only preview, size/count, start/pause | Real progress; prevent unintended scan/upload |
| Inbox | Candidate list, duplicate, confidence badge, source | Batch select; no mixed-workspace approvals |
| Review | Image/PDF preview, original name, extracted metadata/evidence, suggested path | Correct type/entity/expiry/filename; approve/reject; concurrent conflict |
| All Documents | Tree/list/grid, search, tags, date, company unit | Cursor pagination, authorized results, virtualize large lists |
| Document Detail | Page preview, versions, source, checksum, verified location, audit | Authorized open/download; explicit version selection |
| Storage | Connect/test/revoke, map roots, quotas, reconcile | Real health, disconnected/missing state |
| Devices | Register, roots, last seen, revoke session | Revoke blocks future API access; local cache policy |
| Renewals | Due date filters, reminders, expired | Confirmed dates only; timezone-aware display |
| Members | Invite, roles, scope, seats | Enforce seat/role server-side, show errors |
| Audit & Reports | Filter action/date/actor, export authorized data | Redacted, pageable, immutability |
| Settings | Language, consent, naming, rules, privacy, backup | Scope per workspace/device, reset safe defaults |

### 7.4 Critical UI flow: Review
~~~mermaid
flowchart LR
  L[Document list] --> P[Safe preview]
  P --> E[Extracted data and evidence]
  E --> R{User decision}
  R -->|Approve| C[Destination confirmation]
  R -->|Correct| E
  R -->|Reject| X[Record reason, no upload]
  C --> U[Queue transfer]
  U --> S[Verified or actionable error]
~~~

## 8. Repository layout proposal

~~~text
RAR-SmartDocs/
  README.md
  AGENTS.md
  CLAUDE.md
  docs/
    MASTER_DEVELOPMENT_BLUEPRINT.md
    PROJECT_STATE.md
    adr/
    architecture/
    qa/
    runbooks/
    handovers/
  apps/
    smartdocs_flutter/       # Android, iOS, Windows, macOS, Web (ADR-012)
  packages/scanner_core/     # Dart scanner core shared by Windows + macOS (ADR-013)
  native/
    windows-helpers/         # FFI helpers: reparse points, cloud placeholders
    apple-helpers/           # bookmarks, Share Extension, VisionKit bridge
  packages/
    contracts/               # OpenAPI / shared DTO contract
    storage-adapters/        # provider-independent boundary
    document-rules/          # classification rules / fixtures
  services/
    api/                     # Fastify
    worker/                  # durable jobs and reconciliation
  supabase/
    migrations/
    tests/
  fixtures/
    synthetic/               # no actual identity or company docs
  scripts/
  .github/workflows/
  .rar-ai/                   # only after reviewed official OS adoption
  .gitignore
  .env.example               # placeholders only
~~~
Actual layout can be adjusted during S010 ADR; avoid empty scaffold for phase 7 until needed. Flutter and TS use interoperable versioned API contracts, not unsafe cross-language imports. Add local ignored configuration (selected folders/providers). No personal data, OAuth credentials, real documents, binaries or caches in Git.

## 9. Phase-wise implementation: task DAG and execution gates

~~~mermaid
flowchart LR
  A["P0 / S000–S029 Governance"] --> B["P1 / S100–S149 Core local scanner"]
  B --> C["P2 / S200–S249 Document intelligence"]
  B --> M["P1b / S150–S159 macOS scanner adapter"]
  A --> D["P3 / S300–S339 Auth and data"]
  C --> E["P4 / S400–S459 Verified cloud"]
  D --> E
  E --> F["P5 / S500–S549 Android and WhatsApp"]
  E --> I["P5b / S550–S559 iOS / iPadOS"]
  M --> H
  E --> G["P6 / S600–S649 Dashboard and ops"]
  F --> H["P7 / S700–S790 Pilot & releases"]
  I --> H
  G --> H
~~~
**Phase 01 (Foundation) = S000–S029 governance + S300–S310 data/auth/roles.** This matches the owner's pasted plan ("project setup, multi-tenant database, login, user roles"). S300 depends only on S029, so it runs before the Windows scanner without breaking the DAG. Login UI ships with the first client shell; Phase 01 delivers the database, Supabase Auth binding, seat limits and role checks with tests.

Each task gets a narrow branch, baseline, acceptance test, actual result, changed paths, risk notes, checkpoint and PR. Initial task estimates are sizing guidance, not a deadline or fixed promise. Use one task per Claude session when context/allowance limited; no broad parallel edits. Do not continue dependent task until its gates pass.

| Task | Change / implementation | Depends | Done when |
|---|---|---|---|
| S000 | Review actual repo, current branch/PR; central Project OS stable tag pinned, adopt preview, inspect conflicts and request approval for managed apply when needed | — | pinned revision + status + ADR, no unsupported claims |
| S010 | ADR stack/platform, repo conventions, supported versions, threat model, budget | S000 | approved decision record, minimal scaffold plan |
| S020 | Minimal repo tooling, .gitignore, .env.example placeholders, synthetic fixtures, local CI skeleton, checks | S010 | clean reproducible bootstrap, no secrets |
| S029 | Foundation checkpoint | S020 | docs and checks verified, next task recorded |
| S100 | Local domain + SQLite migrations and queue models | S029 | migrations/reopen transaction tests |
| S110 | Windows selected-root scanner, exclusions, stat/filter, cancel/resume | S100 | read-only fixture scan, access denial/reparse tests |
| S120 | Streaming SHA-256 & candidate stability/dedupe | S110 | exact duplicate + modified source + no false skip |
| S130 | Local scan UI and inventory/preview, keyboard navigation | S120 | selected roots/cancel/duplicate/counters verified |
| S140 | Watcher + periodic reconciliation + budgeted processing | S130 | new/changed/removable files handled, no duplicate jobs |
| S149 | Windows pilot scan checkpoint (approved synthetic; actual private roots only later) | S140 | baseline + measured CPU/IO/recovery evidence |
| S150 | macOS adapter for scanner core: folder/volume pick, bookmarks, iCloud/OneDrive placeholder detection, FSEvents watch | S149 | same fixture suite as S110–S140 passes on macOS (CI macOS runner + real Mac) |
| S159 | macOS scan checkpoint | S150 | evidence on a real Mac; sandbox vs non-sandbox decision recorded |
| S200 | PDF text and image OCR interface, ben/eng fixtures, parser isolation | S149 | accuracy evidence, bad/encrypted input safe |
| S210 | Entity/category templates, aliases, rule confidence + filename | S200 | deterministic classify safe/no traversal; ambiguous routes review |
| S220 | Review/correction UI & rule revisions | S210 | approve/reject/change audit + conflict |
| S230 | Document versions, metadata/expiry and local FTS | S220 | searchable fixture; versions correct |
| S249 | Intelligence acceptance | S230 | ingest-to-review local e2e, calibrated report |
| S300 | Supabase migrations workspaces/members/entities/categories/grants | S029 | clean DB migration + RLS isolation tests |
| S310 | Auth, invites, transactional seat limits, role matrix, revoke | S300 | concurrency and negative auth tests |
| S320 | Documents/versions/jobs/audit/outbox/search schema + indexes | S310 | FK tenant constraints, immutable history, query tests |
| S330 | Fastify contracts, scoped API, idempotency, worker leases | S320 | integration, schema errors, auth/IDOR negative cases |
| S339 | Core data acceptance | S330 | fresh isolated migration + restore + security pass |
| S400 | Provider adapter local mock and safe folder mapping | S249,S339 | upload/verify/fake errors test |
| S410 | Google Drive OAuth & selected/root mapping with limited scopes | S400 | authorized test account, revoke/reconnect verified |
| S420 | Resumable upload + checksum + retry + reconciliation | S410 | crash/network/quota/duplicate upload tests |
| S430 | Search authorized cloud preview + download/version details | S420 | no leaked URL/ACL, correct bytes |
| S440 | OneDrive / SharePoint adapter, optional secondary | S430 | adapter contract and approved test account |
| S450 | Export manifest + independent backup/restore, soft trash | S430 | verified recovery; no unapproved delete |
| S459 | MVP complete acceptance | S440,S450 (OneDrive can be deferred by owner ADR) | real end-to-end Windows test after consent, verified storage, isolation |
| S500 | Flutter Android build + platform permissions/SAF | S459 | Android emulator/device permission denial and persisted grant |
| S510 | Share target & WhatsApp accessible file/media import | S500 | real share intent; no chat access promise |
| S520 | Camera crop/rotate, multi-page PDF, OCR local | S510 | source preservation, memory, PDF correctness |
| S530 | Android background queue/offline/resume | S520 | airplane mode/background/revoke tests on device |
| S540 | Optional official Business webhook/media endpoint | S530 | signatures, dedupe, authorized test business; or NOT_RUN |
| S550 | iOS app shell: Files folder/file picker + bookmarks, Photos picker, permissions denial paths | S459 | simulator + real iPhone; no access outside picked items |
| S555 | iOS Share Extension (incl. WhatsApp share) + App Group inbox + VisionKit scanner | S550 | real share from WhatsApp/Files lands in inbox; originals untouched |
| S559 | iOS acceptance (background upload, offline, revoke) | S555 | real device evidence; App Review constraints documented |
| S549 | Android acceptance | S530,S540 (Business optional) | documented permission/store constraints |
| S600 | React dashboard/auth/sidebar/authorized APIs | S459 | responsive/a11y list/search/status |
| S610 | Review, version viewer/download, folder tree | S600 | visual/manual e2e + scope isolation |
| S620 | Expiry notifications, report export and audit | S610 | verified dates, scoped exports, retry/dedupe |
| S630 | Device/storage/members/admin settings | S620 | role/scope/revocation/quotas tests |
| S649 | Dashboard acceptance | S630 | Playwright, keyboard, mobile and permission QA |
| S700 | Threat model update, security/privacy and dependency audit | S549,S649 | high-risk findings blocked, signed evidence |
| S710 | Performance benchmark, soak, 10-user concurrency & offline | S700 | measured targets vs environment with honest limitations |
| S720 | Real pilot, read-only preview, user-approved selected files | S710 | owner signed scope, original preservation and restore |
| S730 | Windows installer signed when feasible, update channel/rollback | S720 | clean install/uninstall, upgrade/rollback on Windows |
| S740 | Android APK/AAB signing, permission review and store checklist | S720 | real device acceptance, release signing protected |
| S745 | macOS signed + notarized build (DMG), update/rollback | S720, S159 | clean install on a real Mac; Gatekeeper passes (needs ADR-011) |
| S748 | iOS TestFlight build and App Store checklist | S720, S559 | TestFlight install on real device (needs ADR-011) |
| S750 | Deployment runbooks, backups, rollback and handover | S730,S740,S745,S748 | staging validated, no prod without separate authorization |
| S790 | Final production readiness / acceptance review | S750 | every gate PASS or documented accepted limitation; owner explicit release approval |

S459 marks first useful Windows/cloud milestone; S790 is not claimed complete from documentation. Optional provider-dependent tasks require credentials/test accounts and approval, not fabricated simulations. Use local mock for tests; distinguish contract test from live provider validation. 
**Agent task prompt pattern:** read AGENTS.md, CLAUDE.md, the relevant section here and PROJECT_STATE.md; inspect current branch & task; implement only selected Sxxx; run applicable tests; record command/output, changed paths, migration/deployment risk and remote SHA; open PR; stop at next dependency or approval.

## 10. Testing and measurable acceptance

| Gate | Proposed test/measurement | Target and caveat |
|---|---|---|
| Safety | Hash original before/after import for fixture | exact match, no accidental deletion or modify |
| Traversal | reparse/symlink loop, denied folder, cloud-only placeholder | no escape or silent access |
| Dedupe | same bytes different names, repeated event, simultaneous retry | scoped decision, no accidental version loss |
| Classification | labeled diverse ben/eng docs, per-class confusion matrix & confidence calibration | establish baseline, aim >=95% precision for auto-file subset; otherwise disable auto |
| Storage | interrupted chunks, expired token, failed finalize, quota, checksum mismatch | no READY unless verified, retries/recovery safe |
| Auth/RLS | 2+ tenants, all roles, indirect grants, search and preview | all unauthorized requests denied, no existence leak |
| Seats | concurrent invitation accepts at limit | never exceed 3/10 active including owner |
| UI | desktop 1280px/mobile 360px, keyboard, contrast, dark/light, large text | no unexpected overflow, clear focus, correct status |
| Perf | synthetic 10k candidates, 10 active users, representative devices | report scan throughput, p50/p95 latency, CPU/RAM/IO; initial target p95 search <=1s warm fixture under stated conditions; tune or document |
| Offline | restart agent, device sleep, network loss, cloud disconnect | queue preserved, no silent loss, correct user state |
| Backup | manifest verify + restore to isolated destination | exact verified version recovery |
| Release | Windows clean PC installer, macOS clean Mac (notarized), Android physical device, iPhone via TestFlight, browser staging | verified artifacts, rollback path, explicit owner signoff |

Unit, integration, RLS/SQL, API contract, storage mocked, end-to-end, visual/accessibility, platform QA, dependency/secret/security scans. Keep actual logs redacted. GitHub Actions free limits and local runs; avoid paid quota, caching where safe. Do not invent green tests. Performance optimizations: cursor-based fetch, batch hash/OCR with backpressure, parallel but bounded workers, memoized/virtualized list, web route splitting, cached thumbnails with ACL, lazy previews, self-host lean fonts when licensed, no duplicate polling, cancellation and memory limits. Only benchmark controlled fixture and note hardware. 
Definition of Done per task: requirements mapped, code review, no secrets, tests executed with outcomes, relevant docs/ADR updated, clean git, remote verify, PR checks, risks/next task. Mark NOT_RUN / BLOCKED / NOT_APPLICABLE separately; no fabricated acceptance.

## 11. Deployment, operations, and owner checkpoints

- Dev: synthetic fixtures, local mock storage, isolated local Supabase or disposable test project.
- Staging: dedicated OAuth clients/roots, short retention, no production documents by default; explicit egress and callback review.
- Production: separate secrets/settings/app tenant root, secure TLS, rate limits, health checks, queue depth and reconciliation metrics, audit retention/backup tested. Owner must authorize migrations, production OAuth, DNS, app-store publishing, release signing, destructive actions and permanent storage changes.
- Sync is not a backup; independent backup to owner-approved different storage, manifest, policy-driven retention, test restore. Export metadata and provider IDs for portability. Document lifecycle/trash policy and legal retention need owner rules.
- Release notes, commit/tag/installer hashes and signing status verified. No version/release until relevant release gate.
- Real pilot local setup: user selects actual approved Downloads and cloud folder on their own Windows PC; choose one private, owner-controlled cloud destination. Show candidates, classification review and copy verification; then enable watcher/auto-file rules. Don't use live documents in source control or unapproved AI.
- Platform-specific human review: Google/Microsoft OAuth consent/verification, Android permission declarations, Business API authorization, signing. User provides credentials only in secure configuration, never in chat/public repository.

## 12. Owner decision register (initial recommendations)

| ID | Recommendation | Status |
|---|---|---|
| ADR-001 | Flutter clients + modular Fastify/Postgres (Supabase); Windows-first delivery order | proposed baseline; pinned in docs/adr/0001 |
| ADR-002 | File bytes user-owned cloud; metadata DB; local-first processing and no paid AI required | proposed |
| ADR-003 | Copy-first + manual review; auto-file disabled until calibrated rule | proposed safe default |
| ADR-004 | Google Drive primary; OneDrive next; optional other providers | proposed |
| ADR-005 | Company 10 / personal 3 active incl owner; explicit scope | proposed |
| ADR-006 | Private pilot config, no real data in public repo | mandatory security boundary |
| ADR-007 | Encryption mode/preview/search trade-off and backup recovery keys | deferred for design review before sensitive pilot |
| ADR-008 | Windows background user agent before service; Android limited permissions before broad access | proposed |
| ADR-009 | Soft trash and retention policy; never implicit physical deletion | owner to approve retention |
| ADR-010 | Optional WhatsApp Business vs native share only | later after actual provider authorization |
| ADR-011 | Apple platforms: iOS + macOS in scope. Building needs a Mac or GitHub macOS runner (free for this public repo). Distribution (TestFlight/App Store, notarized macOS) needs a paid Apple Developer Program membership | **owner decision** before S745/S748; development can proceed without it |
| ADR-012 | One Flutter codebase for Android, iOS, Windows, macOS and Web (instead of separate React web) | proposed; owner to confirm, re-check at S600 gate |
| ADR-013 | Desktop scanner core in Dart isolate + thin native helpers (instead of a separate .NET worker), so Windows and macOS share one tested scanner | proposed |

Open decisions must not stop reversible synthetic scaffolding. If a decision impacts irreversible data, external permissions or cost, stop and obtain approval. Default safe posture always applies.

## 13. Claude handover: exact starting instruction

Copy into Claude with GitHub access:

~~~text
Act as Principal Software Engineer for RAR-SmartDocs.

WORKING_REPO: https://github.com/ruhulaminrevens/RAR-SmartDocs
CENTRAL_FRAMEWORK: https://github.com/ruhulaminrevens/RAR-AI-Project-OS

Read AGENTS.md, CLAUDE.md, docs/MASTER_DEVELOPMENT_BLUEPRINT.md and
docs/PROJECT_STATE.md from the actual reviewed GitHub baseline.
If the docs PR is not merged, inspect the docs/master-blueprint branch;
do not merge without authorization. Use its exact commit as planning context.

Start S000 only: verify actual repo HEAD/open PRs and central Project OS
published compatible revision; review official adoption documentation and
preview adoption with correct profile. Do not install optional tools,
overwrite existing project instructions or falsely declare OS integration.
Record pinned revision, proposed ADRs, conflicts, blockers and next task.
Then open a scoped PR after authorized work/tests.

Follow the task DAG sequentially. Prioritize working Windows read-only
synthetic scanner, then OCR/review, secure data and verified cloud upload.
Never upload real documents, delete/move originals, broaden OAuth/storage
access, purchase resources, deploy production, merge main, publish store
releases, or modify central Project OS without explicit owner permission.
No private paths/files/Drive IDs/secrets in public GitHub.

Use Bangla + English for communication; English identifiers and code.
For every task: baseline -> scoped implementation -> actual tests ->
evidence -> checkpoint -> PR -> remote verify -> next safe action.
If quota is low, checkpoint and provide a concise handover.
Do not call unverified work complete.
~~~

**Next action:** owner reviews the documentation PR, then Claude starts S000. See PROJECT_STATE.md for facts, statuses and blockers. No app build, cloud auth, production connection or PWA/installer has been created by this blueprint.

