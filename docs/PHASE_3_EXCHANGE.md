# Phase 3 exchange templates and reports

Existing linked Student 360 workbooks and academic imports remain in the Student 360 administration tools. Company CSV/XLSX imports remain in the CRM workflow. Operational imports are available at /operational-imports.

- GET /api/v1/exchange/contacts/template: canonical company_id and HR fields. Preview supports 1–500 rows/2 MB, validates scoped companies and rejects duplicates without overwriting. Import non-primary contacts; primary contact changes require explicit CRM review. Successful preview returns an actor-bound five-minute token; confirmation is atomic and idempotent.
- GET /api/v1/exchange/offers/template: canonical OfferInput columns, including application_id, offered_at, compensation components, currency, work location, joining_date and timezone-aware acceptance_deadline. Preview validates row fields and business rules before using the existing reviewed bulk-operation service. Imports create drafts; approval/release remain separate authorized transitions. Limit: 500 rows/2 MB.
- GET /api/v1/lifecycle/results/template?round_id=...: interview IDs, current versions, recommendation and rubric score columns. Existing result CSV/XLSX preview supports 2,000 rows/5 MB, rejects stale versions and commits through the bulk confirmation service.

All previews report errors without silently overwriting records. No partial commit mode was added to operational imports. Workbook expansion and upload sizes are bounded; formulas are not executed. Import permissions are checked independently of the Flutter route.

Custom reports at /custom-reports support student, company, drive, interview and offer datasets, selected authorized columns, nested filters, sorting, up to three grouping fields, approved count/distinct/sum/average/minimum/maximum/median aggregates, saved personal definitions and CSV/XLSX/PDF. SQL text is never accepted. Monetary aggregates must be grouped by currency. The builder processes at most 50,000 source records; PDF is limited to 1,000 result rows/10 columns; the preview explicitly shows at most 100 result rows. CSV/XLSX exports escape formula-like text. The existing asynchronous grid exporter remains preferable for large routine exports.

Grid aggregation uses SQL over the complete filtered dataset, including grouped counts/distinct/sum/average/minimum/maximum. Salary summaries require currency grouping. Grid aggregate controls and saved query definitions use the same whitelist and field privacy policy as ordinary grid filtering.
