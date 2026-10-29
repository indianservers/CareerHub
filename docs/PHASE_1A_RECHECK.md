# Phase 1.A requirement audit and completion corrections

29 October 2026. Audited against the Phase 1.A attachment supplied in the follow-up request. This work completes student-profile gaps; existing Phase 1.B work was preserved. No later phase or production deployment was started.

## Gaps found and corrected

The previous delivery report described more completion than the visible student workflow justified. The audit found a placeholder academic navigation entry, inaccessible CSV section selection/export options, incomplete placement detail presentation, missing profile search/filter controls and correctness gaps in multiple-degree/backlog handling.

- Replaced the Academics placeholder with a searchable, paginated semester review queue. Authorized officers can verify records; assistants can inspect without gaining verification privileges. Records open the student's academic workspace.
- Changed semester uniqueness from student/semester to degree/semester. A student can now have semester 1 in both undergraduate and postgraduate enrollments. A partial unique index preserves legacy records without degree links.
- Added normalized, dated academic-gap records with reasons, impacts, verification, permissions and audit history.
- Added deterministic computed semester SGPA/credits/results coverage alongside degree summaries and current arrears. Attempt retrieval is batched rather than queried separately for every subject.
- A withheld supplementary result no longer clears an unresolved failed attempt. Backlog timelines expose reappearance dates and retain original failed attempts; clearance follows the latest failure.
- Added section search, sort, verification filters and pagination controls. Search uses role-visible values so hidden contact content cannot be inferred through result counts.
- Added readable names for related degrees, semesters, subjects and other references. Subject panels show latest internal/external marks, grade/points and attempt count. Form selectors load all pages of related records rather than silently stopping after 100.
- Placement history now presents actual applications, interviews, assessments and offers with company/job names, attendance, decisions and joining status. Joined-company metrics count unique companies rather than offers.
- Added CSV target-sheet selection, CSV/XLSX export choice and student-code scope controls. Imports reject unsupported extensions, duplicate/blank CSV headers and surplus columns.
- Confidential contact records are masked in student presentation. Replacing certification evidence resets linked certification claims to pending and records the change.
- Added cross-record validation for course/specialization, degree/semester grading schemes, qualification CGPA scale and certification-evidence type. Invalid/partial conversion-policy input returns a validation error.
- Fixed dropdown overflows exposed by expanded responsive coverage.

## Requirement-by-requirement status

### 1. Student master

Implemented in `students`: UUID identity, institution-scoped human student code, roll/registration/admission identifiers, full name components, personal/admission/enrollment fields, campus/course/department/specialization/batch references, provenance, verification, archive and optimistic record versions. Standard serializers exclude legacy private identity JSON and government identifiers. Creation, duplicate rejection, protected updates and conflict handling are tested.

### 2. Contacts, family and addresses

Separate contacts, guardians, addresses and emergency-contact tables support multiple records, guardian/emergency flags and all specified address types. Privacy policies mask protected fields; confidential contact values are masked by default for students. Typed create/update/archive and masked search have regression coverage.

### 3. Qualifications

One normalized qualification table supports all eight requested types. Exact decimal marks, CGPA/scale, grading references, years, gaps, attempts and verification fields are implemented. Marks/scale/date validation is tested. Percentage conversion requires explicit policy coefficients; no universal formula is assumed.

### 4. Degrees, semesters, subjects, attempts and backlogs

Degree enrollments, semesters, subjects, append-only attempts, backlog events, academic summaries and dated gaps are implemented. Degree durations and lateral-entry bounds are configurable up to 20 semesters. Multiple enrollments have independent semester uniqueness. Credits and latest/best-attempt calculation use Decimal. Tests include eight semesters, supplementary clearance, withheld results, configured conversion and independent degrees.

### 5. Skills and professional records

Skill catalog, student skills, projects/members, internships, work experience, languages, achievements, extracurricular activity, training and certifications have typed APIs and forms. Student defaults permit skill/project/certification submissions. Claims remain pending until officer verification; edits or replacement evidence remove old verification. Family/professional CRUD and student restrictions are tested.

### 6. Confidential documents

Document types, metadata, immutable file versions, verification and access logs are implemented. The 12 specified document types are available. Files live in private storage; PDF size/signature/structure and active-root-action checks run before storage. Officers can retrieve institutional files; assistants need granular grants; students can inspect metadata and submit evidence without receiving restricted certificate download access. Optional malware scanning requires a configured scanner; none is installed locally.

### 7. Future-ready placement history

All requested drive/job/rule/evaluation/application/status/interview/attendance/assessment/offer/decision/joining tables exist. Student history derives separate metrics from actual records and now renders their details. This recheck did not add later-phase interview/offer actions. A regression proves two joined offers from one company count as one joined company.

### 8. Edit permissions and corrections

Field-permission, edit-request and change-history tables and screens are implemented. Students cannot unlock protected identity, grades, verification or institutional keys. Assistants require explicit grants. Officer review applies validated corrections with version checks; protected changes have audit history. Stale writes, approval, role escalation and confidential-field masking are tested.

### 9. Flutter workspace

Student 360 has identity/verification/completeness cards and grouped Profile, Academics, Professional, Documents, Placement, Activity and Corrections panels. Forms respect editable-field metadata. Students receive protected presentation and correction actions. New academic review, section search/filter/sort, subject-result details and relationship labels complete the missing navigation and inspection work. Responsive tests cover 390/768/1440 pixels.

### 10. Imports and exports

The linked 12-sheet template, validation preview, stable identifiers, duplicate detection, transactional/default rollback, explicit partial mode, idempotent commit, row errors and history are implemented. CSV can target each template section; exports select fields, format and student scope with permission-aware serialization. A full academic workbook test imports one degree, eight semesters, eight subjects and nine attempts, computes CGPA 8.125, then verifies exported row counts.

### 11. APIs

All requested minimum routes exist. Generic secured section routes provide CRUD, verification, pagination, search, sort and filters. Dedicated APIs cover role-filtered 360/academics/backlogs/placement/activity, private documents, corrections, policies, references, import preview/commit/history/template and exports. The new `/api/v1/student-academic-review` supports the review queue. Invalid sorting/filter inputs return validation errors.

### 12–13. Verification and handoff

PostgreSQL migrations have been applied through **0006**. A fresh database migration check passed with **88 tables including Alembic** (87 application tables). The generated database/API references are in `DATABASE_REFERENCE.md` and `openapi.json`.

The live three-role recheck passed degree/semester summaries, academic review, selected academic XLSX export, section CSV preview rollback, student professional editing, protected identity denial, other-student denial, restricted certificate denial, assistant restrictions and officer verification. Raw live results are in `.runtime/student360-recheck.json`; the exported synthetic workbook is `.runtime/student360-academic-recheck.xlsx`.

Final executed results:

- **51 PostgreSQL backend tests passed**, final run 120.17 seconds. This includes the existing regression suite and the new multi-degree, academic-gap, withheld-result, grading-policy, privacy/search, academic-review, typed section CRUD, CSV scope/validation, complete academic-workbook and placement-metric checks.
- **14 Flutter tests passed**, with the existing responsive scenario expanded to exercise Academic Review, Student 360 administration, CSV/export controls and searchable section layouts at 390/768/1440 pixels.
- `flutter analyze`: **no issues**.
- Flutter release web build: **succeeded**.
- Fresh migration chain: **0006, 88 total tables**.
- Live Student 360 recheck: **all six grouped checks passed** for officer, assistant and student.
- Browser inspection: Academic Review returned 16 verified semester records; navigation opened Academic Overview; subject search narrowed 16 records to one and displayed readable semester name, internal/external marks, grade points and result.

Browser proof is saved locally in `.runtime/phase1a-academic-review.jpg` and `.runtime/phase1a-subject-results.jpg`.

## Remaining operational limits

- Android packaging previously failed in local Gradle; iOS requires macOS. Web and mobile-sized Flutter layouts are tested, but native binaries/device behavior are not certified.
- No local malware scanner is installed. The optional scanner hook is implemented; it cannot be reported as an executed malware scan.
- CSV imports target one section per file. XLSX supports linked sheets. Limits remain 10,000 linked import rows (5,000 per sheet) and 1,000 students per full-profile export.
- Production providers, shared workers/rate limiting, backups and deployment remain separate operational work. No production deployment or future-phase workflow was started.

## Local startup and test accounts

From `C:\Indian Servers\PlacementOfficer`, run `./scripts/start-local.ps1`, then open http://localhost:5188. Interactive API documentation is http://localhost:8018/docs.

The initial officer credentials are in `.runtime/access.txt`. Officer, assistant, eligible-student and ineligible-student synthetic accounts are documented in `.runtime/phase-test-accounts.json`, isolated from the initial institution. Secrets remain in ignored local files.

Reproduce using `scripts/test_postgres.py`, `scripts/check_migrations.py`, `scripts/live_student360_recheck.py`, then `flutter analyze`, `flutter test`, and `flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api` from `frontend`.
