# Phase 3 security verification

This records concrete local regression checks and remaining deployment boundaries. It is not a penetration-test certification or a guarantee that the application has no vulnerabilities.

## Checked controls

- Existing authentication tests cover invalid credentials, lockout, expiration, refresh rotation/replay and session revocation. Added password-change checks require the old password and verify that old access sessions stop working. Login/logout and password changes are audited without credentials. Local startup disables unredacted Uvicorn access logs; structured request logging uses paths and status, without query/body data.
- Student/assistant/officer tests exercise direct APIs, not only hidden controls. Cross-student and cross-institution records return denial/404; assistant administrative configuration, user grants, protected academic updates and staff-only report/communication APIs are denied as appropriate.
- Enterprise/custom/legacy report paths now share authorized field projection. Tests verify confidential CGPA/name restrictions on schema, filters, aggregates, previews and exports. Column names, operators, grouping and approved aggregate functions are whitelisted. Malformed UUIDs and SQL-like unknown fields return validation errors rather than database exceptions or SQL execution.
- Files remain behind authenticated private routes. Existing tests cover protected certificates, upload limits/active content, randomized storage paths, invalid types and document ownership. Imports add bounded archive expansion, non-executing formula handling, row validation, scoped foreign references, duplicate rejection and atomic confirmation.
- CSV/XLSX exports escape formula-like text; PDF strings are escaped rather than treated as raw HTML. Report exports require reports.read and preserve field policies. No raw SQL API is exposed. Queued exports recheck current authorization in the worker and again on private download; a regression test verifies revocation after queuing.
- Communications enforce institutional audiences, strict variables, consent/opt-out, officer-only channel/template configuration, exact UI review tokens, idempotent batch keys, read ownership and limited retries. Callback tests verify raw-body HMAC, invalid signature denial, replay handling, known provider IDs and disabled external transport. Event notifications omit private evaluation/comment content.
- Transactional notification/export history persists across restart. Worker claims are bounded and use PostgreSQL skip-locked rows; preview mode never becomes delivered. Secrets stay in ignored runtime/environment files, and provider settings use SecretStr.

## Dependency checks

On 30 October 2026, pip-audit initially reported 39 advisories for installed Pillow 12.3.0 and 12 for pip 25.0.1. Updated Pillow to 13.0.0 (requirements now >=13,<14) and local pip tooling to 26.2.2. The subsequent installed-environment scan reported **no known vulnerabilities**. This scan is time-dependent and should be rerun before release.

OSV querybatch checked **113 hosted Pub dependencies** at the resolved lockfile versions and returned no advisories. Only public dependency names/versions were sent to the advisory service; no source code, credentials or student records were uploaded. Raw scan evidence remains in ignored .runtime files.

## Remaining boundaries

This is loopback development: production requires HTTPS/secure cookies, exact CORS, shared rate limiting, protected secret distribution, tested durable worker deployment and backup retention. Live email/WhatsApp transport is deliberately disabled and unverified. Callback preparation is not a connected provider account. Malware scanning requires a configured scanner; none is installed. iOS cannot be compiled/tested on Windows. Android currently fails in the local Gradle environment. Device/screen-reader certification and exhaustive adversarial testing are not claimed.
