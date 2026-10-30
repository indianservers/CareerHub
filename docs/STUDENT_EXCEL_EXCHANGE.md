# Student Excel import and export

Open Students → Import → Download Excel template. The application adds the current college's Catalog sheet to the template. Exact catalog names or IDs are accepted for departments, courses, campuses, batches, specializations, grading schemes and skill catalogs. Names must be unique within that college.

The template has 26 input sheets, an Instructions sheet and a Field guide. It covers the master profile, identity, contacts, guardians, addresses, emergency contacts, Class 10, Class 12, Diploma, academic gaps, degrees, semesters, subjects, exam attempts, skills, certifications, languages, training, achievements, activities, projects and members, internships, work experience, placement preferences and consent. Actual photos and document binaries are uploaded through Student 360; workbook fields can reference already uploaded evidence. Verification and placement outcomes cannot be fabricated by importing profile data.

Use one student_code across sheets and stable record_key values for related rows. degree_key, semester_key, subject_key and project_key link to another sheet's record_key. Leave unused sheets empty. Required fields have amber headers. Dropdowns help with enumerated values. Percentages use values such as 85.5; dates use YYYY-MM-DD; identity and phone fields use text formatting.

## Review before saving

Preview validates field types, links and college scope without saving student data. Files are limited to 10 MB, 5,000 rows per sheet and 10,000 linked rows in total. XLSX and UTF-8 CSV are supported. Formula cells and unknown populated worksheets are rejected. Row errors identify the sheet and row.

Potential students match by case-insensitive student code, roll, registration or admission number, email, or exact Aadhaar. Shared phone numbers and names alone are not proof of identity. Identifiers repeated under different student codes within a workbook require combining the duplicate input rows first. Related rows match by stable key or section-specific keys such as guardian relationship, address type, subject code, skill name and certificate title/issuer.

Changed existing rows require an explicit choice:

- Skip this row. Skipping a master row skips that student's linked rows.
- Fill empty fields. Existing non-empty values remain unchanged.
- Replace supplied values. Only populated input cells are considered; blank cells never erase existing data.

If identifiers point at different students, the operator must choose a matching student or skip the input. The existing student code is preserved when an imported code acts as an alias. Conflicting identifiers that violate uniqueness still fail validation. Exam attempts are append-only and cannot be replaced; import a new supplementary/revaluation attempt instead.

Apply choices and validate again, then confirm the import. The default commit is atomic: any row error rolls back all student changes. A stale matching record blocks the merge; uploading again refreshes an uncommitted preview. Preview jobs are private to the creating officer and expire after 24 hours. Reconfirming a committed job does not duplicate data. Existing change-history and verification reset rules apply to merges.

## Export

Directory exports support CSV and Excel, selection or a frozen all-matching snapshot, and reviewed columns. Officers can choose Full Student 360 workbook for all profile sections, including contacts and guardians, limited to 1,000 students. Assistants retain the existing permitted directory fields.

Aadhaar is always exported as `XXXX XXXX 1234`, including officer exports. Raw Aadhaar is excluded from directory exports and masked in profile Excel/CSV and import previews/history. Spreadsheet formula prefixes are escaped. Numeric/date profile values stay typed in Excel. Full profile exports are reports, not lossless import backups: the masked Aadhaar must not replace the original, and document files and verification state are not included.

No schema migration was needed: reviewed decisions, record versions and outcomes use the existing student_import_jobs records. New API: POST /api/v1/students/import/review. Existing template, preview, commit and export endpoints were extended.
