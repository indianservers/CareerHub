# CampusHub · PlacementOfficer

Flutter Web/mobile, FastAPI and PostgreSQL placement management system. Student 360 (Phase 1.A) and company/drive/eligibility operations (Phase 1.B) are implemented locally. No Phase 1.C or production deployment.

## Open and start

- Application: http://localhost:5188
- API reference: http://localhost:8018/docs
- Start: `./scripts/start-local.ps1`
- Initial officer: `officer@campus.local`; password in `.runtime/access.txt`.
- Synthetic QA accounts: `.runtime/phase-test-accounts.json`.

The original Your Institution workspace is separate from SYNTHETIC-QA and SYNTH-BENCH-20K. Runtime files/secrets are ignored by Git. PostgreSQL listens on loopback port 55434. Set `PG_BIN` to your PostgreSQL binaries; this machine uses `C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin`. Flutter is at `C:\tools\flutter\bin`. Use localhost consistently for web/API refresh cookies.

## Implemented

- Role-based authentication, institution isolation, rotating refresh sessions, field policies and audit history.
- Typed Student 360, qualifications, eight semesters, subjects, attempts, backlog history, configured academic calculations, professional records, corrections, private document versions and profile photos.
- Linked 12-sheet import preview/commit, duplicate protection, explicit partial mode and authorized exports.
- Company CRM, multiple HR contacts, logos, activity, saved filters, import/export and job openings.
- Five-step drive wizard, publication/lifecycle, nested eligibility builder, rule versions/templates, deterministic explanations and eligible/ineligible/pending results.
- Saved eligibility views, selected comparison, frozen shortlists and private asynchronous CSV/XLSX export jobs/templates.
- Month/week/day/agenda calendar, resources, conflict checks and affected-student reschedule preview/confirmation.
- Student opportunities, revalidated applications, duplicate protection and status history.

See the current [Phase 1.A requirement audit and fixes](docs/PHASE_1A_RECHECK.md), [original A/B delivery report](docs/PHASE_1A_1B_COMPLETION.md), [database reference](docs/DATABASE_REFERENCE.md) and [OpenAPI snapshot](docs/openapi.json).

The Phase 1.A recheck adds independent semesters for multiple degrees, dated academic gaps, a working Academic Review queue, computed semester summaries, searchable/sortable profile sections, readable relationship labels, current subject marks, detailed placement history, CSV target-sheet selection and CSV/XLSX export scope. Replacing certification evidence resets linked approvals.

## Fresh installation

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
cd frontend
flutter analyze
flutter test
flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api
```

The PostgreSQL runner recreates only the dedicated `placement_test` schema. Live scripts require synthetic fixtures from `scripts/seed_phase_fixtures.py`. Optional benchmark scripts create substantial data in a separate synthetic institution.

## Boundaries

External email/WhatsApp, full interview/offer/joining operations, recruiter portal and advanced analytics are future work. Native layouts have widget coverage; Android packaging failed locally with a Gradle loopback error and iOS requires macOS. No device certification.

PDF structure/active-content checks and private access are implemented; malware scanning requires configured `MALWARE_SCANNER` (none installed locally). Student workbook import accepts 10,000 rows; full Student 360 export accepts 1,000 students. Eligibility exports use separate jobs.

Before production configure HTTPS/secure cookies/exact CORS, least-privilege DB access, backups of DB and private files, shared rate limiting, durable workers and provider delivery. Password reset currently uses a development-only private outbox. No production deployment was performed.
