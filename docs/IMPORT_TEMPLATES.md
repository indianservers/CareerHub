# Import templates

Every existing file-import flow provides its matching template before upload. Download the template for the destination module, fill its data sheet starting at row 2, keep headers/sheet names unchanged, then upload that same file. Review errors and proposed changes before confirming. Blank templates contain no example records that could be imported accidentally.

## Coverage

- Student master imports (Reports): server-owned CSV and Excel templates with the actual supported student/reference fields.
- Complete Student 360 profiles: one current workbook covering every supported profile/academic sheet, plus a CSV template for the selected section. Workbook columns are generated from the same schemas used by validation. Linked record-key instructions and the institution's reference-ID catalog are included.
- Company directory and CRM company imports: matching CSV and Excel templates.
- HR contact imports in CRM and Operational Imports: matching CSV and Excel templates. CRM accepts a company ID or an exact, unique company name; operational contacts use a company ID.
- Company discovery and recruiter discovery: matching CSV and Excel templates; importing saves research prospects and does not automatically convert or contact them.
- Offer draft imports: matching CSV and Excel templates. Existing selected-candidate, compensation and date validation remains authoritative. Importing does not release or send an offer.
- Round results: CSV and Excel templates with the selected round's interview IDs, current versions and rubric-specific score columns. Fill scores and recommendations before preview; stale versions remain blocked.
- All ten master catalog kinds: skills, certifications, institutions, universities, subjects, locations, hostels, transport, roles and training. Their CSV and Excel headers come from the same catalog specifications used by the editor/importer.

## Excel guidance

The first sheet is the import data table. Supporting Instructions and Field guide sheets explain required/optional values, choices, date/time formats and existing-record references. Student 360 also includes a Catalog sheet. Supporting sheets are excluded from imported data. Preserve identifiers and phone numbers as text. Use values rather than formulas. CSV carries the identical data-table headers; use the Excel template when field guidance is needed.

Blank optional values use existing server defaults. Structured Student 360 fields use JSON where the schema requires arrays or objects. Master-catalog lists retain their existing semicolon-separated format. Wrong fields, missing required values, duplicates and foreign-institution references are reported by existing validation and review flows.

## Endpoints and compatibility

New template endpoints: `GET /api/import/students/template` and `GET /api/v1/operations/companies/import/template`. Existing CRM, operational, round-result and master-catalog template endpoints now accept `format=csv|xlsx` while retaining their previous default format. Student 360 retains its default workbook and adds `format=csv&sheet=<exact sheet name>`. Discovery template routes retain their existing CSV/Excel contract.

The shared file reader rejects duplicate/blank headers, extra CSV cells and formula cells, and enforces each importer's size/row limits. Existing arbitrary-column mapping remains available in CRM and discovery, but matching downloaded templates need no mapping.

No database migration is required. Existing data, permissions, preview/confirmation and transaction behavior are preserved.

## Verification

Backend tests download the template catalog, compare CSV/Excel headers, check every Student 360 section, fill templates and pass them through the real preview/commit endpoints. Coverage includes students, companies, HR contacts, discovery, catalog entries, valid offer drafts, rubric-specific results, validation failures and unauthorized downloads. Flutter checks cover narrow-screen buttons, module/format selection, selected Student 360 sheets, disabled controls and download error feedback.

Verified locally: 127 PostgreSQL regression checks passed, plus the completed 10-test template round-trip suite (overlapping coverage); 213 Flutter tests passed, including four focused template UI checks. Dart analysis is clean and the release web build succeeds. Validation artifacts are recorded in `.runtime/import-templates-validation.json`.
