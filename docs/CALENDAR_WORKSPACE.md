# Recruitment calendar workspace

The `/calendar` workspace now combines scheduling, readiness and interview-day operations. Existing interview progression, attendance, rescheduling proposals and institution boundaries remain authoritative.

## Using the workspace

- Switch between Month, Week, Day, Agenda and Resources. Week and Day use hourly positioning and overlap columns; Resources uses room lanes. Narrow screens use an agenda for the same selected date range.
- Use the mini-month navigator, date heading, Today, or Alt+Left/Right/T/N. Filters, date, timezone and view are saved per user. Named views are private to their creator.
- Click an empty slot or drag a range to create an activity. Start/end controls accept dates and times, with duration presets. Drag an event or its lower edge to preview a move or resize; the details panel also offers keyboard-accessible time controls.
- Crowded month cells show three events and a link to that day's schedule. Events spanning midnight appear on every day they overlap. The UI reads every API page for the selected range.
- Open event details for drive links, coordinator/resources, affected students, readiness checks, notes, HTTPS meeting links, reminder settings, buffers, dependencies and recruiter RSVP.
- Use Calendar tools for slot suggestions, batch interviews, the interview-day desk, blackouts/holds, venue creation, working hours, ICS transfer and provider connections.

## Placement scheduling

Slot suggestions search seven days in 15-minute increments and return up to 20 chronological options. They check recorded student, coordinator and resource conflicts, blackouts and configured working hours. They do not infer external recruiter availability. Chosen slots are checked again on creation.

Batch scheduling supports up to 200 selected candidates and 12 panels per preview, within a window of up to 14 days. Candidates are assigned in stable input order to the earliest available panel. Existing lifecycle checks enforce qualified applications and previous-round clearance. A five-minute preview stores the exact proposed assignments and application versions; confirmation revalidates and commits atomically. Repeating confirmation does not create duplicates.

Institution-wide or scoped blocks can represent exams, classes, holidays, breaks, focus time, absence and tentative holds. Blocks expire in effect at their end time. Adding a block does not silently move existing appointments. Buffers and predecessor/successor constraints are checked during new scheduling and calendar rescheduling. Materialized recurring series support daily/weekly intervals and up to 52 occurrences, with atomic creation and individual occurrence exceptions.

The interview-day desk refreshes every 30 seconds. It uses authoritative attendance and interview results, with additional waiting/interviewing/delayed states. Wait values are estimates from scheduled times, not measured queue telemetry. Completion/results remain in the reviewed interview workflow.

## Recruiter booking

Find slots, then choose **Create recruiter booking link**. The link offers up to ten slots and defaults to a 24-hour expiry. Bearers can accept, decline or mark the invitation tentative without seeing the institution calendar. Acceptance revalidates availability under the institution schedule lock. Accepted/declined links cannot be reused. Links are not sent automatically.

## External calendars and reminders

ICS export is a snapshot of fetched event records. ICS import previews up to 200 concrete events, preserves UID duplicate protection and commits atomically. Imports accept UTC/IANA-timezone concrete events; recurrence rules must be expanded by the source calendar. Imports do not silently discard recurrence rules.

In-app reminder banners appear while the calendar is open. Background push/email/WhatsApp reminder delivery is not included.

Google Calendar and Microsoft Outlook support explicit, private, one-way publication to the connected institution account. Review the individual event before publishing from its details. The UI records published versions and identifies copies needing an update. No attendees or student records are included. Provider edits and external availability are not imported, and publication is not automatic.

Configure on the server:

```text
CALENDAR_ENCRYPTION_KEY=<Fernet key>
CALENDAR_GOOGLE_CLIENT_ID=<OAuth client ID>
CALENDAR_GOOGLE_CLIENT_SECRET=<OAuth client secret>
CALENDAR_GOOGLE_REDIRECT_URI=http://localhost:8018/api/v1/operations/calendar-connections/google/callback
CALENDAR_OUTLOOK_CLIENT_ID=<OAuth client ID>
CALENDAR_OUTLOOK_CLIENT_SECRET=<OAuth client secret>
CALENDAR_OUTLOOK_REDIRECT_URI=http://localhost:8018/api/v1/operations/calendar-connections/outlook/callback
CALENDAR_CREDENTIALS_PATH=.runtime/calendar-private
```

Use HTTPS callback URIs for hosted environments and register the exact callback in each provider console. Calendar connections require administrator permission and OAuth consent. Tokens are encrypted on disk; the encryption key must be managed separately. Disconnecting keeps existing provider copies. Live provider acceptance requires real credentials and consent; automated provider tests use mocked HTTP responses.

Provider references: [Google event creation](https://developers.google.com/workspace/calendar/api/v3/reference/events/insert), [Microsoft event creation](https://learn.microsoft.com/en-us/graph/api/calendar-post-events?view=graph-rest-1.0), [Microsoft OAuth authorization code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow).

## Data and validation

Migrations 0028 and 0029 add calendar planning, preferences, booking and publication tables. Student database roles cannot read these staff-only tables. API writes enforce permissions, institution scope, optimistic versions and scheduling locks.

```powershell
.venv/Scripts/python.exe scripts/test_calendar_postgres.py
cd frontend
flutter analyze
flutter test test/calendar_workspace_test.dart
flutter build web --dart-define=API_BASE_URL=http://localhost:8018/api
```

The PostgreSQL runner creates and removes its own uniquely named test database, keeping other chats' test databases untouched. The display editor supports searchable IANA timezones and daylight-saving-aware conversions. Two-way provider reconciliation, background reminder delivery and automatic timetable ingestion remain outside this implementation.
