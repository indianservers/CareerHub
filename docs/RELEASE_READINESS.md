# Release readiness: NOT READY

Current module implementation and deployment boundaries: [Module completion](MODULE_COMPLETION.md). Combined onboarding, provider transport code, MFA, expanded search/reporting and encrypted recovery tooling have since been implemented; live deployment/device gates below still need acceptance.

The available local automated gates passed, but the complete requested acceptance set has not passed. Do not equate passing tests with zero defects or production readiness.

## Current automated evidence

Final pass: 185 Flutter tests, 196 PostgreSQL tests, clean analyzer and release web build; 20,000 students, 20 drives and 400,000 eligibility comparisons with zero mismatches; concurrency/reconciliation and encrypted database/file restores passed. See `.runtime/release-validation-xpcenqom/validation.json` and [Module completion](MODULE_COMPLETION.md). The runtime must be restarted with the updated dependency lock.

## Historical completed evidence

- **20,000 students**, **20 complete recruitment drives**, **400,000 eligibility comparisons**, zero mismatches.
- **Historical baseline: 131 PostgreSQL regressions, 94 Flutter tests**, clean analyzer, isolated migration upgrade/downgrade/re-upgrade, successful database backup/restore.
- 200 distinct student submitters at maximum 20 in flight; two-officer company/shortlist conflicts protected; 1,800 local communication jobs; 20,000-row and filtered 4,000-row concurrent exports; independent analytics reconciliation.
- Six reproduced product defects resolved in this phase; one additional one-tap workflow enhancement.

## Defect register

- D1 — **High, fixed:** adapter failure aborted a delivery pass and could starve unrelated messages. Bounded six-attempt backoff now preserves unrelated deliveries and exposes terminal failure. Fault-injection regression verifies delay, non-duplication and exhaustion.
- D2 — **High, fixed:** multi-query eligibility could mix old master data and new academic records. Coordinated PostgreSQL tests reproduced both atomic profile and qualification API races. Before/after revision signatures now reject a changing snapshot with HTTP 409 instead of persisting a mixed decision. Editors are not blocked by cohort-wide locks.
- D3 — **Medium, fixed:** quick student preview depended on a previously populated academic read model and could disagree with the directory. It now derives fresh normalized facts and preserves field-policy redaction. Both freshness and confidentiality tests pass.
- D4 — **Medium, fixed:** the eligibility role banner overflowed on a phone at 150% text scaling. Narrow layouts now use a labelled icon action. The large-text regression passes.
- D5 — **Medium, fixed:** nested wizard AND groups made active basic thresholds appear blank. Associative AND groups are normalized for display; OR groups and advanced predicates remain intact. Opening unchanged criteria does not mark them dirty.
- D6 — **Medium, fixed:** 1280-pixel desktop layouts placed matching results below the criteria panel. The two-panel breakpoint now keeps the matching summary visible; a viewport-position regression covers it.

No reproduced high/critical defect remains from the checks performed. Areas not accepted below remain open gates, not cleared functionality.

## Outstanding gates

1. **Email/WhatsApp sandbox integration:** external delivery is disabled; provider names/configuration were requested. Fault-injected/local queue tests do not prove provider request/rate-limit/webhook behavior end to end.
2. **Physical hardware:** physical Android/iOS and realistic mobile memory/jank/download/accessibility acceptance are not complete.
3. **Full manual/browser acceptance:** browser login, dashboard, large-cohort search, preview and criteria were exercised separately; the single script cannot claim exhaustive browser end-to-end acceptance of every module. See retained browser evidence when present.
4. **Operational acceptance:** combined company/HR onboarding is implemented and browser-checked with two contacts. Independent interaction measurements for every common task, exhaustive accessibility/contrast acceptance and sustained production concurrency still require verification. See MODULE_COMPLETION.md for current test evidence and completed application workflows.

## Reports

- [Real-world simulation](REAL_WORLD_SIMULATION.md)
- [Workflow optimization](WORKFLOW_OPTIMIZATION.md)
- [Concurrency results](CONCURRENCY_TEST_RESULTS.md)
- [Security regression](SECURITY_REGRESSION.md)
- [Performance benchmarks](PERFORMANCE_BENCHMARKS.md)

Scoped browser evidence is retained in `browser-checks.json` and the `browser-*.png` files: login/dashboard, search, grade consistency, 20 applications/40 interviews/20 offers, visible laptop criteria/matches, and logout surviving reload. This is not exhaustive browser acceptance.

## Repeatable local command

From the repository root:

```powershell
.\.venv\Scripts\python.exe scripts/validate_release.py
```

The command creates a separate PostgreSQL server and database, validates Flutter, runs all backend/security/contract tests, simulates 20 drives, runs grid/queue/concurrency/analytics checks, and verifies backup/restore. Any failed stage returns a nonzero exit code. `--backend-only` explicitly marks Flutter as not run. Skips are not passes. Logs and the dump remain under a generated `.runtime/release-validation-*` directory; its server is stopped in cleanup.

Manual browser acceptance can use `scripts/preview_release.py <artifact-directory>` and the printed loopback URL. It builds a separate frontend against the retained disposable API. Ctrl+C stops only owned services. Do not redirect it to the working database.

Evidence: `.runtime/release-validation-uc_0lpka/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements.

Phase 4 connected outreach is implemented and locally verified. See [Connected Outreach](CONNECTED_OUTREACH.md) for routes, permission/approval rules, migration, evidence and the precise live-integration limits. Local verification does not establish production readiness.
