# Assisted entry catalogs

Main Settings now has **Assisted entry catalogs**, alongside the existing branch and dropdown master lists. Catalogs are scoped to the institution. Empty institution-specific catalogs do not invent colleges, curricula, locations or hostel assignments.

## Operator workflows

- **Skills:** Add starter skills once from Settings and review the proposal, or maintain your own catalog. Skill aliases and categories are canonical; aliases cannot overlap another active entry. Branch suggestions only affect ordering. Add Student supports searchable multi-selection, then requires an individual proficiency choice. A student cannot be assigned the same catalog skill twice. Projects reuse the skills as technology tags; profile editors and job requirements also reuse them.
- **Certificates:** select a configured certificate title; the issuer fills automatically. Enter the student's dates, credential ID and evidence separately. The API resolves configured certificate aliases too.
- **Education:** configure universities and college/programme/branch combinations. Choosing a college with a single configured programme fills that programme; linked branches are offered as choices. Existing distinct college/programme rows are allowed.
- **Curricula:** maintain subjects by course, branch, regulation and semester. Templates contain subject code/name, credits and internal/external maximum marks. Under Semester Academics, select a completed degree enrollment, review matching subjects and load one semester. Existing subjects are skipped. Templates never enter SGPA, earned credits, student marks or exam outcomes.
- **Locations:** country/state remain in dropdown master data. Catalog location rows link country, state, district and city. Student entry narrows district/city choices and clears child selections when a parent changes.
- **Placement:** role/industry catalogs feed student preferences, job titles and company industries. Configured locations and skill tags are reused for job requirements. Preferences support multiple selections.
- **Accommodation:** hostel/block/room and route/boarding-point catalogs provide dependent selections. Changing a parent clears the previous child selection.
- **Training:** choosing a configured course fills its provider; student dates, hours and results remain individual entries.
- **Batch defaults:** Add Student → Batch entry defaults. Save the shared course, department, branch, batch and years/semester for the current signed-in session. They fill blanks in the current form and in subsequent new forms, never overwrite entered values, and never copy personal data. Clear defaults from the same dialog. Logout/account login clears them; browser restart does not retain them. Reopened drafts keep their own saved values.

## Catalog maintenance

Choose a catalog in Settings, search names/aliases/categories, add/edit entries or disable outdated choices. Catalog changes require a before-commit review. Disabled entries remain in history. Existing selections remain visible in student editors; editing a disabled historical skill does not require silently replacing it.

Use **Excel template** for new entries or **Export catalog** to edit existing records. Import a CSV or single-sheet XLSX, review and apply. Blank `id` creates a new entry; an existing institution-owned ID edits that entry. Use semicolons for aliases/branch lists. Subject `course_id` accepts an existing course ID or one unambiguous exact course name. Imports reject duplicates rather than silently overwriting an entry by name. Exported text is protected from spreadsheet formula execution. Import bounds: 2 MB and 1–500 rows. Catalog bounds: 1,000 entries per kind and 1.5 MB institution configuration.

**Merge duplicate skills** requires explicit source/target selection and review. The source is disabled and becomes a target alias. Linked student skill names, categories and catalog IDs change together with history and version checks; proficiency is preserved. If a student has both skills, resolve that conflict first rather than guessing which proficiency to keep. A changed student record or catalog invalidates the merge preview. Merge is bounded to 500 linked student skill records.

## Storage and checks

Structured catalogs use versioned institution configuration plus the existing normalized `skill_catalog` table. Student data remains in its existing tables; no destructive migration is needed. Review tokens expire after 15 minutes, are scoped to the requesting officer and institution, and are safe to retry after confirmation. Permissions, academic references and versions are rechecked. All catalog changes are audited; student skill merges also use existing Student 360 change history.

Focused tests cover skill aliases/duplicates/merge conflicts, historical disabled skills, certification/provider canonicalization, import preview/confirmation, cross-institution references, permissions, multi-select skills, curriculum loading without scores, session defaults, dependent choices and profile-editor autofill.

Validation completed: 169 Flutter tests passed, the analyzer is clean, and the release web build succeeded. The broad PostgreSQL regression run passed 60 tests; the final master/Student 360 rerun passed 28 tests. Six focused master-hub tests also passed after the final course-duration and location-parent validation checks. Live browser verification enabled 15 starter skills in the development institution and checked alias search and multiple selections; the student form demonstration was cancelled without saving a student or draft. Screenshots: `.runtime/assisted-skill-catalog-live.png` and `.runtime/assisted-skill-picker-live.png`.
