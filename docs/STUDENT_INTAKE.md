# Student 360 intake and search

Open `/#/students` to search, or `/#/students/add` to create a student.

The Add Student page follows the supplied Career Hub reference: icon tabs, white form cards, a photograph/completion panel and a fixed save footer. Fifteen tabs cover personal details, identity, contacts/addresses, parents/guardians, college/accommodation, previous education, semester academics, backlog attempts, skills/languages, certifications/achievements, projects/experience, placement preferences, placement activity, documents and consent/administration.

All form fields use the typed Student 360 schemas. Operators see fixed Student Mobile, Alternate Mobile, Personal Email, College Email and WhatsApp fields; separate Permanent and Correspondence Address forms with a working same-address checkbox; fixed Father, Mother and Guardian table rows; and labelled emergency contact fields. Xth Class, XIIth / Intermediate and Diploma have their own forms, with board, medium and passing-year selections. Optional blank rows are not submitted.

Semester I–VIII appear as fixed rows with result textboxes. Semester numbers cannot be typed in intake. Course configuration controls additional semesters and lateral entry. Academic year is suggested from the degree's start year. Backlog counts derive from subject attempts. Degrees, subjects, examination attempts, skills, certificates, projects and experience remain repeatable typed records.

Placement activity, verification actions, correction requests and audit timestamps use the existing workflows; intake cannot fabricate offers or verification. Grading schemes are configured in Student 360 administration. No universal CGPA conversion is assumed.

## Persistence and APIs

- `GET /api/v1/student-intake/schema`: tab definitions and typed field schemas.
- `GET /api/v1/student-intake/drafts`: current officer's unfinished drafts.
- `PUT /api/v1/student-intake/drafts/{uuid}`: save partial master/section values using `expected_version`; zero creates a draft.
- `GET /api/v1/student-intake/drafts/{uuid}`: restore the owner's draft.
- `POST /api/v1/student-intake/drafts/{uuid}/submit?expected_version=N`: validate and atomically create normalized student records. Repeated submissions return the existing student. Successful submission clears the duplicate draft payload.
- `GET /api/v1/student-intake/search-filters`: supported filter names.
- `GET /api/v1/student-intake/search`: paginated, institution-scoped search with 43 explicit controls (46 supported API filter names including compatibility aliases) and stable sorting.

Draft payloads contain `master` and `sections`. Each section is a list of typed records. Optional `_key` values identify draft records; foreign keys such as `degree_enrollment_id`, `semester_id` and `subject_id` accept `@key` references. Submission resolves links in dependency order and rejects duplicates, missing links and cross-student/cross-institution references. Validation failures leave the draft intact and roll back all student creation.

Private draft form details and saved photo/PDF attachments survive reopening. Save Draft uploads private attachments with optimistic version checks; unsaved selections remain local until saved. Submission publishes student records, documents, photo and evidence links in one database transaction. Validation failures retain the draft and files; retries return the same published student. Semester marksheets, certification evidence and internship completion letters can link to their corresponding records. Existing private PDF/photo APIs enforce size, content and access rules.

Aadhaar is optional and masked in profile responses and form input. Identity values are redacted from change history. Identity and family fields are excluded from default exports. New identity, preference and consent sections use existing field permissions, verification and audit APIs.

Migration `0012` adds typed intake fields, identity/preferences/consent records and private drafts. Migration `0014` adds semester percentages and links for marksheets/internship evidence. Existing unrelated migration `0013` remains in the linear migration chain.

## Search filters

Company academic criteria have independent minimum/maximum percentages for Xth, XIIth / Intermediate and Diploma, plus current degree minimum/maximum CGPA and percentage and maximum active backlogs. School marks calculate percentage when it is omitted; CGPA conversions require a configured policy. Current results use the latest degree, with the latest semester's cumulative CGPA as a fallback when subject calculations are unavailable. Company eligibility continues to require verified academic results.

Other controls cover department, course, batch, campus, specialization, gender, nationality, admission year, expected graduation year, current year, current semester, accommodation, admission mode, enrollment status, student status, profile verification, branch, city, district, state, skill, proficiency, language, certification, issuer, project technology, internship employer, preferred role, preferred location, placement opt-in, relocation and work arrangement. Search cards display school/diploma percentages and current CGPA separately.

Filters targeting the same repeatable section must match the same record. Numeric academic filters use stored normalized qualifications and computed degree summaries, not arbitrary profile text. Search results omit identity and family data.

Migration `0020` adds owner-scoped draft attachments. POST/GET/PATCH/DELETE `/api/v1/student-intake/drafts/{id}/attachments[/{attachment_id}]` stage, restore, link or remove files using draft versions. Existing PDF scanning/content/size and photo normalization rules apply. At most ten PDFs and one photo are retained per draft. Downloads require authenticated draft ownership and use no-store responses.
