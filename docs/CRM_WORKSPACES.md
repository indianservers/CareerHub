# Company Management and HR Contact Manager

Routes: `/companies`, `/contacts`, and `/follow-ups`. Both directories use a shared Flutter CRM workspace and the existing application router/shell. Student and placement workflows retain their existing routes.

## Implemented behavior

- Company list/cards, primary-contact and hiring panels, shared activity, filters, sorting, pagination, column visibility and saved views.
- HR contact list/cards, contact activity/details/notes, inline call logging and an assignee-scoped follow-up queue with quick scheduling and advanced scheduling.
- Company/contact creation and versioned editing, contact duplicate warnings, primary contact selection, owner assignments, and officer-only archival. Unspecified fields are preserved on edits.
- Manual inbound/outbound calls, six outcomes, entered duration, date/time and notes. Save Call & Follow-up is atomic. A company lock plus a unique actor/college/request key makes retries safe; reusing a key for different content is rejected.
- Pending/completed/cancelled follow-ups, completion actor/time, safe repeated completion, editable details, rescheduling history and derived overdue status. Company/contact/drive links are checked server-side.
- CSV and one-sheet Excel imports with templates, automatic/common-header mapping, operator dropdown mapping, preview, row errors and a confirmation step. Imports do not overwrite existing companies. Likely duplicate contact email/mobile values require acknowledgment for legitimate shared contact details.
- Selected-record and full-filter CSV/Excel exports. Selection exports validate every selected ID independently of later filter changes. CSV formula prefixes are escaped. Saved views are private to their owner and support rename/delete.

Existing company, HR contact, relationship-event, job-opening and drive entities remain authoritative. Calls are relationship events, so company activity, contact activity and Call History read the same event. Hiring panels include current published jobs and requirements linked to active published drives. A contact is labeled primary only when its stored flag is set and it is active. No mockup totals or trend percentages are inserted into production screens.

## Time and reminders

`Institution.config.timezone` controls day boundaries and display times; the default is Asia/Kolkata. The API resolves picker times in that zone, including DST validation. Calls logged today counts creation time, while activity order uses the recorded occurrence time. Upcoming drives means non-draft/non-cancelled/non-completed drives scheduled within 90 days. Follow-ups due includes pending overdue items and items due by the end of the college's current day.

A persistent scheduler runs every 30 seconds, catches up after restart, locks due rows and marks reminders `available_in_app`. Rescheduling resets reminder delivery state. These are in-app reminders; there is no claim of an email/SMS/provider delivery. Browser phone/email actions open device handlers. They do not connect calls, record audio, measure duration or confirm email delivery. The native shell copies handler links as a fallback.

## Authorization and storage

All reads, counts, searches, details, writes, imports, exports and saved views enforce college scope and existing staff permissions. Students cannot access internal CRM records. Assistants can manage permitted CRM records, log calls/notes, create follow-ups assigned to themselves and complete their own follow-ups. Archival and assignment to other staff require officer permissions. Existing edit concurrency controls and audit logs are reused.

Migration 0016 adds nullable company/contact profile extensions, event call metadata and request-key uniqueness, and a related `crm_follow_ups` table. It also indexes scoped contact/activity lookups and follow-up status/due/assignee queries. Existing records are preserved. Windows uses the tzdata package for IANA timezone support.

## Bounds and responsive layout

Directory pages hold 6–100 rows. Imports accept 1–500 rows up to 2 MB. Exports allow 10,000 filtered rows or 5,000 explicit IDs. Catalogs return up to 1,000 companies/staff and 500 distinct filter options. Activity panels show the latest 200 entries; Call History and follow-up queues are paginated. No external communication is sent by the preview fixtures.

The reference desktop viewport is 1586×992. Company panels use a 65/35 split from 1200px; the HR workspace uses a 43/31/26 split from 1440px. Narrower screens retain readable lists/cards, filter drawers and full-screen record details. Long content scrolls vertically rather than squeezing three panels into tablet widths. Exact pixel parity is not claimed.

## Validation and screenshots

Final validation: 78 Flutter tests passed, Flutter analyzer reported no issues, 28 isolated PostgreSQL regression tests passed, and six focused CRM tests passed again after the final permission guards. The release web build completed successfully and migration 0016 is applied locally.

`backend/tests/test_crm_workspaces.py` covers combined filters, genuine counts, shared timelines, atomic calls/follow-ups, retries, reminders, completion, rescheduling, duplicates, partial edits, imports/exports, saved-view ownership and tenant/role restrictions. The isolated PostgreSQL runner also checks existing operations and student directory/intake regressions. `frontend/test/crm_workspace_test.dart` checks populated layouts at 390, 900, 1280 and 1586px.

Desktop screenshots render the actual Flutter widgets at 1586×992 using authenticated API responses captured from the separate SYNTHETIC-CRM college. Live browser checks additionally exercised selection, related-record navigation and call-plus-follow-up persistence. Fictional fixtures are created only by `scripts/seed_crm_preview.py`; existing colleges/accounts are not overwritten.

Screenshots in the project workspace:

- `.runtime/crm-companies-desktop.png`
- `.runtime/crm-contacts-desktop.png`
- `.runtime/crm-call-logging-desktop.png`
- `.runtime/crm-follow-up-desktop.png`
- `.runtime/crm-contacts-mobile.png`

The preview render also tested that closing an unsaved call asks before discarding its draft. Production data was not changed for visual verification; live write checks used the separately labeled synthetic college.

## Combined company onboarding

The company add/edit action collects company details and new or existing HR contacts in one guided flow. Completed steps are persisted to a private, versioned draft per officer/company, allowing recovery after refresh. Existing contacts retain fields outside the editor. Removing a new contact only removes its draft; existing contacts are not silently deleted.

`POST /api/v1/crm/onboarding` reuses the existing company/contact validation and save services in one database transaction. Any invalid contact rolls back the entire change. A user-scoped request receipt makes retries return the original result; altered content with a reused key is rejected. Duplicate review applies per contact, and at most one submitted contact can be primary. Shared editors and the drive wizard use paginated server-side company search rather than relying on the first 1,000 catalog entries.

`frontend/test/crm_onboarding_test.dart` covers create/edit payloads, multiple contacts, required-field validation, API errors and atomic retry at 390px. `backend/tests/test_workspace_completion.py` verifies rollback, retries, editing versions, draft ownership and search pagination.
