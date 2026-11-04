# Shared-domain multi-tenant enrollment

CampusHub uses one Flutter application and FastAPI backend. Each college is an
existing `Institution`, identified internally by its immutable UUID. College
names are display labels; college codes are unique, case-insensitive lookup keys.
No subdomain or separate installation is required.

## Delivered phases

1. **Institution boundary:** existing institution scoping is retained, with
   additional ORM tenant filtering, same-institution foreign-reference validation,
   immutable ownership and PostgreSQL relationship triggers. Existing institutions
   retain their IDs and become `active` through the migration default.
2. **College registration:** public registration stores an application, verifies
   email ownership, and waits for a platform operator. Approval atomically creates
   the institution and its first officer, using the existing officer permissions.
   Rejection creates neither institution nor user. Pending applications cannot log in.
3. **Student registration:** students search by name or code, confirm the location,
   and submit their identifiers. Email verification precedes college review. Only
   an officer with `users.write` in the selected institution can approve or reject.
   Approval links an unclaimed roster record only when both identifiers match,
   or creates a new student profile. Conflicting or claimed records reject the
   entire transaction, including account creation.
4. **Administration:** college officers review student requests from Settings →
   Users. Platform operators review colleges and manage institution status at
   `/college-administration`. Their `platform.manage` permission cannot be granted
   through college user-management APIs. College officers cannot disable or demote
   platform accounts. Platform accounts use privileged session/MFA policy.
5. **Revocation and verification:** suspended/closed institutions cannot log in or
   refresh sessions. Existing access checks revalidate status. Suspension revokes
   refresh sessions, and worker permission checks, reports, exports and queued
   communication delivery respect institution status. Existing student self-access
   and field policies continue to apply inside each college.

## Applicant workflow

The sign-in page links to `/signup`. College names and locations are the only
public search metadata, alongside college codes. Set `config.public_signup=false`
on an internal institution to hide it and reject public student enrollment there.
An applicant receives a private status receipt, which must be saved. Verification
tokens arrive by email and expire after 30 minutes. The receipt can check status
or request a replacement token; the previous token then becomes invalid. Resends
are throttled and uncertain provider deliveries require operator reconciliation.

The state machine is `verification_pending → pending → approved | rejected`.
Only verified pending requests can be reviewed. Repeated reviews return a conflict.
Decision notes are visible to the applicant. Password hashes are erased from the
application after a decision. Requests never return password hashes, token hashes,
encrypted mail secrets or applicant email addresses through the public status API.

The initial enrollment method is **manual approval**. Invitations, automatic
college-email-domain enrollment, multi-college memberships, billing/subscriptions,
and inter-college sharing are separate future features. Existing email uniqueness
is retained: one account belongs to one institution. A rejected applicant must
contact the administrator; an email cannot create a second application through
public signup. Support for appeal/reapplication can be added as an explicit workflow.

## Installation and rollout

1. Back up PostgreSQL and private file storage using the existing backup runbook.
2. Run `.venv/Scripts/python -m alembic -c backend/alembic.ini upgrade head`.
   Revision `0035_tenant_onboarding` adds institution lifecycle, an auth-only
   enrollment table, a normalized college-code index, and SQL relationship guards.
   Ambiguous existing codes cause a migration failure rather than a silent merge.
3. Rerun the existing database service-role provisioner with the existing protected
   credentials. It grants enrollment access only to the auth account and updates
   tenant policies. Never grant enrollment-table access to runtime/student/worker
   connections. The SQL relationship guard is a SECURITY DEFINER trigger with a
   fixed search path so foreign rows hidden by RLS are still checked.
4. Initialize roles with the existing bootstrap process for a fresh installation.
   For an existing installation, explicitly grant a trusted account platform access:
   `.venv/Scripts/python scripts/grant_platform_admin.py --email operator@example.com`.
   This command uses migration credentials, is idempotent, and does not run from HTTP.
   Prefer a dedicated operator account. Existing officers are never automatically promoted.
5. Set `ONBOARDING_ENABLED=true` and restart the backend. Rebuild Flutter web with
   the intended `API_BASE_URL`, then serve the new build through the same domain.
6. Pilot with two colleges, including duplicate roll numbers, before wider rollout.

Production signup requires SMTP, `EXTERNAL_DELIVERY_ENABLED=true`, and
`MFA_ENCRYPTION_KEY` for encrypted verification delivery. The existing auth delivery
worker processes the queue. With these unavailable, production signup returns 503.
Development/test environments can use `.runtime/onboarding-outbox/<request-id>.txt`;
these private tokens are never returned in API responses. Do not serve `.runtime`.
Status and review operations remain available when new signup is disabled, but
email verification/resend require signup to be enabled.

Deployment ownership remains with the existing native deployment tooling. No
external server is deployed or reconfigured by adding this feature.

## Validation

- `scripts/check_migrations.py` migrates a temporary database and directly verifies
  SQL cross-college reference rejection, immutable student ownership and normalized
  code uniqueness.
- `backend/tests/test_tenant_onboarding.py` covers pending/approved/rejected access,
  email verification/replay/expiry/resend, roster conflicts, foreign-college reviews,
  privilege escalation, alternating tenant queries, relationship checks and suspension.
- `backend/tests/test_database_roles.py` exercises college and student approval
  through actual restricted PostgreSQL auth/runtime/student service connections.
- `frontend/test/tenant_onboarding_test.dart` verifies exact college selection,
  signup payload ownership, private receipt display, required review notes and
  disabled signup.

Run the full PostgreSQL suite through `scripts/validate_security.py`. Some existing
analytics and timezone assertions require PostgreSQL; SQLite is only a fast subset.
New tables or relationships added later must receive the same tenant policies and
SQL relationship guards in their migrations. Global shared directories and pool-drive
participation never confer tenant membership or override these approval checks.
