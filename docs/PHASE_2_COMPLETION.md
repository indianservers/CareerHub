# Phase 2 — local completion and validation

Date: 29 October 2026. Scope: existing Flutter/FastAPI/PostgreSQL application, local development only. Phase 3 and production deployment were not started. Existing records and migrations 0001–0006 were retained.

## Delivered modules and screens

1. Inspected existing authentication, scoped permissions, Student 360, CRM, criteria versions, shortlists, exports and calendar; reused these services.
2. Drive management: academic year/batches, description, mode/venue/meeting, assigned officer/assistant, internal notes, draft editing, approval/publication validation, protected attachments and cancellation of pending interviews.
3. Eligibility: nested AND/OR criteria, verified/missing facts, active/accepted offers, application history, salary and institution policies, deterministic explanations, policy version in saved facts and batch restrictions. Missing facts remain pending rather than silently qualifying students.
4. Selection workspace: server filtering, nested expressions, configurable columns, numeric multi-sort, saved views, selected comparison and frozen shortlist snapshots. Selection filters carry into shortlists and exports. Opportunity and shortlist/member lists are paginated.
5. Applications: paginated/searchable officer and student views, versioned transitions, history, withdrawal and deadline/eligibility/policy revalidation. Invalid transitions and duplicate applications fail on the backend.
6. Rounds: ordered configurable assessment/interview rounds, rubric/max/pass marks, candidate selection, scheduling, results, human-approved progression, retained rejection history.
7. Attendance: present/late/absent/excused states, totals, actor/reason history, bulk preview/confirm, signed expiring single-use self-check-in bound to the student's appointment. The UI uses a pasteable code; native camera QR scanning is not included.
8. Evaluation: rubric validation, total scores, factual notes, confidential comments, immutable revisions and explicit officer release of comments. Scores do not automatically select candidates.
9. Calendar: linked interview events, student/interviewer/venue/resource conflicts, affected-candidate reschedule preview and confirmation. Rescheduling through either workspace updates the linked appointment/calendar entry.
10. Offers: multi-offer drafts, compensation components, approval, protected versioned official PDFs, release/view/accept/decline/expire/withdraw, joining history and optimistic versions. Student locking serializes concurrent acceptance and policy checks. Unreleased draft terms and letters are hidden from students.
11. Policies: versioned active institution rules for application/offer/acceptance limits, acceptance blocking, salary improvement, dream/super-dream allowances, company restrictions/cooling, and officer exceptions with reason/expiry.
12. Student timeline: company/application/assessment/interview/offer/joining history, distinct-company metrics and filtered paginated events, embedded in Student 360 and available in student navigation.
13. Officer dashboard: persisted recruitment KPIs, selected/placed/not-placed distinctions, per-currency package metrics, pending actions, recent activity and drill-down navigation.
14. Assistant workspace: daily applications, round schedules, attendance, evaluations, calendar, authorized reports and local communication drafts; protected officer-only policy, official offer and comment-release actions remain backend restricted.
15. Student experience: compact opportunities, applications, schedules, offers, confirmation before decisions, own timeline and protected downloads. Responsive widget tests cover 390, 768 and 1440 pixel widths.
16. Bulk operations: persisted preview, explicit confirmation, actor-scoped idempotency, expiry, authorization, version snapshots, transaction rollback and per-row outcomes for application states, schedules, attendance, results import and offer preparation. CSV result templates and CSV/XLSX import preview are functional.
17. Reports: company, department, batch, eligible/applied, conversion, attendance, round results, selection, offers issued, accepted offers, placed, not placed and package bands. Filtered paginated views and authorized CSV/XLSX downloads omit confidential evaluation comments. Placed counts use distinct students; package calculations avoid summing multiple offers or averaging currencies together.
18. Database/API: additive migrations 0007 and 0008, scoped foreign keys, constraints and indexes; current application metadata contains 99 tables (100 including alembic_version), with 138 API paths. Fresh migration verification succeeded.
19. Performance: measured below on an isolated 20,000-student synthetic institution. Flutter candidate lists use server pagination.
20. Security: backend enforcement for own-record access, institution boundaries, officer/assistant/student capabilities, confidential fields, official letters, signed attendance, transitions and bulk jobs; executed regression coverage below.
21. End-to-end: complete synthetic three-round recruitment and offer/joining scenario, followed by service restart and persisted-data verification.
22. Delivery: this report, updated README/startup commands, database reference and OpenAPI snapshot.

## API and migration reference

All new operational routes use `/api/v1/lifecycle`. Families include `/catalog`, `/rounds`, `/applications` and status/withdraw, `/interviews` with scheduling/attendance/evaluation/progress/reschedule/check-in, `/evaluations/{id}/release-comments`, `/policies`, `/policy-exceptions`, `/offers` with status/letter/view/decision/joining, `/bulk/preview` and confirmation, `/results/template` and `/results/import-preview`, `/students/{id}/timeline`, protected drive attachments, `/reports/{kind}`, `/dashboard` and `/communications` with officer preparation.

Full methods, payload schemas and existing endpoint extensions are in [OpenAPI](openapi.json). Live reference: http://localhost:8018/docs. [Database reference](DATABASE_REFERENCE.md) lists current schema. Migration 0007 adds lifecycle columns/tables and backfills legacy rows; 0008 adds communication drafts and integrity/performance indexes. Frozen SQL keeps historical migrations independent of future model changes.

## Executed validation

- Backend: 63 PostgreSQL tests passed. Includes prior Student 360/CRM/eligibility coverage plus complete round/offer flow, own-record and tenant isolation, assistant restrictions, expired/withdrawn/unreleased offer privacy, concurrent acceptance, policy exceptions, calendar synchronization/conflicts, single-use check-in, bulk rollback/idempotency/stale/cross-drive checks, advanced filters/exports, results import/template and communication authorization.
- Flutter: analyzer clean; 21 tests passed, including populated student/officer operational screens at phone/tablet/desktop widths. Web release build succeeded.
- Fresh database migration: upgrade through 0008 succeeded; 100 tables including migration bookkeeping.
- Live HTTP scenario: `scripts/live_phase2_e2e.py` created a synthetic company/HR, drive with two roles, evaluated eligible/ineligible students, froze and exported a shortlist, rejected ineligible application, applied as eligible student, closed applications, scheduled aptitude/technical/HR rounds, recorded attendance/results and human progression, drafted/uploaded/approved/released an offer, accepted as its student, and recorded joining. It also checked assistant restrictions, private feedback, all 13 report types, timeline and dashboard.
- Persisted synthetic timeline: one company applied/attended, one assessment, two interviews, three cleared rounds, one received/accepted offer and one joined company. All are stored records, not mockup counters. External messages sent: zero.
- Restart persistence: the live script rechecked the joined offer, three-round timeline and reports after API restart. Runtime evidence: `.runtime/phase2-e2e.json`.
- Browser: real synthetic officer dashboard, three persisted interview results and offer history/letter controls inspected. Screenshots are in `.runtime/phase2-dashboard.jpg`, `.runtime/phase2-interviews.jpg` and `.runtime/phase2-offer-history.jpg`. Role/viewport coverage beyond these browser views is automated, not device certification.
- Android build was attempted and failed with Gradle `Unable to establish loopback connection`; Android command-line tools are also missing locally. No APK/device pass is claimed. iOS compilation requires macOS and was not executed.

## Measured performance

20,000 synthetic students, 160,000 semester records, 20,000 applications and 2,000 attendance rows in a separate institution. Direct async database/service timings exclude HTTP transport and authentication; these are local measurements, not production guarantees.

- Application search, first 20 rows: 0.205 seconds, 3 queries.
- Dashboard aggregation: 0.081 seconds, 16 queries.
- Attendance preview, 2,000 rows: 0.632 seconds, 15 queries.
- Attendance commit, 2,000 rows: 0.542 seconds, 13 queries; 2,000 successes, zero failures.
- Eligibility, 20,000 students and six conditions: 6.499 and 5.875 seconds, 17 queries each; 8,782 eligible, 11,218 ineligible, zero pending in this complete fixture.
- Persisted eligibility plus 120,000 explanation rows: 17.553 seconds, 141 queries; first 20 eligible results: 0.117 seconds.

Reproducible scripts: `scripts/benchmark_phase2.py`, existing eligibility benchmark scripts. Raw results remain in ignored `.runtime/phase2-benchmark.json`, `.runtime/eligibility-benchmark.json` and `.runtime/persisted-eligibility-benchmark.json`.

## Startup and verification

Use the [README](../README.md) for fresh installation and existing local startup. Apply migrations before starting: `.venv\Scripts\python -m alembic -c backend/alembic.ini upgrade head`. Build Flutter web with `--dart-define=API_BASE_URL=http://localhost:8018/api`, then run `scripts/start-local.ps1`. Open http://localhost:5188; generated private credentials remain in `.runtime/access.txt`. Synthetic role credentials are separately stored in `.runtime/phase-test-accounts.json` and are not committed.

Backend regression: `.venv\Scripts\python scripts/test_postgres.py`. Fresh migration check: `scripts/check_migrations.py`. Live lifecycle/persistence: `scripts/live_phase2_e2e.py`. In `frontend`, run `flutter analyze`, `flutter test` and `flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api`.

## Known limits and Phase 3

Report date filters define the application cohort; they are not independent event-time filters for every report. Timeline date/status filters apply to events, while summary metrics cover the selected student/company. Bulk jobs accept at most 2,000 rows; report exports at most 50,000. Catalog reference dropdowns currently cap 200 drives and 1,000 rounds/roles; primary operational lists are paginated. Large institutions may require searchable catalog endpoints and background eligibility persistence (the 17.553-second measurement is a concrete optimization target).

Communication drafts and notification outbox events are local preparation only. SMTP/WhatsApp/SMS delivery, provider retries/receipts, recruiter portal, advanced/custom analytics, automation and final production hardening remain Phase 3. No provider delivery or production deployment was attempted.

PDF structural/active-content validation and private authorization are active; malware scanning needs configured `MALWARE_SCANNER`, which is not installed locally. Native signing/device tests, macOS iOS compilation, durable distributed workers, shared rate limiting, backups/restore drills and institution acceptance testing remain deployment prerequisites. No production readiness certification is implied.
