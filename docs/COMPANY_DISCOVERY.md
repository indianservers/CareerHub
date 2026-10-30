# Company & Startup Discovery — Phase 1

Phase 1 adds company research and deliberate conversion into the existing CRM. It does not discover recruiters, match students, send messages, automate LinkedIn, or schedule alerts.

## Pages and navigation

- `/companies/discover`: provider search, editable filters, AI filter preview when configured, table/cards, column visibility, current-page selection, preview, saved searches, a mobile filter drawer and bounded pagination.
- `/companies/prospects`: persistent research queue with search, source/status/owner/tag filters, table/cards, bulk owner/tag updates, archive/restore through research status, and conversion.
- `/companies/prospects/:id`: Overview, Sources & Data, Notes & Activity tabs; officer values and source conflicts remain separate.
- `/settings/integrations/company-discovery`: administrator-only capabilities, setup guidance and tenant usage summary. It never accepts or returns secrets.

The existing Companies page has an icon-labelled **Discover Companies** button. The shared Company Management menu includes Discovery and Saved Prospects. Institution settings link to discovery integrations. Every page includes breadcrumbs; returning from details preserves non-sensitive query/view state. Transient result state is kept in session memory for at most ten minutes, with at most ten searches; it is not persisted to disk or browser storage. Viewing a preview/details does not call the company provider. Refreshing external facts is explicit.

## Database and permissions

Migration `0022_company_discovery.py` follows `0021` and creates `company_prospects`, `company_prospect_sources`, `company_discovery_searches`, `company_prospect_activities`, `company_discovery_usage` and `company_prospect_imports`. Indexes cover tenant scope, identity/domain uniqueness, source identifiers, owners, status and relationships. Saved-search removal is soft deletion; saving that name again restores the same record. There is no permanent prospect deletion endpoint.

Existing `companies.read` authorizes discovery, prospect research and imports. Existing `companies.write` authorizes conversion through the existing `save_company` service. Owner reassignment and integration/usage administration require `admin.write`. Students are rejected at the API and page boundaries; new tables are excluded from student database grants. PostgreSQL role provisioning must be rerun after deployment migrations. All reads, writes, source identities and activities are college-scoped. Prospect mutations use optimistic versions and row locks. Conversion locks the source prospect, preserves its source/activity trail, records actor/time, and returns the existing company on retries.

Saving uses short-lived, actor/tenant-bound signed result receipts. Clients cannot invent provider facts or provider identities. Prospect/source constraints prevent duplicate provider IDs or normalized website domains. Directory matches compare normalized domains/provider links; names are possible-match warnings. Existing company validation remains authoritative. Officers must explicitly choose creation or linking; search never populates the Companies directory. Converted demo companies are marked with a `discovery-demo` tag and explicit fictional-source notes.

## Provider configuration

Backend environment variables (see `.env.example`):

- `COMPANY_DISCOVERY_DEMO=false`: explicitly enable synthetic local fixtures with `true`.
- `CRUNCHBASE_API_KEY`: private provisioned key, never put it in frontend configuration.
- `CRUNCHBASE_DISPLAY_ALLOWED=false`: enable only after confirming licensed internal display rights.
- `CRUNCHBASE_RETENTION_ALLOWED=false`: separately confirm saving, retention and conversion/reuse rights. Provider-data export is disabled in Phase 1.
- `DISCOVERY_REQUESTS_PER_MINUTE=10`, `DISCOVERY_REQUESTS_PER_DAY=100`: persistent per-user attempt limits.
- `DISCOVERY_MAX_PAGES=10`: bounded, signed cursor traversal; page size is limited to 25.
- `DISCOVERY_AI_URL` and optional secret `DISCOVERY_AI_KEY`: trusted HTTPS structured-filter service described below.

Crunchbase requests use the official fixed API host and header authentication, with no redirects or arbitrary URLs. The adapter provides capabilities, normalization, search, explicit details refresh, reference lookup and pagination metadata. Its [authentication/limits](https://data.crunchbase.com/docs/api-essentials), [search schema](https://data.crunchbase.com/reference/searchorganizations) and [cursor pagination](https://data.crunchbase.com/docs/paginate-search-results) follow the current official guides checked on 30 October 2026.

Name search uses `identifier contains`; location and industry use deliberately selected provider identifiers rather than ambiguous text guesses. Employee ranges are documented provider buckets. Founding years use date boundaries; latest-round stage/date, total funding in USD and operating status use supported predicates. See [market landscape queries](https://data.crunchbase.com/docs/build-a-market-landscape), [funding-stage/date queries](https://data.crunchbase.com/docs/find-early-stage-companies) and [field operators](https://data.crunchbase.com/reference/available-field-types-operators). Company startup/SME/enterprise classification and website-availability filtering are disabled for live Crunchbase because this adapter does not establish those semantics from the documented fields/operators. They are supported by the labeled local fixture provider. No funding event is treated as hiring evidence. Missing output fields remain unknown.

Paid calls are explicit and bounded. A shared PostgreSQL transaction advisory lane permits only one in-flight request per key across replicas; the authentication connection enforces a shared 180-attempt/minute budget, below the documented key limit. Each retry also consumes the user's quota. Requests time out, retry eligible transient failures at most twice, and surface 429 with Retry-After instead of retrying early. Invalid credentials/package access, malformed responses and timeouts have safe messages without raw provider errors or secrets. Provider failure never selects demo data. A page-local saved/directory filter may reduce a provider page; partial state explains this and never fetches extra pages implicitly. No raw provider payload or persistent discovery cache is stored; saved normalized source facts require explicit rights.

## Optional AI filter service

The endpoint is supplied by trusted deployment configuration, never by user input or model output. The backend sends only the user's company-search text, supported filter names, a fixed classification instruction and a strict JSON schema. It sends no student records, personal profiles, database credentials or company descriptions. The service must return:

```json
{"filters":{"city":"Hyderabad","founded_min":2021},"unsupported":["Exact 10–200 employee interval is not a provider bucket"]}
```

For live location/industry criteria, the interpreter never trusts model-generated reference identities: it returns the criterion as an explicit instruction to select a value in the provider picker and removes it from executable filters. Unsupported provider criteria are similarly listed for review. Names and ambiguous locations are never guessed or resolved by an arbitrary model action. The UI shows the interpreted filters as removable/editable chips and lists unsupported criteria. It does not run a search until the officer chooses Search. Unknown fields, arbitrary SQL/code, company lists and action requests fail schema validation. There is no write/tool-execution capability. If the service is absent or fails validation, normal search/filtering remains available. `DISCOVERY_AI_KEY` is sent only as a backend Authorization bearer header. No model-specific SDK is required; institutions can connect an existing classifier that implements this narrow contract.

## Manual CSV/XLSX import

Download either template from Import Prospects. XLSX uses a **Company prospects** sheet and an Instructions sheet. Both formats use the existing hardened exchange parser, including archive expansion/formula checks. Limits are 2 MB and 500 rows. The UI reads headers, offers labelled target-field dropdowns, validates mappings, shows row errors and duplicate/company-match warnings, then requires explicit commit. Imports are atomic and retry-safe and never create directory companies directly. Existing prospect notes/overrides are preserved when duplicates are reused. No provider export is exposed; generated templates contain only fixed safe headers/instructions. Imported text is displayed as text, not HTML or executable instructions.

## Running locally

Use the repository's normal dependency installation, database configuration and frontend launcher. With a local development database backed up, run:

```powershell
$env:COMPANY_DISCOVERY_DEMO='true'
.\.venv\Scripts\python.exe -m alembic -c backend/alembic.ini upgrade head
.\.venv\Scripts\python.exe -m uvicorn backend.app.main:app --host 127.0.0.1 --port 8018
```

Synchronize `.venv` with `backend/requirements.lock.txt` first. If a running Windows process holds an older package open, restart that process before upgrading; this session used the separately upgraded `.runtime/completion-venv` environment for validation. Run Flutter with the normal project settings/API URL, sign in as an existing authorized officer, open Companies → Discover Companies, then select **Use labeled local demo**. No paid credentials are required. Demo is never enabled implicitly by a failed request. To use the retained disposable acceptance fixture, set the demo variable in the shell and run `scripts/preview_release.py <retained-release-artifact-directory>`; this does not reset the working database.

The new feature does not require or enable the later three phases. Real Crunchbase and AI-service credentials were not supplied; live account/package/licensing and real AI inference acceptance remain pending. Fixture/fault-injection checks do not certify live integration.

## Local verification results — 30 October 2026

- Full isolated PostgreSQL run: **219 passed**, with fresh migrations (`.runtime/security-validation-eiqw1ew_/validation.json`).
- Final focused discovery and actual service-role checks: **15 passed** (`.runtime/security-validation-2w8ochm_/validation.json`). Final SQLite feature/normalization checks: **14 passed**, including unknown currency, malformed optional fields, untrusted AI references and unsupported exact employee intervals. These overlap and are not combined into a fabricated unique count.
- Final full Flutter suite: **193 passed**; analyzer clean; release web build passed. Evidence: `.runtime/discovery-full-flutter-final.log`, `discovery-analyze-final.log`, `discovery-web-build-final.log`.
- Browser acceptance on the synthetic disposable fixture covered desktop search/filtering/preview, saved detail tabs, notes/tags/status surviving reload, deliberate conversion opening the existing Company workspace, the existing Companies directory and new navigation, mobile Saved Prospects/previews at 390×844, CSV file selection/mapping/validation/commit and its persistent saved row, and direct student-route denial after signing in as a synthetic student.
- Screenshots: `.runtime/discovery-notes-browser.png`, `discovery-mobile-browser.png`, `discovery-student-denied.png`. Structured evidence: `.runtime/company-discovery-validation.json`. An earlier browser-control tab stalled; the checks continued in a fresh tab in the same browser. The Companies directory loaded correctly there.
- The working local development database was backed up to `.runtime/backups/placement-20261030-114400.dump`, then additively upgraded to `0022`. Business records were not reset. Restart the normal backend/frontend with the current code/build and synchronized dependencies to use the feature.
- Real Crunchbase and real AI inference were **not tested** because neither integration is configured. Provider transport failures/retries, supported predicates, shared budgets, strict AI schemas and missing-service behavior were exercised with mocks. No paid provider call, recruiter discovery, student matching, outreach or LinkedIn automation was performed.
