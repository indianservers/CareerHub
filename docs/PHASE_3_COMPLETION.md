# Phase 3 — Local product integration

Delivery evidence: 30 October 2026. Local PostgreSQL/FastAPI/Flutter Web only. No deployment and no external messages sent.

## Integrated changes

- Communication center connected to approved drive/DataGrid drafts, with twelve standard templates across email, WhatsApp and in-app channels, custom template creation/editing, validated audiences, personalized previews, five-minute audience/template reviews, idempotent local queues, consent/opt-out and officer configuration.
- Durable local delivery ledger and bounded background worker, recipient inbox/read state, event fan-out, due-soon reminders, replay-safe signed callback preparation and explicit local_preview/suppressed/available statuses. External SMTP/WhatsApp network delivery remains deliberately disabled.
- Real-data placement analytics with period/cohort filters and department/batch drill-down, distinct offer/student/joining measures, true median CTC by currency, coverage and precise definitions. Custom reports reuse authorized projections with selected columns, nested filters, grouping, sorting, approved aggregates, saved definitions and CSV/XLSX/PDF.
- Enterprise grid SQL aggregates over the full filtered population, currency-safe salary grouping, Company 360 links and real company hiring/attendance/joining summaries. Legacy report exports now share grid confidentiality restrictions.
- Reviewed CSV/XLSX imports for HR contacts and offer drafts; existing result imports are connected through the operational import workspace. Student/academic/company workflows are retained. Import previews reject duplicates, invalid references and silent overwrites.
- Password change with old-password validation, lockout and session revocation, login/logout audit, privacy-safe local access logging and dependency updates. PostgreSQL backup/isolated restore commands and reproducible load/query-plan scripts.
- Expanded Student intake/search/evidence modules are preserved and validated with the integrated permissions, migrations and test pipeline.

## Validation

- Full PostgreSQL suite: **99 passed** (272.35 seconds), including communications, draft dispatch, export revocation, academic notifications and the expanded intake/directory checks.
- Full Flutter suite: **45 passed**. Analyze: **no issues**. Release web build: **successful**.
- Fresh migration chain: **0014**, **112 tables including alembic_version** (111 application tables). Existing local database upgrades were additive. Generated OpenAPI contains 194 paths.
- Post-restart live checks passed for eight semesters/marks/summaries, professional edits, protected identity/certificate access, assistant restrictions, joined offer and three-round history, frozen shortlist/application persistence, all twenty grids, reviewed edits, shared layouts, private exports, local messages/inbox, consent, idempotency, real analytics and calendar joining milestones.
- Browser checks: officer department drill-down changed the real cohort from three students to one, custom report returned the three authorized students, synthetic in-app composition reached reviewed local queue, assistant controls omitted configuration/template administration, student unread count changed after Mark read, and student staff-analytics access was denied. Officer session restored.
- PDF exported through the real API, reopened/text-checked and rendered with Poppler for visual inspection. Formula-safe CSV and XLSX downloads were parsed; the large workbook contained exactly 20,001 rows including its header.
- Dependency scans: no known vulnerabilities in the rescanned installed Python environment after Pillow/pip updates; OSV returned no advisories for 113 hosted Pub dependencies. See PHASE_3_SECURITY.md for scope and limitations.

## Measured performance

Intel Core i5-12400F, 12 logical processors, 34,190,524,416 bytes RAM. Loopback HTTP timings include authorization, database and JSON. Read cases: two warmups, twenty samples, concurrency four. Login: ten sequential samples. Eligibility: ten sequential full-population recalculations. Application and scheduling samples created actual synthetic records. Background local workers remained enabled. Earlier mixed-load/stalled runs are not used as the final latency result.

- Login: p50 **66.65 ms**, p95 **125.95 ms** (10 samples).
- Student search: p50 **57.68 ms**, p95 **265.86 ms** (20 samples).
- Student 360: p50 **88.24 ms**, p95 **164.25 ms** (20 samples).
- Company search: p50 **53.67 ms**, p95 **58.92 ms** (20 samples).
- CGPA/name sorting: p50 **740.88 ms**, p95 **862.52 ms** (20 samples).
- Advanced academic/status filter: p50 **553.26 ms**, p95 **718.35 ms** (20 samples).
- Analytics aggregation: p50 **318.33 ms**, p95 **422.62 ms** (20 samples).
- Full 20k eligibility recalculation: p50 **11443.74 ms**, p95 **14731.69 ms** (10 samples).
- New application submission: p50 **30.37 ms**, p95 **94.27 ms** (16 samples).
- Interview scheduling: p50 **20.37 ms**, p95 **59.21 ms** (10 samples).
- Completed/downloaded 20,000-row XLSX: **4.578 seconds**, 467,046 bytes; 20,001 rows validated including header.
- Working database size at measurement: **584,036,835 bytes**, including other local QA institutions.

Synthetic fixture counts:
- students: 20,000.
- companies: 301.
- company_hr_contacts: 600.
- recruitment_drives: 109.
- student_applications: 21,096.
- student_interviews: 3,020.
- student_offers: 200.
- communication_deliveries: 2,048.
- student_semesters: 160,000.
- student_subjects: 160,000.
- student_subject_attempts: 160,000.

The analytics investigation found repeated eligibility snapshot scans, an external-merge sort over 100k evaluations and a pathological reused PostgreSQL generic prepared plan on skewed institution sizes. A covering index and aligned ordering remove the large disk sort; both eligibility counts share one query; analytics requests force a custom plan within their read-only transaction. Saved EXPLAIN evidence shows the covering Index Only Scan and an in-memory sort. Final analytics p95 was 422.62 ms; the earlier mixed-load run reached 29,904.24 ms and a subsequent reused-plan request timed out. Those earlier values are diagnostic evidence, not a clean before/after capacity comparison.

Full 20k eligibility remains a measured **14.7-second p95** operation. Academic sorting/filtering remain slower than indexed CRM search. These are local measurements, not production capacity guarantees or a sustained 60 FPS claim.

## Backup verification

Latest custom-format backup: 78,101,870 bytes. Isolated restore passed at migration **0014**, restored database size **554,455,523 bytes**. Verified counts: students 20,003, companies 304, student_applications 21,099, student_offers 201. The temporary database was removed; the working database was not overwritten. Private filesystem files require a separate protected backup.

## Remaining boundaries

- Email/WhatsApp use a fully labeled local adapter. Actual provider authentication, sender setup, sandbox delivery and external retry/reconciliation are unverified and cannot be enabled through this build. No claim of external delivery is made.
- Android SDK/emulator are present, but cmdline-tools are missing and assembleDebug fails with Gradle “Unable to establish loopback connection”. No Android runtime certification. iOS compilation/runtime requires macOS/Xcode and remains unverified on Windows.
- Screen-reader/device certification, production shared rate limiting, distributed workers, off-machine disaster recovery and configured malware scanning remain deployment requirements. The code has regression/security coverage; exhaustive penetration testing and every possible device/control combination are not claimed.
- The report builder materializes at most 50,000 source rows, previews 100 result rows and limits PDF to 1,000 rows/10 columns. Use the asynchronous grid export for routine large downloads. Calendar responses are bounded and display a narrowing notice when more remain.
- Eligibility analytics summarizes persisted snapshots, including historical rule versions; it does not recompute eligibility or imply all snapshots are current. Applications/shortlists still use the deterministic authoritative engine. See ANALYTICS_DEFINITIONS.md.
- All benchmark users were disabled again. Runtime credentials, backups, scan output and screenshots remain Git-ignored. Changes are local; no push/deployment was performed for this phase.

## Documentation

PHASE_3_GAP_ANALYSIS.md; COMMUNICATIONS_CONFIGURATION.md; ANALYTICS_DEFINITIONS.md; ROLE_PERMISSIONS.md; PHASE_3_EXCHANGE.md; BACKUP_RESTORE.md; PHASE_3_SECURITY.md; DATABASE_REFERENCE.md; openapi.json.
