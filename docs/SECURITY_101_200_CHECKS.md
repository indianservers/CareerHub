# CampusHub security checks 101–200

Audit date: 30 October 2026. This records source review, implemented fixes and local tests. It is not production security certification.

Deployment policy update, 4 November 2026: the owner selected uploads without malware scanning for the shared 1 GB Droplet. `MALWARE_SCANNER` is optional in production. Validated files retain `scan_status=not_configured` when it is unset. File size/type, active-PDF rejection, private storage and authorization checks remain. If configured, scanner errors/detections/timeouts still reject uploads. Six targeted upload regressions passed after this change; this does not certify files as malware-free or establish production capacity.

## Implemented changes

- Server-bound JWT issuer/audience/session checks, privileged idle/absolute expiry, generic validation failures and safe request logs. Password bytes are preserved rather than silently trimmed.
- Six distinct PostgreSQL service accounts; a truly read-only Student connection, narrowly allowed Student write connection, authentication, staff runtime, background worker and migration connections. Tenant/student row policies use short-lived server-minted opaque contexts. Portal credentials cannot manufacture another student's context. Production startup checks effective privileges, table ownership and enforced row security.
- Protected ownership/storage fields rejected, country numbering-plan phone validation, request size/streaming/time limits, recovery throttling and strict origin/host policies.
- Browser/API security headers, private path boundaries, active-PDF object rejection, optional malware scanning (configured scans fail closed), workbook container limits and export retention cleanup.
- Academic GET endpoints no longer materialize search caches; authorized intake/edit/import transactions refresh those caches.

## Evidence and limits

`backend/tests/test_security_checklist.py`, `test_security_uploads.py` and `test_database_roles.py` add adversarial regression coverage. Existing security, Student 360, document, CRM, eligibility, grids, import, communication and lifecycle tests remain relevant. The role test creates a separate PostgreSQL server, uses real SCRAM-authenticated service credentials, tries eight prohibited SQL operations, changes the request context and executes recruitment through joining and export generation. It does not modify the working institution database.

`docs/openapi.json` and ignored `.runtime/security-api-inventory.json` enumerate 280 API operations and their input locations. The anonymous regression uses expanded OpenAPI paths, including deferred routers. An inventory is not proof that every possible authorized payload combination was tested.

Python pip-audit and OSV queries for 121 hosted Pub lockfile packages returned no known advisories at this audit date. Results: `.runtime/security-dependencies.json` and `.runtime/security-dart-dependencies.json`. Advisory databases are not a guarantee of absence of vulnerabilities. OSV's [batch API](https://google.github.io/osv.dev/post-v1-querybatch/) was used with package names and versions only. Country phone validation uses [python-phonenumbers](https://github.com/daviddrysdale/python-phonenumbers); it does not prove number ownership or delivery.

Final measured results are recorded below. Earlier failed runs remain in ignored `.runtime/security-validation-*` directories and are not counted as passes.

## Check dispositions

“Reviewed” describes the implementation and existing regression coverage, not exhaustive penetration testing. “Deployment” requires evidence from the actual production environment. The working local preview retains its development connection; provisioned separation is tested in an isolated database and mandatory for production configuration.

### Record access and IDs

101. Reviewed: 280-operation inventory covers path/query/body models; anonymous calls are tested. Exhaustive authorized payload fuzzing remains outside this local run.
102. Reviewed: public records use UUIDs; authorization does not rely on obscurity.
103. Tested: own student succeeds; peer and foreign-institution student IDs return 404.
104. Reviewed/tested: document, photo, attachment and export routes authorize at download; private path checks now apply consistently. Not every historical file was manually opened.
105. Reviewed/tested: institutional service filters plus database row policies in the separated deployment profile.
106. Reviewed: nested Student 360 and lifecycle lookups check parent/owner and institution; existing regressions cover mismatches.
107. Reviewed/tested: existing mixed-ID bulk/import tests reject unauthorized/stale selections transactionally.
108. Fixed/tested: reject institution, creator, updater and storage ownership input at the API boundary.
109. Reviewed: private files are served through protected endpoints, not a public static storage mount.
110. Reviewed/tested: inaccessible record lookups return generic 404; no SQL details in client failures.

### SQL and database access

111. Reviewed: ORM queries and raw SQL call sites; dynamic administrative DDL is confined to the provisioning tool.
112. Reviewed: request-controlled values use ORM/bound parameters; context tokens are bound.
113. Reviewed: provisioning interpolates allowlisted catalog identifiers only; password quoting occurs through bound PostgreSQL format arguments. Request values are not interpolated into SQL.
114. Reviewed/tested: grid/report identifiers, sorts and filter fields use catalog allowlists.
115. Reviewed: raw query sites in directory, analytics and workers; fixed SQL planner commands contain no request input.
116. Reviewed: existing filter/import/export validation tests; not a claim of comprehensive automated SQL-injection fuzzing.
117. Fixed/tested: safe 500/422 responses; SQL parameters hidden in engines; validation does not echo submitted secrets.
118. Fixed/tested: deployed service roles have no superuser, role creation, database creation, inheritance or RLS bypass; production verifies these properties.
119. Deployment: local PG listens on loopback. Production firewall/private-network and administrator access policy require deployment verification.
120. Fixed/tested: six service credentials and separate admin provisioning; production rejects incomplete/shared-account configuration.

### Student database restrictions

121. Fixed/tested: Student read account has no table/column DML, DDL or temporary-object privileges; read-only transactions also enforced. Necessary mutations use a separate allowlisted service account.
122. Fixed/tested: revoke PUBLIC table/function/create/temp grants and inherited memberships; verify effective permissions.
123. Fixed/tested: approved table/column grants plus RLS; Student cannot read user password hashes, auth tokens, private CRM or context records.
124. Tested: unscoped SELECT returns zero without context and only the bound student with context; setting an arbitrary student ID does not change access.
125. Fixed/tested: forced institutional/student RLS; self-revision foreign keys excluded to prevent recursive policies.
126. Fixed/tested: only migration account owns protected objects; runtime roles cannot bypass RLS. Startup checks fail closed.
127. Reviewed/tested: portal cannot read/mint context records; the fixed-search-path security-definer function only resolves a server-minted context. Arbitrary future database functions require review.
128. Fixed/tested: refresh/password/login writes use a separate authentication connection with limited columns/tables.
129. Tested: Student calls to staff endpoints fail authorization; own profile writes use the narrow writer service.
130. Tested: actual SCRAM-authenticated Student credentials deny eight operations, including DML/DDL/role switching/private context/password-hash reads.

### Assistant escalation

131. Reviewed/tested: Assistant denial tests cover institution, user administration, audit, sensitive documents and academic writes; exhaustive manual every-operation acceptance remains outstanding.
132. Tested: direct API calls deny restricted actions independently of hidden buttons.
133. Tested: institution/security administration requires officer permission.
134. Reviewed: student archive and sensitive/history controls are server-side. Assistants retain explicitly granted company/drive operations; policy changes require institutional decisions.
135. Tested: users.write/admin operations are unavailable to Assistants.
136. Fixed/reviewed: protected ownership fields rejected; role/user assignment endpoints require users.write and validate institution/student linkage.
137. Reviewed/tested: expanded anonymous matrix tests all registered API methods; unsupported methods do not gain alternate permissions.
138. Reviewed/tested: bulk/import handlers require permissions and scoped per-record validation.
139. Reviewed: permissions loaded per request; role changes/deactivation revoke refresh sessions and invalidate existing access.
140. Fixed/tested: regression tests retain direct denial, cross-tenant and database-boundary cases.

### Validation

141. Reviewed: server Pydantic/domain validation applies independently of Flutter forms.
142. Fixed/reviewed: strict input models reject extras; global protected-field rejection also covers dynamic dictionaries. Some operational dictionaries still use explicit key reads rather than an exhaustive extra-key rejection schema.
143. Reviewed: field enums/ranges/lengths and existing malformed input tests; body cap adds a global bound.
144. Reviewed: academic percentages and configured grading-scheme scales validated in Student 360.
145. Reviewed: academic years, semester/attempt dates and start/end chronology validated in domain services.
146. Fixed/tested: supported country numbering-plan parsing, possible length and valid pattern; explicit international codes supported.
147. Reviewed/tested: null/invalid shapes, excessive body size and validation payloads; every string permutation was not fuzzed.
148. Reviewed/tested: paging/filter validators reject invalid limits and complexity.
149. Reviewed/tested: catalog and related entity IDs are institution-scoped.
150. Fixed/tested: password bytes preserved; email/name/token identifiers normalized separately.

### Login/recovery

151. Reviewed: Argon2 password hashes; password policy requires 12 characters, uppercase and digit.
152. Fixed/reviewed: no request bodies/tokens in application request logs; engine hides SQL parameters and errors omit validation input. Development reset outbox is private local test material, never production delivery.
153. Reviewed: account lock after five failures and network login bucket; distributed limits still belong at production ingress.
154. Reviewed/tested: generic incorrect-credential response.
155. IMPLEMENTED: encrypted TOTP enrollment/challenges, replay protection, one-use recovery codes, recovery-code renewal, optional disable with password + unused MFA proof, and enforced staff policy. Production enrollment/enforcement and identity-provider acceptance remain deployment gates.
156. Reviewed/tested: random reset tokens, digest storage, expiry and one-time use.
157. Reviewed: reset workflow does not construct links from the Host header; allowed-host middleware rejects unapproved hosts.
158. Fixed/tested: bounded recovery network bucket and generic account response; real production recovery delivery is not configured.
159. Reviewed/tested: password reset revokes session families.
160. Reviewed: no automatic production seed accounts or auth bypass; explicit private bootstrap. Deployment must rotate/remove any previously seeded local credentials.

### Sessions

161. Reviewed/tested: HttpOnly, SameSite Strict, restricted auth path; production requires Secure. Local HTTP development deliberately cannot use Secure cookies.
162. Reviewed/tested: login creates a fresh family, refresh rotates; privilege changes revoke sessions.
163. Fixed/tested: live refresh/session binding, 30-minute staff idle and 24-hour staff absolute limit, plus token expiry. Seven-day remember cookie does not extend server staff expiry.
164. Reviewed/tested: logout, reset and deactivation invalidate live sessions.
165. Fixed/tested: HS256 signature, required issuer/audience/expiry/issued/not-before/session/JWT IDs.
166. Reviewed/tested: server permission joins determine authorization; client role never grants it.
167. Reviewed/fixed: bearer-protected business writes; refresh/logout cookies have strict SameSite and exact-origin/cross-site guards.
168. Reviewed: auth tokens in bearer headers/private cookies rather than navigation URLs.
169. Fixed/tested: no-store on API and locally served frontend responses; private storage not publicly mounted.
170. Reviewed: logout clears local auth and routes to login; unsaved-draft guards cannot block expired-session redirects. Real shared-device browser/back acceptance remains a manual check.

### Browser/API

171. Reviewed: Flutter renders text values, not inserted HTML.
172. Not applicable to current feature set: rich HTML rendering is not supported; adding it requires a maintained allowlist sanitizer.
173. Partial: inert text rendering, hostile validation inputs and active PDF regression coverage; exhaustive stored/reflected/DOM payload testing remains unverified.
174. Fixed/browser-checked: CSP on the static web server and API, with explicit Flutter canvas/font/API sources; development API docs have their own relaxed policy, production docs disabled.
175. Fixed/tested: X-Frame-Options DENY and CSP frame-ancestors none.
176. Fixed/tested: only explicit HTTP(S) CORS origins; production requires HTTPS.
177. Reviewed: internal allowlisted workspace navigation; no server external redirect endpoint. Browser deep-link combinations still merit deployment acceptance.
178. Reviewed: submitted website/GitHub/meeting links are stored, not fetched by the server. External delivery remains disabled.
179. Fixed/tested: declared and chunked body caps, request timeout, bounded recovery rate limiting; deployment-wide/distributed and expensive-query limits remain ingress work.
180. Fixed/tested: academic GET computation no longer persists caches; write/import/intake transactions refresh them. Security access-audit events remain intentional access accounting.

### Files/imports/exports

181. Fixed/tested: one-file limit; extension/signature/MIME/size checks; nested active PDF objects rejected. Existing photo decoding/limits retained.
182. Reviewed: private inert storage, random names, protected download responses and restrictive content headers.
183. Fixed/tested: resolved storage paths must stay within the private storage root.
184. OWNER-SELECTED POLICY (4 November 2026): scanner is optional; production accepts validated PDFs without it and records `not_configured`. Configured scanners execute without shell with timeout and reject detections/errors. No malware-free guarantee is established by PDF validation.
185. Fixed/tested: workbook entry count/uncompressed size, traversal, encrypted/symlink/executable entries rejected.
186. Reviewed/tested: row schemas, relationships, review/apply versions and atomic imports; no imported formulas are executed by Python.
187. Reviewed/tested: export cells beginning with formula/control prefixes are escaped.
188. Reviewed/tested: export field allowlists and live permission rechecks exclude unauthorized contact/private fields.
189. Reviewed/tested: export owner/institution and current field permissions rechecked on download.
190. Fixed/tested: expiry denies downloads; periodic worker removes expired file and row snapshot while retaining audit metadata.

### Infrastructure/privacy/evidence

191. Deployment: private environment/secrets manager and least-privilege filesystem ACLs must be installed and verified by the production operator.
192. Fixed/reviewed: removed hardcoded fallback DB password; examples use placeholders and secrets are not embedded in Flutter configuration. This is not a Git-history or historical-public-exposure certification.
193. Fixed/deployment: production secure-cookie/HTTPS configuration required; API/worker/migration DB connections use verified TLS. Actual certificate chain, ingress redirects and network path require production testing.
194. Deployment: prior isolated backup/restore evidence is separate; backup ACLs, encryption/retention and restore of the new role/RLS deployment must be tested before release.
195. Tested: Python installed-environment advisory audit and 121 hosted Pub versions returned no known vulnerabilities; SDK/git/non-hosted toolchain and future advisories remain separate concerns.
196. Fixed/reviewed: structured authorization-denied logs without names/emails/payloads; privileged/domain/export/access audit events retained. Central ingestion/alerting remains deployment work.
197. Fixed/tested: Student cannot read private audit records; runtime audit/access/export/history tables are append-only in the separated profile. Migration/admin credentials still require operator protection and off-host audit retention.
198. Fixed/reviewed: route templates replace raw-ID request paths; no request payload/SQL values in safe error logs. Authorized private exports still necessarily contain explicitly selected student information.
199. Tested: Officer, Assistant, Student, anonymous and foreign-institution regressions, including real database credentials; not every state transition has every possible role/input permutation.
200. Evidence below and retained failed runs distinguish retested fixes from open gates. Production release remains NOT READY until MFA, recovery delivery, deployment credentials/network/TLS, backup and ingress controls have acceptance evidence. Scanner acceptance is additionally required only if that optional integration is enabled.

## Provisioning and operations

1. Migrate a new database with administrator-controlled setup credentials. Provision only against the intended database; the CLI changes PUBLIC privileges and table ownership.
2. Store a restricted JSON password file outside the repository with keys runtime, auth, student_read, student_write, worker and migration, each a distinct random password of at least 32 characters. Inject DATABASE_ADMIN_URL privately; do not place secrets in shell arguments or committed files.
3. Run `.venv/Scripts/python scripts/provision_database_roles.py --password-file <protected-file>`. The operation is transactional and prints role names/counts only.
4. Configure DATABASE_URL for campus_runtime and all five service URLs from `.env.example`, ENVIRONMENT=production, exact HTTPS CORS/host lists, COOKIE_SECURE=true and trusted DB CA certificates. Leave MALWARE_SCANNER unset for the selected deployment policy. Bootstrap initial institution using the migration connection; never expose that command through HTTP.
5. After future migrations, reapply the role provisioner to grant/restrict new tables and force their row policies. Production startup fails if credentials/Student table protection are unsafe. Verify every newly added table before release.
6. Use `scripts/validate_security.py` for disposable PostgreSQL regressions. It never points tests at the working database and stops its own server in cleanup.

## Final validation

- Full isolated PostgreSQL suite: **155 passed**, fresh migrations passed; `.runtime/security-validation-09i0h1ku/validation.json` and `regressions.log` (406.30 seconds reported by pytest).
- Subsequent targeted verification after applying the shared archive guard to the remaining legacy/company/result workbook entry points: **40 passed**; `.runtime/security-validation-h5v9aqa7/regressions.log`. Includes seven unsafe-container entry-point cases, lifecycle, imports, eligibility and security checklist regressions.
- Expanded anonymous test: all 280 API operations passed; `.runtime/security-validation-0zah0vbn/regressions.log`.
- Real database credentials: eight prohibited SQL operations denied, 109 protected tables provisioned, own/peer/foreign API matrix, startup privilege verification, recruitment through joining and background export passed; `.runtime/security-validation-crl1fv1j/database_roles.json`.
- Flutter: **164 passed**, clean analyzer, release web build passed; see `UI_UX_100_CHECKS.md`.
- Live localhost API/web security-header checks passed after restart; `.runtime/security-live-headers.json`. Browser login rendered successfully with CSP; `.runtime/security-browser-login.png`. Fresh sign-in is required for tokens issued before the issuer/claim changes.
- Python and 121 hosted Pub dependency advisory scans returned zero known advisories. No production credentials, firewall, scanner, MFA or backup ACL acceptance was inferred from these results.

Remaining release gates are listed in checks 119, 155, 158, 173, 179, 184 and 191–194. Status: local fixes verified; production acceptance incomplete.
