# Phase 1.A and 1.B completion report

This records the initial delivery. The subsequent [Phase 1.A recheck](PHASE_1A_RECHECK.md) supersedes its student-workflow status, migration counts and regression results.

29 October 2026. Local implementation and verification; no Phase 1.C or production deployment.

## Database and API

86 application tables plus Alembic's version table use native UUIDs, institution ownership, foreign keys and exact numeric academic/compensation fields. See the generated [database reference](DATABASE_REFERENCE.md) and [OpenAPI snapshot](openapi.json), documenting 99 API paths. Interactive documentation: http://localhost:8018/docs.

- 0001: frozen initial schema; 0002: password reset support.
- 0003: typed Student 360, attempts/backlogs, document versions/access, field policies, corrections and imports. Old JSON retained privately as migration evidence.
- 0004: CRM/jobs, rule versions/evaluation explanations, shortlists, calendar/rescheduling and export jobs.
- 0005: company website uniqueness and drive approval provenance.

The local database and a fresh migration smoke database reached 0005 with 87 total tables. Main API namespaces are `/api/v1/students`, Student 360 schema/reference/document/exchange routes and `/api/v1/operations` for companies, contacts, jobs, drives, rules, evaluations, shortlists, calendar, opportunities, applications and exports.

## Working workflows

Student 360 covers typed identity/admissions, contacts/guardians/emergency contacts/addresses, school/diploma qualifications, degrees, semesters, subjects, attempts, skills, certifications, projects/members, internships, work experience, languages, achievements, extracurricular activity and training. Academic summaries use configured grading rules and preserve failed attempts after clearance. Missing data is not silently zero. Academic edits reset verification. The Flutter workspace groups profile, academics, professional records, documents, placement, activity and corrections.

Backend policies enforce student ownership, field allowlists and explicit assistant grants. Document versions, verification and access history are private. Linked 12-sheet workbook preview rolls back; commit supports validated partial mode and idempotency. Photo upload validates and normalizes image bytes.

Company CRM supports multiple HR contacts, logos, relationship history, saved search/filter views, import/export and job openings with salary/eligibility requirements. The five-step drive wizard links company, HR, coordinator, jobs, custom criteria and schedule transactionally. Publication validates job availability and records approval/status history. Cancellation cancels calendar events.

Eligibility uses bounded nested AND/OR expressions and field/operator whitelists, immutable versions and templates. Eligible/ineligible/pending evaluations persist facts and per-condition explanations. The UI supports search/filter/sort/pagination, saved views, selected comparison and frozen shortlists. Export jobs freeze selected/filtered evaluation IDs, restrict columns, maintain audit history and private files, and expire after 24 hours. Preview counts are available before publication.

Calendar has month/week/day/agenda views, mobile agenda fallback and resource creation. Venue/resource/coordinator/shared-student overlaps are checked. Rescheduling previews affected students/HR/conflicts and rechecks concurrency before confirmation. No external notifications are sent.

Students can view published opportunities and eligibility reasons, submit revalidated applications, and inspect persisted status. Duplicate/racing submissions are rejected. Officers can update status with history.

## Validation

- PostgreSQL backend regression: **40 passed**, final run 104.13 seconds.
- Flutter analyzer: no issues. Responsive/session/widget tests: **14 passed**, covering 390, 768 and 1440 pixel layouts.
- Flutter release web build succeeded.
- Fresh migration smoke check succeeded through 0005.
- Live synthetic scenario passed: company, two HR contacts, Software Engineer opening, published drive, eligibility/explanations, template, shortlist, XLSX content validation, aptitude-test scheduling/rescheduling, assistant restrictions, eligible application, duplicate rejection and ineligible rejection.
- Restarted backend and reran live scenario: records and application persisted.
- Additional live smoke checks passed for count preview, private saved eligibility views and persisted two-student comparison.
- Security coverage includes institution boundaries, role restrictions, assistant grants, protected document/export fields, invalid expressions/input, racing applications, calendar conflicts and stale-version writes.

All fixture records are synthetic and isolated from the initial institution. Reproduction commands are in the README. Local credentials are in ignored `.runtime/access.txt` and `.runtime/phase-test-accounts.json`.

## Measured performance

Synthetic dataset: 20,000 students, 160,000 semesters, 160,000 subjects, 160,000 attempts and 40,000 qualifications.

- Fact retrieval and six-condition evaluation: **6.745 s** and **6.589 s**, 16 queries each; excludes persistence/export writes.
- Full evaluation with 20,000 snapshots, 120,000 explanation details and commit: **18.149 s**, 139 queries.
- First eligible-results server page, 20 rows: **0.066 s**.
- Outcome: 8,782 eligible, 11,218 ineligible, zero pending for this complete dataset.

These are local measurements, not production latency guarantees. Raw results: `.runtime/eligibility-benchmark.json` and `.runtime/persisted-eligibility-benchmark.json`.

## Remaining limitations

- Android debug packaging was attempted and failed in Gradle with `Unable to establish loopback connection`; command-line SDK tools also need setup. No native device validation. iOS build/signing requires macOS.
- External email/WhatsApp providers are not configured/tested. Password reset uses a development-only file outbox.
- Malware scanning is optional/configurable; no scanner is installed locally. Structural PDF/active-content validation is active.
- Full interviews/assessments, offers/joining, recruiter portal, advanced reporting and notifications remain later phases. Supporting models do not imply completed workflows.
- Calendar advanced department/HR filters accept identifiers; some form/filter presentation can be polished further. Some drive dates display stored ISO timestamps.
- Compatibility endpoints remain alongside typed v1 APIs used by new screens. Student workbook import is capped at 10,000 rows; full Student 360 export at 1,000 students. Eligibility exports use a separate asynchronous flow.
- Export jobs run inside the API and resume queued/processing work on startup. Production needs a shared durable worker/queue and limiter, HTTPS, backups, least-privilege credentials and operational review.

Start with `./scripts/start-local.ps1` and open http://localhost:5188.
