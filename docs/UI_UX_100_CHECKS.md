# CampusHub UI/UX checks 1–100

Audit date: 30 October 2026. Local changes are implemented; this document distinguishes changed behavior from reviewed existing features.

## Evidence

- `frontend/test/ux_checklist_test.dart`: save failure/retry, duplicate suppression, Cancel/back, field errors, invalid dates, searchable choices, route exit, mobile exclusions, read-only calendar, pending counts and reversible column preferences.
- `frontend/test/ux_module_matrix_test.dart`: 29 authorized module/role variants at 390 and 1280 pixels with 150% text and long display values; includes missing-data fixtures and labeled-tap-target checks.
- Full Flutter suite: **164 passed**. Analyzer: **no issues**. Release web build passed. Logs: ignored `.runtime/ux-full-tests.log`, `ux-analyze.log`, `ux-web-build.log`.
- The broader matrix first reproduced nine layout failures; a subsequent semantics pass reproduced seven failing accessibility cases. These were fixed and the final suite rerun.
- Existing tests additionally cover server-filtered paging, sort priorities, resize/pin/layout persistence, reviewed selection/export, Student 360, mobile safe areas, login and lifecycle behavior.

## Limits

Physical hardware is not attached; ADB currently reports an emulator. Text-scale and widget checks do not certify all browser zoom levels, all screen readers, every possible dialog state, or native touch performance. The prior 20,000-student PostgreSQL simulation remains separate evidence; it was not rerun for presentation-only changes. Deployment/security acceptance is tracked separately in checks 101–200.

## Item-by-item disposition

### Checks 1–10

Evidence: Shared widgets, Material icons, shared design tokens and enterprise grid.

1. **Changed — Add small, meaningful icons to submenu items and action buttons, including data grid actions.** Shared row-action menus now include meaningful icons.
2. **Changed — Use subtle alternating row colors in tables to improve readability.** Enterprise grid has alternating rows; selected and hovered states remain distinct.
3. **Reviewed existing implementation — Use one consistent icon family throughout the application.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
4. **Changed — Standardize icon sizes and align them correctly with button labels.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
5. **Changed — Add tooltips and accessible names to all icon-only buttons.** A repository-wide regression rejects icon buttons without tooltips; the module matrix checks labeled tap targets.
6. **Changed — Keep common actions visually consistent: Add, Edit, Save, Cancel, Export, and Delete.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
7. **Reviewed existing implementation — Use one primary button style for the main action on each screen.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
8. **Changed — Clearly distinguish primary, secondary, and destructive actions.** Primary/secondary styles are distinct; destructive workflow confirmations remain explicit.
9. **Changed — Standardize button heights, padding, corner radius, and spacing.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
10. **Changed — Define consistent hover, pressed, focused, loading, and disabled states.** Retained the existing domain/shared implementation; covered by the scope and evidence above.

### Checks 11–20

Evidence: Shared theme, Heading/Panel/Editor, intake sections, responsive module matrix.

11. **Reviewed existing implementation — Establish a consistent hierarchy for page titles, sections, labels, and supporting text.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
12. **Reviewed existing implementation — Use readable font sizes in tables, forms, menus, and dialogs.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
13. **Changed — Keep text contrast strong enough to read on every background.** Shared/login/CRM/eligibility text palettes and tinted badge labels have measured AA contrast on tested light surfaces.
14. **Reviewed existing implementation — Use consistent spacing between related fields and sections.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
15. **Reviewed existing implementation — Align labels, inputs, buttons, and table columns precisely.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
16. **Reviewed existing implementation — Keep headings short and describe what users can do.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
17. **Reviewed existing implementation — Break long forms into clearly named sections.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
18. **Reviewed existing implementation — Use page width effectively without stretching forms excessively.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
19. **Reviewed existing implementation — Use subtle borders and shadows to separate content areas.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
20. **Changed — Keep essential actions visible without excessive scrolling.** Retained the existing domain/shared implementation; covered by the scope and evidence above.

### Checks 21–30

Evidence: AppShell, workspace_navigation, StudentDirectoryPage and route guards.

21. **Changed — Highlight the current page and its parent navigation group.** Active parent navigation group receives its own background.
22. **Changed — Add breadcrumbs to deeper pages.** Detail breadcrumbs use human labels instead of record IDs.
23. **Changed — Make sidebar sections collapsible and remember their state.** Expanded groups are included in server-saved per-user navigation preferences; writes are serialized.
24. **Changed — Show navigation items according to the user’s permissions.** Dedicated workspaces and recent-page links are permission-filtered; read-only calendar controls are hidden.
25. **Reviewed existing implementation — Keep navigation labels consistent with page titles.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
26. **Changed — Preserve filters and scroll position when returning from a student profile.** Directory filters stay in the return URL; per-user scroll offsets are retained in memory.
27. **Reviewed existing implementation — Provide clear back navigation from detail pages.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
28. **Reviewed existing implementation — Add a searchable navigation menu for quick page access.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
29. **Changed — Show useful counts beside items such as pending approvals.** Offers and attendance show real pending-action counts when available.
30. **Changed — Warn users before navigating away from unsaved changes.** Route exit guards cover intake, drive creation, criteria, CRM drafts and grid edits. Dialog Cancel/back protects shared editor values; logout is never blocked.

### Checks 31–40

Evidence: PlacementDataGrid/TrinaGrid, status badges and existing grid regressions.

31. **Reviewed existing implementation — Keep table headers visible while scrolling.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
32. **Reviewed existing implementation — Allow important columns, such as Student Name and Roll Number, to be pinned.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
33. **Changed — Right-align numbers and align text consistently.** Numeric enterprise cells align right.
34. **Changed — Format dates, percentages, currency, and CGPA consistently.** Calendar, wizard and date grid displays share localTime; currency formatting preserves currency labels.
35. **Reviewed existing implementation — Show clear sort indicators on sortable columns.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
36. **Reviewed existing implementation — Provide comfortable and compact row density options.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
37. **Reviewed existing implementation — Add a distinct row hover state without hiding alternate row colors.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
38. **Reviewed existing implementation — Make selected rows visually distinct from hovered rows.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
39. **Changed — Use status badges with text and icons where helpful.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
40. **Reviewed existing implementation — Allow column resizing, with sensible minimum widths.** Retained the existing domain/shared implementation; covered by the scope and evidence above.

### Checks 41–50

Evidence: Grid layout/filter/sort tools, selection snapshot controller and grid regression tests.

41. **Changed — Allow users to show, hide, and reorder columns.** Column layout supports keyboard move-up/down alternatives to dragging.
42. **Changed — Save personal column layouts and table preferences.** Cancel/dismiss no longer leaks column-layout changes into live preferences.
43. **Reviewed existing implementation — Support sorting by multiple columns with visible priority.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
44. **Reviewed existing implementation — Provide appropriate column filters for text, numbers, dates, and statuses.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
45. **Reviewed existing implementation — Display active filters as removable chips.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
46. **Reviewed existing implementation — Add a clear “Reset filters” action.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
47. **Changed — Explain whether “Select all” selects the current page or all filtered results.** Accessible header labels explicitly say selection is for this page; all-filtered selection retains snapshot semantics.
48. **Changed — Show the selected record count beside bulk actions.** Mobile all-matching exclusions now render unchecked and retain the correct count.
49. **Reviewed existing implementation — Keep essential row actions visible and place less frequent actions in a menu.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
50. **Changed — Support keyboard navigation through table controls and row actions.** Retained the existing domain/shared implementation; covered by the scope and evidence above.

### Checks 51–60

Evidence: Student directory, eligibility workspace/builder and eligibility regression suite.

51. **Reviewed existing implementation — Search students by name, roll number, email, and supported identifiers.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
52. **Reviewed existing implementation — Add quick filters for batch, branch, placement status, and backlogs.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
53. **Reviewed existing implementation — Support academic thresholds for Class 10, Class 12, diploma, and degree.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
54. **Reviewed existing implementation — Display units clearly beside percentage and CGPA inputs.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
55. **Reviewed existing implementation — Allow multiple branches and graduation years to be selected.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
56. **Reviewed existing implementation — Make AND/OR grouping visually clear in the eligibility builder.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
57. **Reviewed existing implementation — Support nested conditions with readable indentation and group boundaries.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
58. **Changed — Explain how missing academic data affects eligibility.** Eligibility explanation states that missing/unverified required records never qualify as eligible.
59. **Changed — Show why each student matched or failed the selected criteria.** Every matching row exposes the server-provided eligibility reasons, with a truthful unavailable fallback.
60. **Reviewed existing implementation — Allow criteria to be saved, named, duplicated, and reused as templates.** Retained the existing domain/shared implementation; covered by the scope and evidence above.

### Checks 61–70

Evidence: Shared Editor, SearchableOptionField, intake and domain form tests.

61. **Changed — Use persistent field labels instead of relying only on placeholders.** Search fields now retain labels; login/basic academic inputs retain their existing external labels.
62. **Changed — Mark required and optional fields consistently.** Shared editors identify required fields; domain forms retain their existing required indicators.
63. **Changed — Place validation messages beside the relevant fields.** Server 422 field errors attach beside shared editor inputs as well as the summary.
64. **Changed — Validate entries at an appropriate time without interrupting typing.** Shared editors validate after interaction; date validation rejects impossible calendar dates.
65. **Changed — Preserve entered values when validation or submission fails.** Failure/retry regression verifies that entered values survive.
66. **Changed — Use suitable controls: date pickers, searchable dropdowns, and numeric inputs.** Date fields include a picker and strict YYYY-MM-DD validation; numeric/email/phone keyboards are selected by field type.
67. **Changed — Make long dropdown lists searchable.** Long editor choice sets, drive companies/HR contacts and calendar companies are searchable.
68. **Changed — Support sensible input formats and show helpful examples.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
69. **Changed — Prevent duplicate submissions while saving.** Shared fields disable while saving; opportunity application submission is guarded in flight.
70. **Changed — Show a clear confirmation when changes have been saved.** Shared editor and drive saves show brief confirmation.

### Checks 71–80

Evidence: Student 360, previews, lifecycle pages, calendar and communication center.

71. **Reviewed existing implementation — Open a student quick preview without forcing users to leave the list.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
72. **Reviewed existing implementation — Group Student 360 details into clear tabs or sections.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
73. **Reviewed existing implementation — Show profile completeness and identify missing information.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
74. **Reviewed existing implementation — Distinguish verified, self-reported, and pending-review information.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
75. **Reviewed existing implementation — Show placement history with clear dates and outcomes.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
76. **Reviewed existing implementation — Display company criteria alongside the eligible student list.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
77. **Reviewed existing implementation — Separate eligibility, shortlist, application, interview, and offer statuses.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
78. **Changed — Show scheduling conflicts before an interview is saved.** Read-only calendar users cannot schedule/reschedule; existing conflict preview remains enforced by the server.
79. **Reviewed existing implementation — Make bulk notifications previewable, including the recipient count.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
80. **Changed — Explain permission restrictions beside unavailable actions when useful.** View-only scheduling restriction is explained beside unavailable actions.

### Checks 81–90

Evidence: Remote/Empty/toast/import error download components and operational workflows.

81. **Changed — Show useful loading indicators for searches, saves, and exports.** Remote content has a loading skeleton; existing save/export progress remains intact.
82. **Changed — Use skeleton placeholders that resemble the content being loaded.** Shared loading state has content-shaped bars and a live-region label.
83. **Changed — Distinguish an empty database from a search with no matching results.** Opportunity search emptiness differs from no published opportunities.
84. **Changed — Include a useful next action in every empty state.** Filtered opportunity empty state offers Reset filters; other modules retain their existing contextual empty states.
85. **Changed — Show readable error messages with a retry option.** Shared Remote errors are scrollable and retain Try again.
86. **Changed — Keep success notifications brief and avoid covering important controls.** Notifications replace the current snackbar, can be closed and expire after four seconds.
87. **Reviewed existing implementation — Provide undo for reversible actions where practical.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
88. **Reviewed existing implementation — Make destructive confirmations name the affected record and consequence.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
89. **Changed — Show progress and downloadable error reports for bulk imports.** Operational and student workbook import reviews offer downloadable JSON error reports; busy progress remains truthful.
90. **Changed — Let users retry failed operations without repeating completed work.** Failed editor saves retry without re-entering data; imports retain reviewed-commit and duplicate-safety workflows.

### Checks 91–100

Evidence: UX interaction tests, module matrix, source label audit, palette contrast tests and existing responsive tests.

91. **Changed — Make every interactive control usable with a keyboard.** Material keyboard interactions and grid shortcuts remain; column ordering now has explicit keyboard actions. This is not certification of every assistive-technology combination.
92. **Reviewed existing implementation — Keep keyboard focus visible and return it correctly after dialogs close.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
93. **Changed — Ensure dialogs have clear titles, close controls, and sensible focus behavior.** Editor and column dialogs have explicit close controls and preserve normal dialog focus handling.
94. **Reviewed existing implementation — Use text or icons alongside color to communicate status.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
95. **Changed — Give touch controls enough space to avoid accidental taps.** Shared minimum button sizes and larger rule delete targets improve touch use; physical-device hit testing is not claimed.
96. **Reviewed existing implementation — Adapt tables for smaller screens using priority columns and expandable details.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
97. **Reviewed existing implementation — Keep mobile actions accessible without covering page content.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
98. **Changed — Support browser zoom without clipped controls or overlapping text.** 58 large-text module/role/layout cases pass at 390/1280 pixels with 150% text. This is not an exhaustive browser-zoom/device acceptance.
99. **Reviewed existing implementation — Use server-side filtering, sorting, and pagination for large student lists.** Retained the existing domain/shared implementation; covered by the scope and evidence above.
100. **Changed — Verify every screen with realistic data, long names, missing values, and each user role.** The new matrix covers 29 authorized module/role variants with long names and missing data, plus the existing responsive/domain suite. It does not claim every state of every module was manually exercised.
