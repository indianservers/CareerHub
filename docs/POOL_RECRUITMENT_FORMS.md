# Pool recruitment and forms: implementation status

This increment extends the existing FastAPI/SQLAlchemy/PostgreSQL and Flutter application. Existing campus drives, institutional students, CRM, communications, and recruitment workflows remain in place.

## Implemented

- Pool settings extend existing recruitment drives. Draft creation, publication, eligibility configuration, participating-college approval/capacities, and configurable recruitment stages have scoped backend endpoints. Published eligibility, company, stages, and form-version associations cannot drift; scheduling/display edits preserve applications.
- External candidates live exclusively in `external_candidates`. They are reused by normalized email within a host institution. Registration never inserts into `students`; generic form submission never creates a candidate. Institutional student email identities must use college sign-in.
- Each drive application has exactly one internal or external identity. Uniqueness prevents duplicates. Internal applications use the existing verified academic-facts service. Stage updates use locks, version checks, reasons, and audit records; bulk updates are atomic. PostgreSQL triggers enforce scope, immutable identity, and valid transitions independently of the API.
- Public registration uses email verification and separate opaque, hashed, expiring candidate sessions. These cannot authenticate institutional APIs. Repeated unauthenticated registration cannot overwrite a profile. Candidate self-service can inspect only its own profile/applications, edit permitted fields, and log out.
- External directories provide server pagination, identity/college search, more than twenty identity/academic/verification/date/application filters, saved personal views, profile previews, and source labels. The table reuses PlacementDataGrid/Trina.
- Forms provide a palette, reorderable canvas, field properties, copy/delete, practical undo/redo, conditional visibility, multiple pages, required/type/range/choice validation, preview, draft saving, duplication, customizable template starting points, and immutable publication snapshots.
- Responses retain their original form version. Publication cannot rewrite prior responses. Expiration, total response limits, duplicate policies, consent, review, campaign attribution, and safe CSV/XLSX exports are enforced server-side.
- Pool-only analytics include drive/application stages, source populations, college/company registrations, trends, and conversion. Forms count actual responses and measured completion durations. Unmeasured completion rates remain unavailable.
- Six Career Preparation previews explicitly show Coming Soon. Typed assessment contracts contain candidate/application/assessment/attempt IDs, status, result, and score without fabricating assessment functionality.

## Files and migration

- `backend/app/pool/{models,schemas,service,router,delivery}.py`: data model, validation, eligibility, scoped APIs, and verification delivery.
- `backend/alembic/versions/0027_pool_forms.py`: thirteen additive tables and PostgreSQL integrity trigger. No existing student records are rewritten. Export pool/form data before downgrade; downgrade removes the new domain.
- `backend/alembic/versions/0030_pool_boundaries.py`: forward hardening migration requiring verification-pending initial applications and preventing changes to published schemas or recruitment audit rows. Student service grants allow application insertion, not stage updates.
- `backend/app/{main,models,database_roles,recovery}.py`: router/model registration, RLS/service grants, CORS candidate header, and durable mail worker integration.
- `frontend/lib/features/placement/pool_{workspace,drive_wizard,form_builder,public}.dart`: management and candidate screens; existing shell/navigation files add routes and menu entries.
- `backend/tests/test_pool_forms.py`, `frontend/test/pool_forms_test.dart`, and `scripts/validate_pool_migration.py`: focused acceptance and real-migration checks.
- The authentication inventory in `backend/tests/test_security_checklist.py` explicitly identifies public publication-token routes; candidate profile/application routes still require candidate authentication.

The local upgrade preserved all 20,003 institutional students. Concurrent calendar work can advance the repository head beyond 0027; pool/forms are introduced by 0027. Rerun the existing database-role provisioning workflow after deployment migrations. Student connections cannot read the external registry, sessions, verification challenges, or responses. The candidate gateway uses explicit authentication-service grants and never mints an institutional student context.

## Routes

All backend routes use `/api/v1/pool`:

- Staff: `/catalog`, `/colleges`, `/drives`, `/drives/{id}/publish`, `/drives/{id}/colleges`, `/drives/{id}/internal-applications`.
- Registry/pipeline: `/external-candidates`, `/external-candidates/{id}`, `/external-candidates/review`, `/views`, `/applications`, `/applications/{id}/stage`, `/applications/{id}/history`, `/applications/bulk-stage`, `/analytics`.
- Forms: `/forms`, `/forms/{id}`, `/forms/{id}/publish`, `/forms/{id}/duplicate`, `/forms/{id}/responses`, `/forms/{id}/review`, `/forms/{id}/export`, `/form-analytics`, `/campaigns`.
- Public: `/public/drives/{token}`, `/public/drives/{token}/register`, `/public/drives/{token}/apply`, `/public/verify`, `/public/me`, `/public/logout`, `/public/forms/{token}`, `/public/forms/{token}/responses`.

Public schemas require unguessable publication tokens. Candidate sessions use `X-Candidate-Token`, never institutional bearer authentication. Institution ownership is assigned on the server.

## Integration dependencies

Email verification requires configured SMTP, `EXTERNAL_DELIVERY_ENABLED`, and `MFA_ENCRYPTION_KEY`. Missing configuration returns 503 before registration. The existing recovery worker processes encrypted verification messages; ambiguous sends require reconciliation. Verification secrets are returned only in the test environment. OAuth and mobile OTP remain disabled pending provider configuration.

## Remaining master-prompt scope

This is a core increment, not completion of the entire master prompt. Remaining work includes:

- External private documents/expiring downloads, photos, normalized semester histories, projects, employment, and richer profile editing.
- Authenticated registration drafts/resume, public college onboarding, SSO/OTP, and scheduled publication.
- Pool calendar/timeline/activity views; complete-population Kanban aggregation; mixed-source interview/outreach/offer/final-report integration with existing operational modules.
- Conditional page branching, sections/collapse, image/upload fields, defaults/validation tooling, webhook delivery, measured form-start funnels, and retention enforcement. Retention settings currently record policy and do not delete records.
- Differentiated templates, college grouping, complete bulk-action UI, advanced response filters, and campaign analytics.
- Final visual/browser and deployment acceptance with actual mail, private storage, scanning, and institutional roles.

Unsupported document fields are not offered by the builder. Assessment previews have no fake submission or scoring controls.

## Validation

Five focused backend tests cover candidate isolation/reuse, duplicates, scoped access, verification sessions, stage auditing, schema versions, export safety, filters/views, college approvals, response review, duplicate policies, and campaign binding. Three widget tests cover mobile builder layout, multi-page/conditional validation, and Coming Soon honesty.

The temporary PostgreSQL migration check passed upgrade, stage-skip rejection, isolation, downgrade, and re-upgrade. A selected PostgreSQL regression run passed 42 tests, including existing concurrency workflows and real database-role isolation. SQLite exposed existing concurrency/timezone assumptions that passed under PostgreSQL. Full and final runs are recorded in `.runtime/pool-*` logs. Concurrent calendar edits changed Flutter sources during validation; failures in those files must not be reported as a successful application build.

Final PostgreSQL full-suite result: 323 passed, one failure in the independently changing `test_ruhi_nlp.py::test_training_and_evaluation_are_feature_disjoint`. The final pool-specific PostgreSQL run passed all five acceptance tests. Three widget tests passed in an isolated source snapshot with calendar pinned to starting commit `5df218a`; this does not certify the concurrently edited calendar sources.

The same isolated snapshot built successfully for the web. The final targeted PostgreSQL/security run also passed the five pool acceptance tests plus actual service-role isolation. Both pool migrations were applied locally; institutional student counts remained unchanged.

Share dialogs also generate PNG QR codes through the authenticated `/qr` endpoint. Codes use the configured public frontend origin, and the endpoint accepts only registration paths rather than arbitrary URLs. The backend dependency is pinned to `qrcode==8.2`.
