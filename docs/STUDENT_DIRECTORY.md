# Student Directory

The `/students` workspace uses the existing Flutter application, FastAPI authentication, PostgreSQL records, Student 360 profiles, import workflow, export authorization, and shortlist service.

The default desktop layout follows the supplied Student Directory mockup: navy navigation, four overall institution cards, a left filter panel, search and saved searches, filter chips, three filtered-result charts, list/cards, pagination and selection actions. Tablet/mobile use a filter drawer; mobile uses student cards. Additional workspace views remain available from the view menu.

## Data and rules

The directory supports the requested 24 filter categories, with separate Class 10, Class 12/Intermediate and Diploma percentages. Different categories combine with AND; selected values within a category combine with OR. Skills can match any or all. Search includes name, student ID, roll number, registration number, email and skills.

Charts aggregate the complete filtered set. CGPA buckets do not overlap and include low scores, other scales and missing results. Overall cards are explicitly institution totals. Readiness uses current, non-stale eligibility evidence for published placement rules (or the institution's configured rule version). Missing evidence is not assessed. Subject-level latest attempts determine backlogs; incomplete academic evidence remains unknown. No sample trends are inserted.

Directory responses and ordinary exports exclude government identity and family information. Tenant scope and staff permissions apply server-side, including snapshots, saved-search ownership and bulk actions. Profile navigation returns to the directory URL state.

## Workload bounds

All-matching selection stores IDs in an owner/tenant-scoped server token, expiring after 30 minutes, with a 20,000-record limit. Explicit selection is limited to 500 IDs, comparison to 2–6 students, CSV export to 10,000 and shortlist actions to 2,000. Option catalogs return up to 500 entries; custom skill/certification/preference values can be entered. CSV output escapes spreadsheet formula prefixes. Existing eligibility and override permissions still apply to shortlist changes.

## Validation

`scripts/verify_student_directory.py` migrates an isolated PostgreSQL cluster and runs directory and intake tests without touching the application's database. Tests cover tenant scope, roles, combined filter groups, academic boundaries, stale readiness, snapshots, export scope, saved-search ownership and shortlist permissions. Flutter tests cover responsive widths, selection across pages, search debounce, URL restoration and profile return. The full Flutter suite passed 61 tests; analyzer passed. Live database migration head is 0015.

The 20,000-student synthetic benchmark is a remaining performance limitation: the final SQL shape took approximately 10 seconds unfiltered and 18 seconds with combined CGPA/backlog filters on this machine. Filtering and aggregation run server-side with bounded pages, but this latency needs further optimization for large institutions. The desktop widget render and live tablet screen were inspected; exact pixel parity is not claimed.


## LinkedIn Profile and Project Details

The student grid and list include LinkedIn Profile and Project Details columns. They are also available in Cards and Visible columns settings. LinkedIn uses the current active Placement preferences record and opens only a saved HTTP(S) URL. Project Details shows the active project count and up to three recently updated projects, including permitted titles, descriptions, technologies, contribution and repository/demo links. Open all projects goes to the existing Student 360 Projects section while preserving the directory return location.

Data comes from existing profile records; no new database fields or migration are required. Missing data is explicitly labeled. Archived records and foreign-institution records are excluded, and confidentiality policies are enforced before returning links or project details. Enrichment is bounded to the current page, with at most three project summaries per student. These profile-action columns do not introduce new sort/filter operators. Existing saved column layouts remain available; use column settings to add the new columns to a custom view.

Validated with 48 PostgreSQL regression checks (including privacy/isolation cases), 217 Flutter tests, clean Dart analysis and a release web build. Details: `.runtime/student-profile-columns-validation.json`.
