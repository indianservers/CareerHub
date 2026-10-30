# Student management workspace

The existing Flutter Student Directory now provides six workspace choices: enterprise grid, cards, compact list, a recruitment board, analytics and Student 360. Open `/#/students`; a new visit defaults to the enterprise grid. Existing saved list URLs remain compatible. The supplied mockups informed the navy navigation, blue controls, compact records, white panels and right-side inspection flow. Business records and counts come from PostgreSQL.

## Shared state and grid

The directory owns search, filters, sorting, pagination and stable student selection. The enterprise view composes the existing `PlacementDataGrid` and Trina implementation in controlled mode, rather than adding another grid library. Other grid modules retain their existing behavior.

The grid includes identity, registration, department/course/batch, school percentages, CGPA, active and historical backlogs, profile/document verification, readiness, placement, applications, attended interviews and released offers. Names stay frozen. Column layout controls support order, widths, visibility and pinned columns; density supports compact, comfortable and spacious rows. Save a workspace view to persist the captured native layout, filters, sort priorities, view choice and export configuration. Officers may share a view with their institution; other users can load it but cannot rename or delete the owner's view.

Column filters and nested AND/OR criteria use the existing bounded SQL filter compiler. Sorts are applied in PostgreSQL, with stable IDs as the final tie breaker. Ctrl/Shift while sorting retains up to five sort priorities. Ctrl/Cmd+K focuses student search. Numeric academic values remain numeric, and missing values are not converted to zero.

The advanced drawer groups academic, department/batch, personal, skills/certifications, placement, company eligibility, verification, custom and saved filters. Selecting a published company/job rule changes the temporary readiness scope. It does not modify official eligibility criteria. Missing, stale and absent evaluations remain not assessed.

## Student inspection and recruitment

Click a student to open the authorized preview, with Overview, Academics, Skills, Placement and Activity tabs. The full Student 360 page remains available for detailed work. The dedicated 360 workspace shows a split inspection layout on sufficiently wide screens; smaller screens use the full-height preview sheet. Authorized users can download a profile summary. Private document storage keys and internal evaluation comments are not included in the preview.

The board requires a recruitment drive and optionally a job role. Its scope is retained in the workspace URL and saved view. The seven columns are Not applied, Applied, Shortlisted, Interview scheduled, Selected, Offer released and Placed. Student checkbox selection is shared with the other views. Application counts can exceed student counts when students apply for multiple roles. Rejected and withdrawn applications are excluded from the board.

Drag/drop and the accessible action menu call the existing lifecycle status service with the application's expected version. Offers and joining retain their separate approval workflows. A card cannot be dragged directly into Offer released or Placed. Placed requires a joined offer. Each column shows at most 25 cards and provides access to the existing paginated application operations for larger results.

## Reviewed changes, verification and exports

Master student status is the permitted inline edit in this workspace. Grades and marks remain read-only. Inline and bulk status changes use the existing grid preview/confirm protocol and Student 360 master update service. A master update resets profile verification to Pending. Bulk status updates are limited to 500 students.

Bulk verification supports master profiles, qualifications, degrees, semesters, skills and certifications. An officer selects at most 50 students, loads up to 200 pending records, inspects the displayed values/supporting records, selects individual records and acknowledges review. Confirmation rechecks ownership, permissions and every version in one transaction. A conflict rolls back the entire batch. Replaying the same confirmed review is idempotent. Individual and bulk verification share the same Student 360 mutation and audit logic.

Selection supports page/range selection and a frozen, user-owned all-matching snapshot, limited to 20,000 students. Changing filters clears selection; changing views preserves it. Export review supports CSV/XLSX, column selection and reordering, record counts and a current-page sample. Excel keeps academic numbers numeric. Spreadsheet formula prefixes are escaped. Permissions are checked again at export time, and exports are audited. Contact/family data are excluded from the default summary export. The separately labelled full Student 360 workbook remains an explicit officer option, with its existing privacy controls and 1,000-student limit.

Selected notifications reuse the communication templates, audience review token and idempotent local outbox, with a 2,000-recipient limit. Email and WhatsApp external delivery remain disabled. This workspace does not claim those messages were sent.

## Analytics and performance

Charts and summary counts are computed in SQL across the full filtered population. Department, batch, placement, document verification, CGPA and skill chart interactions update the shared filters. Profile verification and document verification are separate concepts. The degree-data incomplete metric means that CGPA or a resolved backlog count is unavailable; company-specific missing requirements are represented by the eligibility engine's outcome.

The SQL plan uses tenant-specific prepared plans and materialized academic, readiness and matched-cohort results. Expensive row-only fields are deferred to the current page when they are not required by a filter/sort. The latest academic and eligibility source data remain authoritative.

Measurements used 20,000 synthetic students, loopback HTTP, one warm query followed by 20 samples per case, concurrency four, on an Intel Core i5-12400F, 12 logical processors and approximately 31.8 GiB RAM. Current recorded p95 measurements:

- Enterprise grid: 6,991 ms.
- Multi-column sorting: 8,149 ms.
- Nested academic filters: 5,642 ms, matching 11,610 students.
- Full-cohort analytics: 6,411 ms.
- Search with one matching student: 8,757 ms.

These include authorization, SQL and serialization. They are local measurements under concurrent load, not frame-rate or production guarantees. Full-cohort live academic/readiness calculation remains a multi-second operation; this is an explicit performance limit. The original plan measured approximately 25 seconds at p95 for the grid and 42 seconds for sorting. No academic records were replaced with fabricated summaries to obtain the improvement.

Reproduce with `scripts/benchmark_student_workspace.py`; the benchmark creates a synthetic officer and disables it in `finally`. `WORKSPACE_BENCH_URL` selects a separate loopback API, and `WORKSPACE_BENCH_ONLY=search` measures a real matching name. Ignored evidence files are `.runtime/student-workspace-benchmark.json`, `.runtime/student-workspace-benchmark-search.json` and `.runtime/student-workspace-live-check.json`. `scripts/profile_student_workspace.py` provides bounded read-only SQL plan inspection.

## Validation and remaining limits

- Focused backend validation covered Student 360, directory and shared grids: 38 tests passed, including atomic verification rollback, version conflicts, scope/role checks, protected fields, shared view ownership, nested filters, sorting and real XLSX content.
- The isolated PostgreSQL directory/intake validation passed. It creates its own temporary server and never resets the working database.
- All 64 Flutter tests passed. They cover the six modes at 390 and 1,586 pixels, existing 900-pixel directory behavior, shared selection, and mobile/desktop export and verification dialogs. Final analysis reported no issues and the release web build succeeded.
- Real loopback checks with officer, assistant and student accounts verified six-view query consistency, SQL aggregate boundaries, previews, CSV/XLSX files, board loading and denied student access. The live check performs no academic verification, student status change or message dispatch.
- The in-app browser was used to inspect the actual PostgreSQL-backed grid and Student 360 preview.
- Android/iOS device end-to-end behavior and sustained browser frame rates are not certified by the responsive widget tests. No deployment was performed.
