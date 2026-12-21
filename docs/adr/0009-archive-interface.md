# 0009 · Document workspace interface

21 December 2026 · Flutter web · based on main 4ee50e1

## Decision

Use a paper and ink palette, a single teal action colour, semantic status colours, shared surface and spacing tokens and the existing bundled Bengali and Latin fonts. Document previews keep their paper shading. No third-party runtime, hosted fonts, tracking, external artwork or optional tool installation.

| Reference | Application in SmartDocs |
| --- | --- |
| [Unslop](https://github.com/heydamir/unslop) | Audit repeated gradients, unsupported status displays, spacing and duplicate controls. Replace decorative lift on static metrics with a table. |
| [Hallmark](https://github.com/Nutlope/hallmark) | Archive-inspired visual direction in light and dark. Avoid landing-page layout in a working document app. |
| [Astryx](https://github.com/meta/astryx) | Apply shared colour roles and component states to Flutter Material, navigation, controls and native HTML batch selection. |
| [Hairline](https://hairline.lucasmarkes.com/) | Original Flutter canvas drawer, paper and check drawings. Short hover only, respect reduced motion and keep meaning in text. |
| [21st.dev](https://21st.dev/) | Reusable control patterns for search recovery, contextual onboarding, responsive settings and empty states. |

## Behaviour and trade-offs

প্রথমবার Add documents বা Scan a folder ব্যবহার করুন। Drive ও backup-এর বিস্তারিত সরাসরি খোলা যায়। WhatsApp নির্দেশনা প্রয়োজন হলে খুলুন। Settings-এর বাম তালিকা ছোট স্ক্রিনে একটি section picker হয়।

Metrics retain the same order when the viewport changes. Compact cells prioritise values and notes over decorative trend bars. Synthetic pending counts use the actual sample review queue. Selection and error states include words or icons. Existing file consent, guest/account boundaries, local backups, storage and member permissions remain unchanged.

## Acceptance and rollback

Exercise empty and populated workspaces, search with zero results, 360 px import and review, tablet navigation, desktop settings, both themes and disabled motion. Use synthetic data. CI runs Flutter tests, release build, Chrome batch picker checks and database and contract checks. Revert the UI commit to roll back. No storage conversion.
