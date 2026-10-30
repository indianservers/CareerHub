# Phase 3 communications configuration

External delivery is **disabled by default**. Local previews remain available. Deployment administrators may configure TLS SMTP and official WhatsApp Cloud API credentials and set `EXTERNAL_DELIVERY_ENABLED=true`; an officer must then explicitly choose external mode for the channel. No live credentials were supplied and no external messages were sent during implementation.

## Local workflow

Open Communication center, initialize the twelve standard templates, select a channel/template and audience, preview sample rendered messages and the full recipient count, then confirm Queue local messages. The UI binds the review to the exact audience/template version for five minutes; changes require a new review. API callers may queue local jobs directly with an idempotency key. Templates support only student_name, company, job_role, drive_date, venue and application_deadline, without arbitrary formatting/attribute access.

Audiences include explicit students, department, batch, company applicants, drive applicants, saved eligible evaluations, finalized shortlist members, interview candidates and selected applications. A saved eligible audience is a saved-result selection, not a new official eligibility decision. Use the eligibility engine to refresh decisions. Audience size is limited to 2,000; displayed examples are limited to five. Invalid/cross-institution IDs are rejected.

The database worker processes bounded batches, claims rows using skip-locked transactions, resumes queued rows after restart and rechecks consent/channel state. In-app messages become available in the linked account's notification inbox. Email/WhatsApp messages require affirmative recorded consent; missing consent and opt-outs produce suppressed records. Local processing records local_preview, with no provider ID. It never reports delivery. Failed records permit at most three attempts with exponential backoff; ambiguous external sends are never automatically retried in this local build.

Students manage their own email/WhatsApp consent under Notifications. Officers may record documented consent through POST /api/v1/communications/consent; assistants cannot grant another student's consent. Channel configuration and template approval/editing require an officer. Assistants can prepare and queue authorized local batches and inspect institutional history.

## Event integration

Application submission/status, shortlist publication, interview scheduling/rescheduling/results, released offers/decisions/joining, academic verification pending/updates, certificate verification updates and calendar reschedules write transactional notification events. Internal offer draft/approval events are retained as internal_only and are not delivered to students. Drive publication/opening uses saved eligible audiences; closure/cancellation uses applicants. Audience fan-out progresses in chunks of 100 with stable child IDs. Due-soon offer/application deadlines and joining reminders are checked approximately once per minute, in bounded chunks. Events create an in-app notification for a linked account; configured local email channels also create consented local previews. WhatsApp event previews additionally require a recorded approved provider template. Generic event bodies do not disclose private evaluations or comments.

Generated inbox entries provide read/unread, priority, category and history. Counts are user-specific, and another user's notification IDs return 404. Provider secrets, academic marks and private document storage paths never appear in these payloads or request logs.

## Prepared provider boundary

SMTPAdapter prepares a standards-based text email. WhatsAppCloudAdapter prepares an official Cloud API template payload and validates international numbers/template names. Both adapters now implement authenticated network transport behind the deployment switch. SMTP requires SSL or STARTTLS with certificate verification. WhatsApp uses the configured Graph API version and sender number, approved templates and HTTPS. Sender/domain setup, provider account approval and live sandbox/device tests still require the institution accounts. Local mode is functional without these services.

The WhatsApp callback preparation supports GET challenge verification and HMAC-SHA256 validation of the raw POST body, with constant-time comparison, bounded payloads, known provider message IDs, monotonic sent/delivered/read handling and replay-safe updates. It cannot turn a local_preview or suppressed message into delivered. Unconfigured callbacks return 503. Tests use synthetic signed callbacks; no Meta account has been connected.

Optional secrets are read from the environment/.env using SecretStr settings: WHATSAPP_APP_SECRET and WHATSAPP_VERIFY_TOKEN. SMTP_SENDER is used only by email preparation. Never paste secrets into the provider configuration screen or Git. See .env.example. The official [Meta SDK webhook documentation](https://whatsapp.github.io/WhatsApp-Nodejs-SDK/api-reference/webhooks/start/) describes challenge verification and x-hub-signature-256 checks. No personal WhatsApp sessions or unofficial browser automation are used.

## Existing drive and DataGrid drafts

The Existing drive drafts page preserves the original frozen audience. Officer approval changes draft to ready; Queue local dispatch submits that approved draft to the same outbox worker. Plain-text email content (including literal braces) is preserved exactly. WhatsApp drafts require selection of a recorded approved provider template. A source-draft idempotency key and row lock prevent duplicate batches even when another authorized officer/assistant replays the action. queued_local means queued for local processing, never external delivery.

## Durable external dispatch and recovery email

External dispatch runs independently of the local inbox and report workers. Consent, enabled channel, recipient and approved WhatsApp template are checked again before dispatch. A committed `submitting` claim precedes network activity. Accepted messages become `submitted`, not delivered. Rate-limit rejections receive bounded backoff; timeouts, interrupted submissions and ambiguous responses become `reconciliation_required`, preventing blind duplicate sends. An officer can reconcile a confirmed provider reference or record evidence that a message was not sent before requeuing. Known provider submissions cannot be requeued as not sent. WhatsApp signed callbacks advance delivery state.

Configure `SMTP_HOST`, `SMTP_PORT`, `SMTP_TLS`, `SMTP_USERNAME`, `SMTP_PASSWORD`, and `SMTP_SENDER` privately. Configure `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, the account-supported `WHATSAPP_API_VERSION`, app secret and verification token for WhatsApp. Secrets are never accepted by the channel configuration screen. Enabling `RECOVERY_EMAIL_ENABLED` sends password reset tokens over the configured SMTP transport; default development mode retains the private outbox. Reset responses do not disclose account existence.

Scheduled report email is explicitly requested by its owner and targets that owner's account only. Report and external-delivery workers retain uncertain outcomes for review. SMTP acceptance does not establish final mailbox delivery; no DSN provider integration is claimed.

## Durable account-recovery delivery

With recovery enabled, reset requests commit an encrypted token and queued delivery before SMTP activity. The authentication-account worker durably claims each submission, clears ciphertext after confirmed submission, and expires/invalidates outstanding tokens. Interrupted or ambiguous submissions become reconciliation_required and are never blindly retried. Password reset/change invalidates all existing reset tokens. Default local outbox mode remains available; SMTP account acceptance still requires institution-controlled verification.
