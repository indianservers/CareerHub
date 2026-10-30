# CampusHub tabbed detail pages

Implemented 30 October 2026 in the existing Flutter/FastAPI project. Existing editors, API integrations, field policies and grid controls are retained.

## Pages changed

- Student 360: Overview, Personal, Academics, Skills & Projects, Documents, Placements, Activity. Secondary section choices retain all existing personal/identity/consent, academic, professional and correction-history fields. Overview shows recorded completeness, academic metrics/semester chart, placement counts, missing sections, verification alerts and at most five upcoming scheduled interviews.
- Company detail: Overview, HR Contacts, Recruitment, Activity.
- Drive detail: Overview, Job roles & eligibility, Operations, Documents, Activity.
- Institution settings: Institution, Academics, Entry catalogs, Access & policies, Users.
- Student 360 administration: Reference data, Field policies, Import, Export, History.

Existing searchable directories, CRM master/detail workspace, calendar, reports, opportunity lists and short account/security pages remain simple. Student intake and drive creation already have staged workflows; these were retained rather than wrapped in another tab system.

## Shared behavior

`frontend/lib/shared/detail_tabs.dart` supplies native Material tab semantics, icons, an active underline, keyboard Left/Right/Home/End navigation, a horizontally scrolling tab strip and a pinned tab bar. One vertical page scroll remains. Tab selection is encoded in `?tab=...`; Student 360 also preserves legacy `?section=...` links. Unrecognized tab/section values safely fall back to Overview/the first page tab.

Visited generic panels retain their controls and requests but leave the keyboard/semantics tree while hidden. Unvisited panels are not mounted. Student sections retain page/search/sort/verification state and use a page-scoped GET future cache. Errors have explicit retry, which invalidates the affected cache entry. Request scopes are discarded on page exit/authentication navigation; there is no persistent cross-user profile cache.

The shared draft registry protects tab changes as well as navigation. Modal editors preserve input after failed saves and block duplicate submission. Student workbook previews are registered as unsaved until committed. Existing grids retain their formatting, paging, filters and column controls. Records presented as expandable cards remain cards; they were not replaced with a fake grid.

## Student data and permissions

The header uses the authorized profile, reference labels, real placement status and a protected photo or name initials. Unsupported fields such as a class section are not invented. The semester chart only displays computed, recorded results. Blank values remain unknown rather than zero achievements.

The Placements tab offers the existing filtered timeline plus bounded applications, saved eligibility explanations, shortlisted applications, interviews and offers. `GET /api/v1/students/{id}/recruitment-records` validates ownership/institution, allows only five record kinds, limits page size to 100 and returns explicit fields. “Shortlisted applications” means the recorded application status; it does not expose internal unpublished shortlist drafts. Every GET remains read-only apart from authorized access accounting.

Student 360 is now read-only for students on the server, including professional sections, correction requests and uploads. This intentionally replaces earlier self-edit defaults. Legacy profile APIs also call the enforced edit checks. Student placement applications, offer decisions and consent operations outside Student 360 retain their existing authorization. Assistant explicit field grants and officer administration remain intact. The separate Student read database credentials retain no application-data DML/DDL privileges; server-only placement writers remain separate.

No new route serves private audit values to students or assistants. Document downloads continue to use the existing per-file permissions. The new recruitment projection omits private staff feedback, authorized notes, raw eligibility facts and actor identifiers.

## References inspected

- `Mockup Images/student search 2.png`: compact student header, tab strip, quick academic/placement cards and detail spacing.
- `Mockup Images/Career Hub Company Management Workspace-1.png`: blue active state, company summary, HR/recruitment/activity grouping and card/border treatment.
- `Mockup Images/CampusHub Three-Phase Development Roadmap.png`: placement profile, drive/eligibility operations and shared CampusHub styling.

There is no dedicated settings or complete drive-detail mockup in the supplied directory. Those pages follow the inspected company/profile design. These are implemented components, not screenshots embedded as UI. No claim of pixel-identical matching is made.

## Verification

- Full Flutter suite after tab/navigation changes: **182 passed**; analyzer clean. Logs: `.runtime/tabs-flutter-complete.log`, `tabs-analyze-complete.log`.
- Previous full PostgreSQL regression run after read-only profile changes: **175 passed**, fresh migrations passed; `.runtime/security-validation-bhgdew4d/regressions.log`. Additional focused recruitment-projection/real-credential tests are recorded in the final verification section below.
- `frontend/test/detail_tabs_test.dart`: URL navigation/deep links, lazy mounting and cached revisits, hidden panels, retained input/search, keyboard activation and dirty/busy guards.
- `frontend/test/student_operations_responsive_test.dart`: Student/officer profile at 390/768/1440 pixels. Existing module matrix also tests 390/1280 pixels, long values and 150% text.
- `backend/tests/test_profile_tabs.py`: scoped real counts, Student mutation denial, Assistant restrictions, bounded recruitment records, invalid kinds/sizes and private-field exclusion.
- `backend/tests/test_database_roles.py`: actual SCRAM Student credentials, forced row security, prohibited SQL operations, profile read-only API behavior and recruitment through joining/export.
- Browser verification uses retained synthetic simulation records in a separate database. The preview host is `127.0.0.1`, separate from working `localhost` cookies. No live institution student records were created for screenshots.

Final verification:

- Final overview ordering/layout regression: **72 passed**; `.runtime/tabs-layout-final.log`.
- Latest build/analyzer: `.runtime/tabs-working-final-build.log`, `.runtime/tabs-final-analyze.log`; both passed. The isolated preview build with an absolute output path passed in `.runtime/tabs-preview-absolute-build.log`. An earlier relative-output shader write failure is retained, not counted as a successful build.
- Recruitment projection plus actual separated credentials: **5 passed**; `.runtime/security-validation-by43j0a8/regressions.log`.
- After compatibility migration 0019: profile ownership/read-only/recruitment tests plus the expanded anonymous API matrix: **5 passed**; `.runtime/security-validation-aqvz_xam/regressions.log`.
- Fresh schema/migration check passed through **0019, 117 tables**. Compatibility migration 0019 also repaired the retained older-0017 preview's missing refresh-session MFA column; both preview and working migrations completed.
- Browser: all seven Student 360 top-level tabs opened, saved eligibility reasons expanded, Personal/Academics Back/Forward restored, settings Academics survived refresh, company HR and drive Documents deep links selected correctly. Officer controls remained present; the Student profile had no edit/photo/upload actions. Assistant denial/field grants were checked through API regressions rather than a separate manual browser pass.
- Captured synthetic browser screenshots: `.runtime/tabs-student360.png`, `tabs-company.png`, `tabs-drive.png`, `tabs-settings.png`. The final Student screenshot shows the header, native tab strip, recorded academic chart and placement summary. References were inspected directly; differences are documented rather than claiming pixel identity.
- Working application rebuilt/restarted at `http://localhost:5188/`. External email/WhatsApp provider testing remains deferred as requested.

## Limits

No physical phone was used in this turn; mobile coverage is Flutter viewport/text-scale verification. Native screen-reader speech and every possible browser zoom/dialog combination were not exhaustively certified. Existing single-student academic calculations and old company-related lists remain their established API contracts; no whole-institution data fetch was added to populate tab tables. Exact pixel matching is limited by different viewport dimensions and available real fields.
