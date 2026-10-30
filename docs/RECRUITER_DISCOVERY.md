# Phase 2: HR & Recruiter Discovery

Implemented on the existing FastAPI/SQLAlchemy/PostgreSQL and Flutter CRM. This phase contains professional research, manual/imported prospects, source review, independent email deliverability checks, and deliberate HR conversion. It does not add student matching, outreach, alerts, scraping, connection requests or LinkedIn messaging.

## Routes and navigation

- `/companies/recruiters/discover`: capability-aware search, editable title presets/filters, table/cards, preview, pagination, saved searches, AI interpretation review, manual entry and CSV/XLSX import.
- `/companies/recruiters/prospects`: college-scoped saved records, search/status filters and bulk changes, archive/restore and paid processing of at most five selected contacts.
- `/companies/recruiters/prospects/:id`: Overview, Sources & Verification, Notes & Activity; officer corrections, ownership/tags/status, associations, LinkedIn manual relationship evidence, business channels and explicit conversion preview.
- `/settings/integrations/contact-discovery`: administrator-only configuration status, documentation, license gates and estimated usage. Secrets are configured on the server, never entered in this screen.

Companies and HR Contact Manager have discovery buttons. Company details and Phase 1 company prospect details prefill company name/domain and provide a return link. Recruiter records link to company/company prospect/HR contact. HR detail returns all linked research IDs, including records linked to an existing contact.

## Selected adapters and current documented contracts

Checked against official documentation on 2026-10-30:

- **Apollo**: [People API Search](https://docs.apollo.io/reference/people-api-search), [filter examples and authentication](https://docs.apollo.io/docs/find-people-using-filters), [People Enrichment](https://docs.apollo.io/reference/people-enrichment). It separates professional search from paid business enrichment. Search uses `POST https://api.apollo.io/api/v1/mixed_people/api_search`; business-only enrichment uses `POST https://api.apollo.io/api/v1/people/match`. Authentication uses server-side `x-api-key`. Plan, endpoint access and licensed display/retention remain deployment requirements; documented zero search credits do not guarantee free account access.
- **Hunter**, independently: [Email Verifier and authentication](https://hunter.io/api-documentation/v2#email-verifier), [data-plan API](https://help.hunter.io/en/articles/12149400-hunter-api-for-data-plans). Fixed HTTPS `/v2/email-verifier` with server-only `X-API-KEY`; email query parameters are handled by an unlogged urllib transport with redirects prohibited. No personal phone lookup. A 202 result remains pending; explicit status checks after 60 seconds reuse the documented pending verification request. No automatic poll/retry.

Apollo search only normalizes returned name/obfuscated surname, title, employer, supplied location and LinkedIn URL, and email availability. It discards email/phone fields even if an upstream search unexpectedly includes them. Enrichment explicitly disables personal email, phone and waterfall reveals; it drops personal-email arrays, mobile numbers, common consumer email domains and guessed/extrapolated email outcomes. Names can remain obfuscated until an officer reviews them or enrichment supplies them.

Supported live criteria: domain, company/contact location, editable titles, documented seniority, and provider email status. Saved/linked predicates filter the returned provider page; total remains the upstream total. Exact company-name/function/current-employment/boolean email-availability filters are not advertised as supported live criteria. Company name is contextual; domain search can include previous employers. Presets do not confirm responsibilities.

Professional details come from saved normalized sources; opening a page never performs paid enrichment. Refresh is a separately quoted paid operation. LinkedIn support is limited to validated supplied URLs, normal browser search links and officer-recorded relationships.

## Configuration

See `.env.example`. Set backend-only `APOLLO_API_KEY`, `APOLLO_DISPLAY_ALLOWED=true` after confirming display rights, and `APOLLO_RETENTION_ALLOWED=true` after confirming persistence/conversion rights. Without retention permission, source search can display but cannot save/enrich/convert provider facts. Provider-data export is disabled in CRM and contact-grid exports. Manual/imported records remain usable without provider credentials.

Set backend-only `HUNTER_API_KEY` to enable email deliverability checks. Actual Apollo/Hunter billing depends on the account and plan. `APOLLO_ENRICH_ESTIMATE` and `HUNTER_VERIFY_ESTIMATE` default conservatively to one credit each and cannot be set below one. Adjust upward to match the deployment's agreement. `CONTACT_USER_DAILY_CREDITS=20` and `CONTACT_TENANT_DAILY_CREDITS=100` bound estimated exposure, not vendor invoice currency. Failed/uncertain dispatches consume estimated budget. Per-user ten requests/minute and a shared credential lane with sixty requests/minute apply across workers. Timeouts are twelve seconds per upstream request; paid calls have zero automatic retries. Provider `Retry-After` values are retained when supplied.

The existing `DISCOVERY_AI_URL`/`DISCOVERY_AI_KEY` integration accepts the `interpret_recruiter_filters` task, untrusted query, allowed filters and a strict JSON schema. It returns only `filters` and `unsupported`. Unknown properties fail validation; unsupported criteria are shown for review. It never searches, enriches, verifies, generates contacts or receives student records. Standard search does not depend on AI.

## Migration and access

Additive Alembic **0023**, following 0022, adds `recruiter_prospects`, `recruiter_sources`, `contact_verifications`, `recruiter_activities`, `recruiter_searches`, `recruiter_usage`, and `recruiter_imports`. These follow existing college-scoped models and are excluded from student database grants. Run the normal backup and migration process; never recreate the working database. 0023 grants new `contacts.enrich` and `contacts.verify` permissions to the officer role only. Assistants require explicit grants; ordinary company/contact creation still requires `companies.write`. Research/save/notes/tags require `companies.read`; administrator configuration/usage/reconciliation require `admin.write`. Every resource lookup, quote and signed result is actor/college scoped.

## Data and paid-operation safeguards

Record origin, provider email labels, independent email deliverability, employment evidence and officer-recorded LinkedIn status are separate fields. Verification retains method, subject hash, provider outcome, actual checked timestamp when supplied, source and retrieval timestamp. No checked timestamp is invented when the provider omits it. Delivery is not identity/employment proof; phone format checking is not phone verification.

Manual corrections are stored separately from source facts. Refresh preserves corrections and reports conflicts. Employer/title changes mark potentially outdated/conflicting evidence; they never move an existing HR contact or overwrite its historical company. Linked records use existing company/contact services and validation. Combined company/contact creation and Phase 1 company prospect conversion occur in one transaction. Exact provider/email/normalized LinkedIn identities are reused. Name plus company is only a possible match; dots/plus-tags are retained in emails. Explicit existing-contact linking never changes business fields, archive or do-not-contact flags.

Paid execution requires a 15-minute actor/tenant-bound quote and explicit confirmation. A unique dispatch fingerprint is committed before any network call. Repeated/concurrent confirmations return existing status instead of dispatching again. Successful bulk items persist independently. Pending/uncertain/submitting outcomes are not blindly retried. Fresh completed checks require a new cost preview and a 24-hour minimum interval. For uncertain results, an administrator must check vendor records, wait at least ten minutes and record evidence using the reconciliation action; reconciliation does not invent a verification result. Hunter pending checks are an explicit separate action after 60 seconds. Review vendor records before declaring an interrupted request not sent.

Only necessary normalized fields are persisted, never raw provider payloads or a persistent search cache. Browser workspace state is in memory, bounded to ten workspaces/ten minutes; signed results expire after fifteen minutes. Administrators must align saved-record retention and deletion with their provider agreement and institutional retention policy. No new blanket retention entitlement is assumed.

## Local demo and imports

Set `CONTACT_DISCOVERY_DEMO=true` on the local backend, restart it, choose **Local demo**, and search. Fixtures are visibly fictional and disabled in production. They never replace failed live calls and cannot be sent to enrichment/verification. No external messages are sent by this phase.

Manual import supports CSV/XLSX templates, column mapping, two MB/five hundred row limits, validation preview, exact/possible duplicate review, company-match suggestions and explicit atomic/idempotent commit. Existing XLSX archive/formula protections are reused. Formula-like CSV cells are rejected. Imports retain provenance and are never labeled verified. Company matches remain suggestions until an officer deliberately chooses an association.

## Validation and live prerequisites

Focused backend tests cover normalization, unsupported filters, college/role isolation, duplicate-safe saves/conversions, paid limits/idempotency, partial failures, verification mapping, corrections and import validation. Flutter checks cover contextual prefill without automatic search, mobile demo preview, validation errors and student denial. Run the complete local suites and release build as recorded in the task validation report.

No live credentials were supplied for this task. Live Apollo/Hunter account access, response samples, credit consumption, contract display/retention rights and the optional AI service remain deployment validation prerequisites. Adapter tests use synthetic/mocked responses and do not claim live-provider success.

The separate **Review source to HR update** action shows before/after values and requires field selection and confirmation. It rechecks both record versions, uses the existing HR save service, is idempotent for repeated confirmations and refuses a different source employer. It preserves the company relationship, notes, ownership and protected flags. Recruiter and company LinkedIn URLs are validated separately so a shared company URL cannot become a person identity key.

Deployments using restricted PostgreSQL service accounts should rerun the existing database-role provisioning workflow after migration so the new tables receive staff/worker grants and forced college row policies. Student grants remain denied.

## Local validation record (2026-10-30)

The full PostgreSQL regression run passed 230 tests before the last focused refinements; the final related run passed 35 tests, and the completed Phase 2 suite passed 18 tests on disposable PostgreSQL. The final full Flutter suite passed 199 tests, the related CRM/discovery suites passed 20, analysis was clean and the final release web build passed. Desktop/mobile browser checks covered discovery, persistence, notes/tags, sources, conversion, HR backlinks, reviewed HR updates and student denial. No live provider success is claimed. Evidence is recorded in ignored `.runtime/recruiter-validation.json`. Migration 0023 was applied after a verified database backup; existing business-record counts were unchanged.
