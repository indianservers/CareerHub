# Phase 2.A — Advanced eligibility and selection

Local delivery, 29 October 2026. This extends the existing Phase 1.A, 1.B and Phase 2 modules. No deployment or Phase 2.B work was started.

## Completed workflow

Select a company/job role in Drives → open its criteria → edit and preview → finalize a rule version → calculate saved results → filter/review → create a draft shortlist → finalize or obtain officer approval → preview/export candidates → approve/publish the drive → student applies → officer manages valid application transitions.

Existing CRM, academic calculations, rule evaluator, policies, saved views, exports and application state machine were reused. The audit found missing live counts in the criteria editor, incomplete shortlist governance and template archival, a card-only desktop result view, and repeated queries in the student portal. These were extended rather than recreated.

## Features and screens

- **Criteria studio:** draggable field palette, rule canvas, drag reordering, nested AND/OR, condition removal and live matching summary. At narrow widths the palette collapses above the canvas. Requests debounce for 550 ms; editing cancels the old request, clears its totals, and rejects obsolete responses using an edit sequence.
- **Live matching:** actual eligible/ineligible/incomplete totals, percentage, department counts and changes from the selected saved version. Response includes baseline rule version, expression fingerprint, fact snapshot fingerprint and evaluation timestamp. Unsaved previews never overwrite stored evaluations or frozen shortlists.
- **Exact academic facts:** existing configured decimal grading/attempt policies remain in use. Backlog attempts are now a criterion. Missing information and existing records awaiting verification have separate explanation states. Unverified certificates/internships remain incomplete, rather than silently satisfying rules. Three-valued nested logic remains deterministic.
- **Templates:** existing save/load/edit/version/restore/compare, plus explicit cloning with company provenance and source-version audit, author/time in the editor, officer archive/restore, archived-template edit protection and exclusion from load pickers. Templates can be reused for company/job-role recruitment criteria without rewriting old shortlist versions.
- **Desktop result grid:** compact rows, authorized profile photos, configurable columns, resize handles, a fixed header above its scrollable page, selection, server sort, explanation/profile actions. Existing compact expandable cards remain on mobile. Advanced filters are visibly separate from official company criteria; the result heading distinguishes filtered count from population eligibility.
- **Saved views and filtering:** existing nested filter expressions, search, department/batch filters, multi-sort and saved column/filter presets continue through shortlist/export selection. Client lists load one page, rather than 20,000 students.
- **Shortlists:** named draft/finalized snapshots, paginated membership, bulk additions, removal reasons, version-checked finalize/approve/reopen, officer-only approval/reopening, reason-required reopening, history and membership comparison. Reopening preserves snapshots and events while invalidating prior approval. Finalized membership is locked.
- **Explicit exceptions:** only an officer can include ineligible/incomplete candidates, with a recorded reason and actor. The original evaluation outcome remains unchanged. The member is marked as an override; exports force inclusion-status, original outcome and reason columns so exceptional candidates cannot appear ordinarily eligible.
- **Exports:** selected/all-matching/frozen-list CSV and XLSX, ordered/reorderable columns, company templates, read-only preview followed by confirmation, row count, asynchronous worker, processed-row progress, audit records and private authenticated downloads expiring after 24 hours. Confirmation validates the evaluation/column selection fingerprint. Sensitive columns are rejected; personal contacts require officer authorization; formula-like values are escaped.
- **Publishing:** officer authorization, company/job role/current finalized criteria, HR contact, dates and recruitment process validation. Both wizard publication and later approval/opening enforce the process requirement. Publishing records events and does not deliver messages.
- **Student opportunities:** searchable All/Eligible/Applied/Data Incomplete views with true counts, role details, compensation, locations, process, deadlines, application state and explanations. Facts, metadata, rules, locations and application histories are loaded in batches; there is no per-role fact reload. The client receives one result page.
- **Applications:** server rechecks identity, active student, deadline, role, exact rule, verification and policy. Student/drive locks and the unique application constraint prevent races. A persisted student-scoped idempotency key supports retries; a different-key duplicate returns conflict. Existing withdrawal, actor/time history and valid bulk status transitions remain intact.

## Database and API

Additive migration **0009_selection.py**, after 0008: template archive timestamp, shortlist record version/approval actor/time, explicit member override metadata, `recruitment_shortlist_events`, application submission-key uniqueness and export processed count. Fresh migration verification: revision 0009, 101 tables including alembic_version (100 application tables).

New routes, under `/api/v1/operations`:

- `POST /rule-sets/{id}/preview`
- `POST /rule-sets/{id}/clone`
- `POST /rule-sets/{id}/archive`
- `POST /shortlists/{id}/action`
- `POST /shortlists/{id}/add`
- `GET /shortlists/{id}/history`
- `GET /shortlists/{id}/compare/{other}`

Extended routes: version history includes ruleset metadata; evaluated students include population counts; exports accept read-only preview and expected selection fingerprint; application submission accepts idempotency keys; opportunities accepts search/view filters and returns counts/locations/rule version. Existing version creation, evaluation/explanations, saved filters, shortlists, export jobs/downloads, drive publication and status/history routes remain in use. See [OpenAPI](openapi.json) and [database reference](DATABASE_REFERENCE.md).

## Validation

- Full local PostgreSQL suite: **69 tests passed**; includes prior lifecycle/security regression plus six Phase 2.A cases covering live snapshot/delta correctness, invalid rules, template archive/clone/restore, shortlist approval/reopening/stale edits/history/comparison, override isolation, CSV/XLSX contents, sensitive-column denial, read-only export preview/stale fingerprint, idempotent retries and concurrent same-key submissions.
- Flutter: **25 tests**, including three viewport tests for the populated studio/grid and an obsolete-response test that completes requests in reverse order. Analyzer was clean and the release web build succeeded.
- Fresh migrations were executed against a newly created local database, not inferred from metadata.
- Live HTTP acceptance (`scripts/live_selection_2a.py`): **one eligible, one ineligible and one incomplete student**; rule preview/explanations, company template clone, additional filtering, draft/approval, XLSX and CSV download inspection, drive approval/publication, eligible application, same-key retry, different-key duplicate rejection, ineligible rejection and assistant export/admin restrictions. External messages sent: zero.
- The live script's restart mode verifies persisted shortlist approval/membership and application. Evidence is in ignored `.runtime/phase2a-e2e.json`.
- Existing Phase 2 recruitment/interview/offer workflows remain under regression coverage; this subphase does not claim a new native device test.

## Performance

`scripts/benchmark_selection_2a.py` measured the isolated 20,000-student fixture against local PostgreSQL. These are direct async service/database timings, excluding HTTP/authentication. The final measurement overlapped regression testing, so it includes local machine contention. Raw results: `.runtime/phase2a-benchmark.json`.

- Eligibility: **11.029 s**; 8,782 eligible, 11,218 ineligible, zero incomplete in the fully populated benchmark fixture.
- Search, first 20 results: **0.766 s**.
- Advanced numeric filter, first 20 of 4,601 matches: **0.854 s**.
- Pagination, page 100: **1.004 s**.
- Re-evaluate and freeze an 8,782-student shortlist: **20.204 s**. Snapshot, explanation and member inserts now use bounded SQL batches within one transaction.
- Completed 8,782-row CSV: **1.745 s**; XLSX: **3.153 s**. Worker ready state and expected stored row counts were verified. Earlier figures from a refused inactive-worker invocation were discarded.
- Sixteen concurrent applications: **1.811 s**, 16 successes, zero failures. Separate PostgreSQL tests verify four same-key requests produce one application.

The benchmark runner is synthetic and is enabled only during its export-worker invocation, then disabled in a finally block. All benchmark accounts were verified inactive afterward.

## Files changed for this subphase

Backend: `operations/selection.py`, `models.py`, `router.py`, `service.py`, `eligibility.py`, `exports.py`, `main.py`; migration `0009_selection.py`. Flutter: `selection_studio.dart`, `eligibility_builder.dart`, `opportunities_page.dart`, `core/api/client.dart`, `main.dart`. Verification: `test_selection_2a.py`, updated recruitment test fixture, `selection_test.dart`, `benchmark_selection_2a.py`, `live_selection_2a.py`, migration/schema reference scripts. Existing uncommitted Phase 2 files were preserved.

## Limits and remaining Phase 2 work

A full-population shortlist recalculates and persists evaluations synchronously, so the measured large-list operation remains a background-job optimization target. Rules are evaluated on the server in Python over batched PostgreSQL facts; saved-result filtering, sorting and pagination use SQL. Preview cancellation prevents stale UI updates but does not guarantee cancellation of a PostgreSQL statement already executing on the server.

Bulk additions accept up to 20,000 IDs transactionally; the operational UI supports explicit ID entry. History and comparison APIs are paginated; the compact dialogs show recent history/count comparisons, with full records available through the API. Saved-template version comparison currently shows the latest two versions. Export workers run locally with restart recovery; distributed production workers and provider delivery remain outside this subphase.

Android/iOS certification, final integration and production hardening retain the limits documented in the [Phase 2 report](PHASE_2_COMPLETION.md). No Phase 2.B work or deployment was started. Startup and private local credentials remain documented in [README](../README.md).

Browser evidence: `.runtime/phase2a-live-matching.jpg`. An unsaved CGPA threshold of 10 changed the preview to 0 eligible / 2 ineligible / 1 incomplete and reported one changed outcome. Restoring 7 returned 1 / 1 / 1 without saving any new rule version.
