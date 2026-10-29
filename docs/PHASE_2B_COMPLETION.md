# Phase 2.B completion and measured limits

Local implementation: 29 October 2026. Extends the existing recruitment and Student 360 services. No deployment or Phase 2.C was performed.

## Delivery

1. Compared Syncfusion, PlutoGrid and TrinaGrid licensing/features; selected MIT TrinaGrid 2.3.0 because Syncfusion organizational eligibility is unverified. See DATAGRID_DECISION.md.
2. Added the generic PlacementDataGrid<T> framework and typed columns, filters, sorts, views, selection, actions, export, permission and adapter helpers.
3. Refined Material 3 tokens, typography, compact spacing, backgrounds/borders, readable status colors and row densities (38/46/54).
4. Added column resize/autofit, reorder, hide/show, left/right pinning, grouped headers and persisted layouts.
5. Server-wide one-click and multi-column sorting with priority, direction and stable ID tie-breaks.
6. Per-column text, number, enum facets, null and calendar/date filters. Values are parameterized SQL.
7. Nested AND/OR visual filtering, reorder/removal, temporary live matching counts and removable filter chips.
8. Debounced scoped search, cancellation, highlighting and authorized global command search.
9. Stable page/range/all-matching selection, exclusions and contextual exports/status/shortlist/local notification drafts.
10. Inline pending edits, reviewed before/after preview, atomic version-checked confirmation and idempotent replay. Protected academic edits remain denied.
11. Student quick panel with authorized identity, academics, skills, certifications and placement sections; recent items include totals.
12. Text-and-color status chips, decimal-safe numeric rendering and explicit missing values. A browser-discovered rounding/null defect has a regression test.
13. Full-result grouping counts with drill-down, bounded rendering and record-count summaries. No fabricated aggregate statistics.
14. PostgreSQL personal/shared named views and default layouts, optimistic versions, current-session search/filter restoration.
15. Phone cards, tablet horizontal grids and desktop frozen panes; responsive shell/drawer and touch-sized controls.
16. Twenty primary module projections plus all thirteen existing report datasets use the framework. Specialized mutation forms and detailed workflow cards remain accessible through Manage / workflow; legacy record-detail layouts were not all rewritten.
17. Collapsible navigation, breadcrumbs, favorites, pinned/recent commands and a searchable command palette. Browser interception may reserve keyboard shortcuts; the palette button remains accessible.
18. Bounded pages, cached requests, trigram indexes, computed academic read model with freshness checks, asynchronous private exports and instrumentation.
19. Institution/role isolation, hidden-column projection, private-field restrictions, authoritative state transitions, row-version checks, audit and scoped expiring tokens.
20. PostgreSQL tests, widget/layout/keyboard tests, browser checks, actual 20k HTTP timings, validated exported files, fresh migrations and restart persistence.
21. API/schema/decision/completion documentation and reproducible local scripts delivered. Source remains local for review.

## Validation

- Full PostgreSQL suite: **75 passed**. Fresh migration chain reaches **0010**, 103 database tables including alembic_version (102 application tables).
- Flutter suite: **34 passed**; analyze: **no issues**; release web build: successful.
- scripts/live_grid_2b.py passed after API restart: 20 modules, shared layout persistence, preview rollback, confirmed edit/idempotency, grouping totals, CSV/XLSX downloads and officer/assistant/student privacy checks.
- Browser: actual 20,000-record grid, BENCH-123 search returned 111 matches, quick preview and global command palette opened, native column boundary drag exercised. Final QA grid shows 8.500 correctly and missing numeric records as a dash.
- Widget tests cover 390/768/1440 logical-pixel layouts, bounded rows, frozen columns, server sorting, persistent/range selection, resizing/layout storage, editing/keyboard navigation, debounce and numeric/null preservation.
- Temporary benchmark sign-in was logged out; all 18 benchmark-institution users were disabled again. QA officer session restored. External messages sent: zero.

## Reproducible performance evidence

scripts/benchmark_grid_2b.py uses the synthetic 20,000-student institution (160,000 semester records), two warmups and 25 measured loopback HTTP requests per query. Timings include authentication, database work and JSON serialization. Hardware: Intel Core i5-12400F, 12 logical processors, 34,190,524,416 bytes RAM. Each query returns at most 50 rows during these measurements.

- First page: p50 **22.56 ms**, p95 **24.66 ms**.
- Indexed search (111 matches): p50 **21.64 ms**, p95 **24.06 ms**.
- Active-status filter (20,000 matches): p50 **24.25 ms**, p95 **27.37 ms**.
- Academic CGPA filter (6,081 matches): p50 **387.22 ms**, p95 **441.42 ms**.
- CGPA/name multi-sort: p50 **539.03 ms**, p95 **686.87 ms**.
- Department grouping: p50 **46.35 ms**, p95 **50.56 ms**.
- Completed/downloaded 20,000-row CSV: **2.009 s**, 1,466,755 bytes; 20,001 lines validated.
- Completed/downloaded 20,000-row XLSX: **3.902 s**, 663,230 bytes; 20,001 workbook rows validated.

Before replacing a full-institution latest-degree window scan with indexed correlated degree lookups, indexed search p95 was 560.05 ms. The academic freshness checks still make academic filtering/sorting substantially slower than basic indexed search. These are local warm-run measurements, not production capacity guarantees.

Actual browser instrumentation after navigation/search recorded **134 frame samples**, build p95 **41 ms**, raster p95 **4.199 ms**, total span p95 **57.201 ms**. This is a mixed interaction sample at the in-app browser viewport, not an isolated scroll benchmark or display FPS measurement. Sustained 60 FPS is **not established**. Use /grid-performance to collect repeatable target-device samples. Desktop viewport behavior has widget coverage; the live browser viewport was approximately 848×884.

## Limits and remaining verification

Page size ≤100; filter AST ≤100 nodes/eight levels; up to five sort fields; grouping ≤1,000 groups; selection/export ≤50,000 rows; reviewed edits ≤500 rows; notification drafts ≤2,000 students. Selection expires after ten minutes, edit review after five minutes, exported files after 24 hours.

Production needs durable distributed worker infrastructure and target-load/device testing. Local workers resume queued work but are not a distributed queue. Android packaging previously failed with a local Gradle loopback issue; iOS packaging requires macOS. Native devices and screen readers are not certified. External email/WhatsApp providers and later-phase automation are outside this subphase. No claim of superiority to a competing grid vendor is made.

## Source map

Backend: backend/app/grids/{registry,router,models,worker}.py; migration 0010_grid.py; backend/tests/test_grids_2b.py. Frontend: shared/grid/, shared/design_tokens.dart, app/workspace_navigation.dart, app/shell.dart and module routing in main.dart. Framework usage: PLACEMENT_DATAGRID_API.md. Generated reference: DATABASE_REFERENCE.md and openapi.json.
