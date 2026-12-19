# CampusHub · PlacementOfficer

Flutter Web/mobile, FastAPI and PostgreSQL placement management system. Student 360, recruitment lifecycle, local communications, notifications, analytics and custom reports are integrated locally. No production deployment.

Current additions and deployment requirements: [Module completion](docs/MODULE_COMPLETION.md). This includes atomic company/HR onboarding, broader search/reporting, scheduled reports, authenticator MFA, configurable provider transports and encrypted recovery tooling. External sending remains disabled by default.

## Open and start

- Application: http://localhost:5188
- API reference: http://localhost:8018/docs
- Start: `./scripts/start-local.ps1`
- Initial officer: `officer@campus.local`; password in `.runtime/access.txt`.
- Synthetic QA accounts: `.runtime/phase-test-accounts.json`.

The original Your Institution workspace is separate from SYNTHETIC-QA and SYNTH-BENCH-20K. Runtime files/secrets are ignored by Git. PostgreSQL listens on loopback port 55434. Set `PG_BIN` to your PostgreSQL binaries; this machine uses `C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin`. Flutter is at `C:\tools\flutter\bin`. Use localhost consistently for web/API refresh cookies.

## Quizzes

After college setup, open **Quizzes** in the workspace. **Practice** offers generated questions and timed practice. **Published mocks** lists the institution's officer-created quizzes. **My history** stores submitted results and answer reviews across sign-ins. In-progress answers remain in the browser until submission.

Officers with `admin.write` can open **Question banks**, create a bank, and add questions with four options, one correct answer and an optional explanation. Choose **Publish mock** to set a title, question count (1–200, up to the bank size) and time limit (1–240 minutes). There is no application quota on banks, publications or retries. Each attempt samples from the bank as it was at publication. Withdraw a mock to stop new attempts while preserving reviews.

Published mocks are graded on the server. Submissions received more than 15 seconds after the deadline count as skipped. Generated practice uses client-provided questions and should be treated as self-assessment.

Under **Question banks**, choose **Import Excel** on the destination bank. Download the template, fill the Questions sheet with up to 1,000 rows per .xlsx file (5 MB maximum), and use A–D as the answer key. Review the preview and confirm. Any invalid row or duplicate question with the same options blocks the whole upload.

Under **Performance**, officers can search by name or roll number and select a student to review submitted attempts. Filter by a specific mock, including withdrawn mocks, or view self-practice separately. A mock ranks each student by their highest percentage. Overall rankings average those best percentages across attempted mocks only. Equal scores share a rank. The average column includes all attempts. Excel exports include every student in the selected quiz filter regardless of text search, with separate summary and attempt sheets.

## Implemented

- Shared-domain college and student signup with email verification, approval queues,
  platform college administration and stronger institution isolation. See
  [multi-tenant upgrade and rollout](docs/MULTI_TENANT_UPGRADE.md).

- Ruhi Bot and AI Resume Analyzer: student profile resume upload, officer review across 14 areas, saved version-aware reports and a bottom-right NLP chat assistant. Configure an LLM to enable generation; see [setup and boundaries](docs/RUHI_BOT.md).

- Role-based authentication, institution isolation, rotating refresh sessions, field policies and audit history.
- Typed Student 360, qualifications, eight semesters, subjects, attempts, backlog history, configured academic calculations, professional records, corrections, private document versions and profile photos.
- Linked 12-sheet import preview/commit, duplicate protection, explicit partial mode and authorized exports.
- Company CRM, multiple HR contacts, logos, activity, saved filters, import/export and job openings.
- Five-step drive wizard, publication/lifecycle, nested eligibility builder, rule versions/templates, deterministic explanations and eligible/ineligible/pending results.
- Saved eligibility views, selected comparison, frozen shortlists and private asynchronous CSV/XLSX export jobs/templates.
- Month/week/day/agenda calendar, resources, conflict checks and affected-student reschedule preview/confirmation.
- Student opportunities, revalidated applications, duplicate protection and controlled status history.
- Configurable interview rounds, assessment rubrics, conflict-aware schedules, attendance/history, signed single-use check-in and human-reviewed progression.
- Secure offer drafts, approval/release, private versioned letters, student decisions, concurrent acceptance safeguards and joining.
- Versioned placement policies/exceptions, transactional bulk preview/confirm, student timelines, operational KPIs and 13 scoped CSV/XLSX reports.
- Local communication drafts and pending notification events; no external delivery.

See the current [Phase 2.A eligibility and selection report](docs/PHASE_2A_COMPLETION.md), [Phase 2 completion and validation report](docs/PHASE_2_COMPLETION.md), [Phase 1.A requirement audit and fixes](docs/PHASE_1A_RECHECK.md), [original A/B delivery report](docs/PHASE_1A_1B_COMPLETION.md), [database reference](docs/DATABASE_REFERENCE.md) and [OpenAPI snapshot](docs/openapi.json).

The Phase 1.A recheck adds independent semesters for multiple degrees, dated academic gaps, a working Academic Review queue, computed semester summaries, searchable/sortable profile sections, readable relationship labels, current subject marks, detailed placement history, CSV target-sheet selection and CSV/XLSX export scope. Replacing certification evidence resets linked approvals.

## Fresh installation

For a native GitHub-to-DigitalOcean deployment on a shared 1 GB Ubuntu Droplet, see [DigitalOcean native deployment](docs/DIGITALOCEAN_NATIVE.md). It includes GitHub-built releases, systemd/Nginx, a dedicated PostgreSQL cluster, migrations, private credentials and local encrypted backups. Live deployment is disabled until server details and GitHub secrets are configured. Production capacity still requires server-side acceptance.

Install Python 3.12+, Flutter and PostgreSQL. Create a database/user, copy `.env.example` to `.env`, and set a private DB URL and random JWT secret of 32+ characters.

```powershell
python -m venv .venv
.\.venv\Scripts\python -m pip install -r backend/requirements.lock.txt
.\.venv\Scripts\python -m alembic -c backend/alembic.ini upgrade head
.\.venv\Scripts\python scripts/bootstrap.py
.\scripts\start-backend.ps1
```

In another terminal:

```powershell
cd frontend
flutter pub get
flutter run -d web-server --web-port 5188 --dart-define=API_BASE_URL=http://localhost:8018/api
```

For static serving, build with `flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api`; startup serves `frontend/build/web` on 5188.

## Verification

```powershell
.\.venv\Scripts\python scripts/test_postgres.py
.\.venv\Scripts\python scripts/check_migrations.py
.\.venv\Scripts\python scripts/live_phase_e2e.py
.\.venv\Scripts\python scripts/smoke_operations_helpers.py
.\.venv\Scripts\python scripts/live_student360_recheck.py
.\.venv\Scripts\python scripts/live_phase2_e2e.py
.\.venv\Scripts\python scripts/live_selection_2a.py
cd frontend
flutter analyze
flutter test
flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api
```

The PostgreSQL runner recreates only the dedicated `placement_test` schema. Live scripts require synthetic fixtures from `scripts/seed_phase_fixtures.py`. Optional benchmark scripts create substantial data in a separate synthetic institution.

## Boundaries

External email/WhatsApp delivery, recruiter portal and Phase 3 analytics/automation remain future work. Native layouts have widget coverage; Android packaging failed locally with a Gradle loopback error and iOS requires macOS. No device certification.

PDF structure/active-content checks and private access are implemented. Malware scanning is optional in all environments: without `MALWARE_SCANNER`, accepted uploads are recorded as `not_configured`. This is the selected policy for the 1 GB Droplet; structural validation does not establish that a file is malware-free. If a scanner is configured, detections, errors and timeouts reject the upload. Student workbook import accepts 10,000 rows; full Student 360 export accepts 1,000 students. Eligibility exports use separate jobs.

Before production configure HTTPS/secure cookies/exact CORS, least-privilege DB access, backups of DB and private files, shared rate limiting, durable workers and provider delivery. Password reset currently uses a development-only private outbox. No production deployment was performed.

## Phase 2.B — Enterprise DataGrid

The primary 20 modules and 13 report datasets now share a typed TrinaGrid framework with SQL sorting/filtering, grouped counts, saved column layouts, stable selection, reviewed edits and private exports. Responsive navigation, mobile cards, student quick panels and command search are included.

- [Completion, test results and measured limits](docs/PHASE_2B_COMPLETION.md)
- [Library and licensing decision](docs/DATAGRID_DECISION.md)
- [Framework API and integration](docs/PLACEMENT_DATAGRID_API.md)
- Live acceptance: `.venv/Scripts/python scripts/live_grid_2b.py`
- Optional isolated synthetic benchmark: `.venv/Scripts/python scripts/benchmark_grid_2b.py`
- Browser frame instrumentation: `/grid-performance`

Migration head is 0010. Phase 2.B validation: 75 backend tests, 34 Flutter tests, clean analyze and successful web build. Full academic sorting remains slower than basic indexed search; sustained 60 FPS and native device certification are not established. See the completion report for actual measurements.

## Phase 3 — Local integration

Communication center, user notification inbox, consent/opt-out, reusable templates, local outbox processing, analytics, custom reports/PDF, operational HR/result/offer imports and isolated backup verification are now integrated. External delivery remains disabled; preview statuses are explicit. No production deployment.

- [Repository audit](docs/PHASE_3_GAP_ANALYSIS.md)
- [Communication configuration](docs/COMMUNICATIONS_CONFIGURATION.md)
- [Roles and permissions](docs/ROLE_PERMISSIONS.md)
- [Imports and report templates](docs/PHASE_3_EXCHANGE.md)
- [Backup and restore](docs/BACKUP_RESTORE.md)
- [Security checks](docs/PHASE_3_SECURITY.md)
- Live acceptance: `.venv/Scripts/python scripts/live_phase3_e2e.py`
- Expanded synthetic load: `.venv/Scripts/python scripts/benchmark_phase3.py`
- Read-only SQL plans: `.venv/Scripts/python scripts/profile_analytics.py`

Use the generated current migration head (`alembic ... upgrade head`) and `scripts/check_migrations.py`, which discovers the head rather than hardcoding a phase revision. Student intake/search modules use the same migration and field-policy validation pipeline. Full 20k eligibility recalculation, native tooling and external-provider limits are documented in the completion report.

For final acceptance evidence and measured p50/p95 results, see [Phase 3 completion](docs/PHASE_3_COMPLETION.md). KPI semantics and snapshot coverage are defined in [Analytics definitions](docs/ANALYTICS_DEFINITIONS.md).

Final Phase 3 validation: **99 backend tests, 45 Flutter tests**, clean analysis and successful web build. Fresh migrations and isolated restore passed through revision 0014. External sending is disabled; native tooling limits remain documented.
## Student workspace UI

See [Student management workspace](docs/STUDENT_WORKSPACE_UI.md) for the six views, reviewed verification and exports, permissions, validation and measured 20,000-student performance limits.

## Current UI and security audit

See [UI/UX checks 1–100](docs/UI_UX_100_CHECKS.md) and [security checks 101–200](docs/SECURITY_101_200_CHECKS.md) for implemented changes, measured regression evidence, PostgreSQL service-role provisioning and remaining production release gates. Run `.venv/Scripts/python scripts/validate_security.py` for isolated PostgreSQL regressions. Production requires separately provisioned database credentials and verified TLS; local single-account development is not production acceptance.

See [Tabbed detail layouts](docs/TABBED_DETAIL_LAYOUTS.md) for Student 360, company/drive/settings tabs, navigation state, read-only Student profile rules, reference mockups and verification evidence.

College cloud storage is available under Settings → Files & Storage, managed only by that college’s placement officers. See [Cloud storage setup and verification](docs/CLOUD_FILE_STORAGE.md) for Google Drive, OneDrive, Box, Dropbox, private OAuth configuration and explicit legacy migration.

New resumes and official offer letters always use the placement officer’s connected Google Drive account. See [Google Drive placement documents](docs/GOOGLE_DRIVE_STORAGE.md) for migration 0037, OAuth setup, ID-based folders, private previews, retained versions and administrator setup.

## Placement Intelligence and company fit

Phase 3 adds approved hiring requirements, deterministic student eligibility, evidence-based skill alignment, saved shortlists, company fit, skill-gap drilldowns and authorized exports. See [Placement Matching runbook](docs/PLACEMENT_MATCHING.md) for routes, migration `0024`, optional server-side AI setup and labeled local demo instructions.

Phase 4 outreach, approvals, internal meetings, candidate exports, watches and analytics: [Connected Outreach runbook](docs/CONNECTED_OUTREACH.md).

All file import workflows provide matching CSV/Excel templates: [Import templates](docs/IMPORT_TEMPLATES.md).

## Recruitment calendar workspace

Hourly day/week and resource views, private saved views, academic blackouts, dependency/buffer validation, reviewed batch interviews, recruiter booking links, readiness and live attendance, recurring activities, ICS transfer and optional Google/Outlook publication are documented in [Calendar workspace](docs/CALENDAR_WORKSPACE.md). Run `scripts/test_calendar_postgres.py` for isolated calendar/lifecycle PostgreSQL regressions.


### Public College TPO trials

`/signup` accepts College TPO applications only. Email verification and platform
Super Admin approval are required before login. Approval creates a separate empty
college with the existing tenant-scoped officer administrator role, never the
platform administrator role. Its config records `subscription_status=trial` and
`trial_started_at`; signup collects no payment and performs no automatic purchase.
Trial expiry and billing are not implemented.

Set `ONBOARDING_ENABLED=true` to accept applications (the default), and keep
`STUDENT_ONBOARDING_ENABLED=false` to block public student applications at the API.
Existing installations may override these defaults in their environment.
Production signup requires configured verification email delivery. The platform
approval screen also supports suspension/closure of a college's access.

TPO applications collect official institute email/phone, campus address, city,
state, six-digit Indian PIN code, point of contact designation/mobile and
principal name/email/phone. Website is optional. These records are kept privately
with the application for platform approval review, including after approval;
they are excluded from public receipt status and college lookup responses.
Existing applications remain reviewable without retroactively requiring fields.
Apply migration `0038_tpo_professional_details` before starting the updated API.
