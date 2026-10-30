# Phase 4: Connected Outreach, Alerts and Placement Analytics

## Workspace and existing-page entry points

- `/placement/outreach`: company opportunities, stage table/board, owner/due/search filters and pagination.
- `/placement/outreach/:id`: people, exact message preview/review, durable delivery history, internal tasks, meetings, candidate previews, drive handoff and attribution.
- `/placement/follow-ups`: due/today/upcoming/unassigned/completed CRM tasks with complete, reschedule, snooze and reassign actions.
- `/companies/watchlists`: company, saved prospect/search, contact and requirement subscriptions; source evidence, pause/frequency/preferences, check history and read state.
- `/placement/analytics`: real cohort metrics, denominators, source/engagement/aging/branch breakdowns and paginated record drilldowns.
- `/settings/integrations/communications`: existing SMTP status, local capture mode, sender and batch/daily limits, approved starter templates and guarded synthetic demo.

Company 360 adds Prepare Outreach, Schedule Meeting and Watch Company. CRM company/contact details prepare the same flow. Saved company prospects expose watches and converted companies expose outreach. Matching shortlists expose Prepare Candidate Submission. The existing Communication Center links to outreach; drive details link back to the frozen outreach handoff context. Existing APIs remain the source of company/contact, matching, task and recruitment outcomes.

## Approval and permissions

`companies.read` opens staff research; `companies.write` prepares drafts, opportunities, internal follow-ups and meetings. New explicit `outreach.approve`, `outreach.send` and `outreach.share` grants belong to placement officers. Assistants receive none of those grants. Candidate work also requires current matching/field permissions; candidate export requires `matching.export`. Integration configuration requires `admin.write`. Student users cannot browse these APIs, alerts, exports or pages. Every entity lookup, callback, job and file access rechecks tenant/actor scope.

Review approves one immutable recipient/content/attachment/sender/configuration snapshot. Editing or changes in contacts, suppression, meeting details, shortlist freshness, consent, policy or sender invalidate that snapshot. Sending requires an explicit confirmation and matching fingerprint. The existing durable outbox rechecks authorization immediately before transport; idempotency and locked college budgets prevent duplicate sends and overspending. Unknown SMTP outcomes require reconciliation and never auto-retry. Explicit SMTP rejection and test retry failures have bounded backoff. Cancellation affects unsent messages only.

A stage change never creates a reply, meeting, drive, offer or placement. Manual replies carry manual evidence; test webhook replies remain synthetic. SMTP acceptance proves submission only. Internal meetings do not imply provider confirmation, participant acceptance or attendance. Meeting invitations are separate reviewed messages with exact ICS attachments. Calendar conflicts use the existing coordinator/resource machinery.

## Candidate sharing

Only selected included shortlist students and the explicit professional-field whitelist are exported. Identity/government, financial, health and unrelated Student 360 fields are excluded. Snapshot metadata includes requirement version, matching date and manual selection. Current profile declaration and recruiter sharing consent are checked per student; the latest consent row wins. Stale matching, revoked consent, expired/revoked export or changed shortlist blocks approval, transport and private download. Approved previews use the existing private CSV export worker with a 24-hour expiry. No anonymous student directory, public link or new document store is introduced. Revocation blocks future access; it cannot recall downloaded or emailed copies.

## Integration configuration and limits

Development defaults to local message capture and no external delivery. Existing `SMTP_HOST`, `SMTP_PORT`, `SMTP_TLS`, `SMTP_SENDER`, `SMTP_USERNAME`, `SMTP_PASSWORD` plus `EXTERNAL_DELIVERY_ENABLED=true` configure outbound SMTP. Configure secrets on the server; never paste them into the app. The settings page must select external mode and the exact authorized sender before real sending. No credentials are necessary for normal local use. MIME HTML and attachments extend the existing standard-library email adapter ([Python email documentation](https://docs.python.org/3/library/email.message.html)).

There is no connected mailbox/OAuth, live reply synchronization, SMTP delivery webhook, calendar provider, secure public candidate-link service or email digest transport in this repository. Capabilities explicitly report those unavailable. Watch digest preference creates internal review evidence; it does not silently email. Saved-search watches reuse licensed provider configuration, existing request budgets, retention checks and backoff. Funding changes never assert hiring. Optional AI uses the existing structured matching endpoint and minimal company/approved requirement facts, produces an editable suggestion and cannot send, approve or add student claims automatically. No live AI invocation is required.

Default outreach limits are 50 recipients/batch, 200/college/day and 100/user/day; officers can lower/bound them in settings. The existing communication worker handles message delivery; the existing CRM reminder scheduler checks at most 10 due watches per tick and creates internal alerts. No second queue, secret store or scheduler is added. Costs remain unavailable when providers supply counts but no billing data.

## Migration and recovery

`0025_connected_outreach` follows `0024_placement_matching`: seven tenant-scoped outreach/audit/watch tables, additive CRM/calendar/communication fields, nullable staff-only message targets and three explicit officer grants. Existing company/contact/task/calendar/outbox/export tables are reused. Before applying, back up the database and private storage, restore-test the dump, then run `python -m alembic -c backend/alembic.ini upgrade head`. Audit retention makes downgrade forward-only. Fresh PostgreSQL migration and restricted database-role tests are included.

## Local demo and verification

Use an isolated test database with `OUTREACH_DEMO=true` and `PLACEMENT_MATCHING_DEMO=true` (also `COMPANY_DISCOVERY_DEMO=true` and `CONTACT_DISCOVERY_DEMO=true` for earlier-phase synthetic searches), keep `ENVIRONMENT=test` and `EXTERNAL_DELIVERY_ENABLED=false`. Sign in as a fixture officer, open Communication Integrations and choose Create / reuse synthetic local demo, or POST `/api/v1/outreach/demo`. This labels synthetic stages, draft/approved/test-accepted/test-bounced messages, manual versus test-synchronized replies, due tasks, internal meeting, consented candidate preview, watch update and synthetic recorded recruitment outcomes. Two issued offers for one student demonstrate distinct-student counting. Never seed this into a live institution database.

Local test webhook is disabled outside guarded demo mode. `OUTREACH_TEST_WEBHOOK_SECRET` signs `timestamp + "." + raw_body` using HMAC SHA-256; `X-Outreach-Timestamp` and `X-Outreach-Signature` headers, 180-second freshness, bounded body and unique event identity prevent unauthenticated/replayed fixture events. Only local deliveries are accepted. This is not a production SMTP webhook.

Run `python scripts/validate_security.py` for isolated PostgreSQL migrations and backend regression; `flutter analyze`, `flutter test`, and `flutter build web --release --no-wasm-dry-run` in frontend. Tests cover tenant/permission denial, edits and stale approval, suppression, local capture, retries/unknown states, signed test events, locked concurrent budgets, meeting retries, restricted candidate fields, consent/revocation/downloads, alerts and distinct offers/students/joining. All test transports are synthetic; no real external messages are sent.

## End-to-end walkthrough

Discover company → Save prospect → Find recruiter → Review and add/link business contact → Create and approve requirement → Match students → Save shortlist → Prepare outreach → Save draft → Preview exact recipients/content/files → Approve → Explicit test send → Create/complete follow-up → Prepare internal meeting → Separately review invitation → Create/link drive → Record interview attendance, issued offers, acceptance and confirmed joining in existing modules → Inspect analytics and exact record drilldowns.

Live SMTP credentials and delivery behavior, production AI/provider rights, mailbox/calendar integrations and deployment security checks still need operator validation. Local success is not a production-readiness claim.

## Recorded local validation

- Full isolated PostgreSQL regression: 268 passed. Latest outreach regression after final fixes: 15 passed; security/outreach follow-up: 26 passed. These runs overlap and must not be added as unique test totals.
- Flutter full suite: 209 passed; latest focused outreach checks: 5 passed. Dart analysis clean. Release web build passed.
- Working database upgraded to 0025 after isolated backup restore verification. Counts preserved: 20,003 students, 310 companies, 21,099 applications, 201 offers; zero outreach demo opportunities in the working database.
- Isolated synthetic API acceptance: earlier-phase demo searches, current consent preview/private export, task completion, internal meeting, actual draft drive and frozen backlink, every metric drilldown total matching its metric, and student direct API denied with 403.
- Browser acceptance includes discovery/prospect/recruiter context, matching shortlist action, draft/review/explicit test capture, task completion, internal meeting invitation preparation, candidate preview/export, watches/read state, analytics drilldown, drive/backlink and 390px layout.
- Evidence: `.runtime/connected-outreach-validation.json`, `.runtime/outreach-acceptance.json`, `.runtime/outreach-mobile.png`, `.runtime/outreach-drive.png`. Local fixture services are stopped after acceptance. No real external communications were sent.
