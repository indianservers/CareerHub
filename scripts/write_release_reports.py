"""Render the requested release reports from retained measured artifacts."""
import argparse,json,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('artifacts',type=Path);a=p.parse_args();art=a.artifacts.resolve()
validation=json.loads((art/'validation.json').read_text(encoding='utf-8'))
simulation=json.loads((art/'simulation.json').read_text(encoding='utf-8'))
stress=json.loads((art/'stress.json').read_text(encoding='utf-8'))
assert validation['status']=='available_checks_passed' and simulation['status']=='passed' and stress['status']=='passed'
assert all(drive.get('drive_status')=='completed' for drive in simulation['drives'])
def count(stage):
    log=(art/(stage+'.log')).read_text(encoding='utf-8',errors='replace')
    found=re.findall(r'(\d+) (?:passed|tests passed)',log)
    if stage=='flutter_tests':found=re.findall(r'\+(\d+): All tests passed',log)
    return found[-1]if found else 'See log'
def write(name,body):(ROOT/'docs'/name).write_text(body.strip()+'\n',encoding='utf-8')
e=simulation['eligibility'];exports=stress['concurrent_exports'];queue=stress['communication_queue'];apps=simulation['concurrency']['student_applications']
provenance=f"Evidence: `{art.relative_to(ROOT).as_posix()}/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements."
defects='''- D1 — **High, fixed:** adapter failure aborted a delivery pass and could starve unrelated messages. Bounded six-attempt backoff now preserves unrelated deliveries and exposes terminal failure. Fault-injection regression verifies delay, non-duplication and exhaustion.
- D2 — **High, fixed:** multi-query eligibility could mix old master data and new academic records. Coordinated PostgreSQL tests reproduced both atomic profile and qualification API races. Before/after revision signatures now reject a changing snapshot with HTTP 409 instead of persisting a mixed decision. Editors are not blocked by cohort-wide locks.
- D3 — **Medium, fixed:** quick student preview depended on a previously populated academic read model and could disagree with the directory. It now derives fresh normalized facts and preserves field-policy redaction. Both freshness and confidentiality tests pass.
- D4 — **Medium, fixed:** the eligibility role banner overflowed on a phone at 150% text scaling. Narrow layouts now use a labelled icon action. The large-text regression passes.
- D5 — **Medium, fixed:** nested wizard AND groups made active basic thresholds appear blank. Associative AND groups are normalized for display; OR groups and advanced predicates remain intact. Opening unchanged criteria does not mark them dirty.
- D6 — **Medium, fixed:** 1280-pixel desktop layouts placed matching results below the criteria panel. The two-panel breakpoint now keeps the matching summary visible; a viewport-position regression covers it.'''
write('REAL_WORLD_SIMULATION.md',f'''# Real-world operational simulation

{provenance}

- Primary institution: **{simulation['students']:,} synthetic students**, five used departments and three academic batches. One additional foreign student and company test institution isolation; backup totals therefore include 20,001 students and 101 companies.
- Companies: **100 synthetic recruiters** with HR contacts. Drives: **{len(simulation['drives'])}** completed through eligibility, versioned shortlist, application, two attended/evaluated interview rounds, offer approval/release, student acceptance and joining.
- End-to-end candidate: one deliberately complete Student 360 record with eight semesters, subjects/attempts, school/diploma records, guardian, contact, project and internship. Other students are deliberately heterogeneous stress fixtures; this does not claim 20,000 fully completed personal/family/document profiles.
- Total applications after background fixtures: **{stress['analytics']['applications']:,}**. The 2,000 background applications are seeded fixture records; 220 applications were created through operational APIs, including the 200-student submission exercise.
- Independent eligibility checks: **{e['comparisons']:,}**, with **{e['mismatches']} mismatches**. Outcomes: {e['outcomes']['eligible']:,} eligible, {e['outcomes']['ineligible']:,} ineligible and {e['outcomes']['pending']:,} incomplete. These are scenario-outcome totals across 20 drives, not distinct student counts.
- The oracle uses deterministic fixture formulas plus a separate three-valued interpreter. It does not calculate expected outcomes by calling the production evaluator. The drive wizard's known-graduation-year baseline is included explicitly.

## Twenty scenarios

'''+ '\n'.join(f"{i+1}. {r['scenario']} — two rounds and joined offer verified."for i,r in enumerate(simulation['drives']))+f'''

## Integrity and recovery

The working database was not reset or restored. Migrations, one-step downgrade/re-upgrade, backup and restore were exercised on isolated PostgreSQL. The retained custom-format dump excludes private document bytes; those are separately retained under the run's `storage` directory. The restore verifier creates and removes only its generated restore database.

Early harness attempts failed on UUID serialization, required recruiter setup, baseline-oracle setup and HTTP 202 handling. Those logs remain retained. They are test-harness corrections, not counted as application defects. Final successful acceptance evidence is separate from those failures.

## Limits

This is a local operational simulation. It does not establish production capacity, real institutional data quality, actual provider delivery, physical mobile performance or exhaustive screen/control acceptance.
''')
write('CONCURRENCY_TEST_RESULTS.md',f'''# Concurrent placement operations

{provenance}

- **{apps['users']} distinct student identities**, maximum **{apps['maximum_in_flight']} requests in flight**, {apps['requests']} application/retry requests in {apps['seconds']} seconds. No duplicate applications. This is not a claim of 200 simultaneous requests.
- Two distinct officers editing one company: HTTP **200 / 409**, zero lost updates.
- Two distinct officers editing one shortlist: HTTP **200 / 409**, zero lost updates.
- Additional PostgreSQL regressions exercise two assistants writing attendance, two officers approving an offer, and profile changes during evaluation. See `.runtime/release-additional-races.log` and the final complete PostgreSQL suite.
- Existing PostgreSQL regressions cover competing offer acceptance, calendar overlap races, idempotent student submissions and transactional bulk rollback.
- Concurrent XLSX exports: one **20,000-row** cohort and one **4,000-row** CSE cohort. Both completed in {exports['seconds']} seconds end-to-end together. Zero foreign/out-of-filter rows.
- Two local queue workers processed **{queue['messages']}** targeted jobs in **{queue['seconds']} seconds**. {queue['statuses']['local_preview']} local previews and {queue['statuses']['suppressed']} opt-out suppressions; zero duplicate attempts for previews. These are not delivered email/WhatsApp messages.

## Snapshot correction

Eligibility compares source revision signatures before and after loading normalized facts. A concurrent profile change yields an actionable HTTP 409, with no mixed-version eligibility persistence. This optimistic check avoids holding locks on all 20,000 profiles. It may require a retry during active editing; sustained write-heavy traffic still needs production-scale profiling.
''')
write('WORKFLOW_OPTIMIZATION.md',f'''# Workflow refinement and measured interactions

- **Reuse a single available template:** before, open Saved templates then choose the template (**2 taps**); after, Reuse template (**1 tap**). The widget test executes both paths and compares their resulting preview expression. The shortcut changes a draft only; it does not finalize or dispatch anything.
- **Review eligibility at 1280 pixels:** matching summary now remains above the fold beside criteria. The regression asserts its top is below 720 pixels. Previously the stacked panel required scrolling past the editor.
- **Search/open student:** browser acceptance entered a name in the 20,000-student directory, waited for the one-result response, and opened the preview with one result click. Search is debounced; no separate search submission or confirmation is required.
- **Understand existing rules:** wizard AND wrappers no longer hide editable thresholds. Advanced conditions remain visible and logical OR precedence is retained.
- **Recover from concurrent edits:** users receive a specific retry message rather than a mixed eligibility result or silent overwrite.

The existing guided drive wizard, reviewed shortlist/export flows, bulk scheduling, attendance and results were exercised by the simulation. Company+HR remain two existing forms; no single atomic combined onboarding flow was introduced. All ten requested common workflows have not been independently timed or click-counted, so no fabricated before/after totals are supplied for the remaining flows.

Consequential actions retain their existing review/version controls. Harmless template preview reuse does not introduce an extra confirmation.
''')
write('SECURITY_REGRESSION.md',f'''# Security regression

Final isolated PostgreSQL regression count: **{count('postgresql_regression')} passed**. Negative checks and existing tests cover institution/student isolation, assistant restrictions, protected documents, field-policy redaction, JWT/refresh handling, export authorization/revocation, bulk review/version checks and eligibility override controls.

Live stress checks additionally rejected cross-student profile access, student communication-history access and assistant channel configuration. Both filtered exports excluded the foreign student. The academic-preview correction only fills fields permitted by the existing projection; the confidential-CGPA regression still passes.

No real bulk messages were sent. Communication load tests use synthetic local ledger fixtures and local adapters. Actual email and WhatsApp sandbox-provider acceptance remains blocked on provider configuration. Provider secrets were neither requested in chat nor written into reports.

{provenance}

This is regression evidence, not a penetration-test certification. Exhaustive endpoint-by-endpoint manual testing, a fresh dependency advisory scan and physical-device secure-storage/file-sharing checks remain outstanding.
''')
performance=['# Performance benchmarks','',provenance,'','Method: one warmup and 20 measured requests per query, concurrency four. Shared synthetic dataset and completed placement fixtures; all queries use the server-side cohort.','']
for key,value in stress['measurements'].items():performance.append(f"- **{key}**: average **{value['mean_ms']} ms**, p95 **{value['p95_ms']} ms** ({value['samples']} samples).")
apply=max((v for k,v in simulation['latencies'].items()if k.endswith('/apply')),key=lambda v:v['samples'])
performance.extend(['',f"Application requests (new plus idempotent retries): average **{apply['mean_ms']} ms**, p95 **{apply['p95_ms']} ms**, {apply['samples']} successful samples on the busiest application endpoint.",f"Filtered 4,000-row query/selection/export/download/parse: **{simulation['filtered_export']['seconds']} seconds**. Concurrent 20,000-row and 4,000-row exports: **{exports['seconds']} seconds** together.",'','Analytics reconciled against independent SQL: unique placed students, live offer count, average/highest/median of each student’s highest live INR offer. Twenty offers belong to one placed student; offer count must not be displayed as twenty placed students.','',f"Recorded hardware: {json.dumps(simulation['hardware'])}.",'','Rich-directory latency remains a tuning opportunity. These numbers do not establish mobile-device responsiveness, release frame rate, sustained hundreds-of-request concurrency or remote production latency. Previous working-database benchmark results use different query/data states and are not a controlled before/after comparison.'])
write('PERFORMANCE_BENCHMARKS.md','\n'.join(performance))
write('RELEASE_READINESS.md',f'''# Release readiness: NOT READY

The available local automated gates passed, but the complete requested acceptance set has not passed. Do not equate passing tests with zero defects or production readiness.

## Completed evidence

- **{simulation['students']:,} students**, **{len(simulation['drives'])} complete recruitment drives**, **{e['comparisons']:,} eligibility comparisons**, zero mismatches.
- **{count('postgresql_regression')} PostgreSQL regressions**, **{count('flutter_tests')} Flutter tests**, clean analyzer, isolated migration upgrade/downgrade/re-upgrade, successful database backup/restore.
- 200 distinct student submitters at maximum 20 in flight; two-officer company/shortlist conflicts protected; 1,800 local communication jobs; 20,000-row and filtered 4,000-row concurrent exports; independent analytics reconciliation.
- Six reproduced product defects resolved in this phase; one additional one-tap workflow enhancement.

## Defect register

{defects}

No reproduced high/critical defect remains from the checks performed. Areas not accepted below remain open gates, not cleared functionality.

## Outstanding gates

1. **Email/WhatsApp sandbox integration:** external delivery is disabled; provider names/configuration were requested. Fault-injected/local queue tests do not prove provider request/rate-limit/webhook behavior end to end.
2. **Physical hardware:** physical Android/iOS and realistic mobile memory/jank/download/accessibility acceptance are not complete.
3. **Full manual/browser acceptance:** browser login, dashboard, large-cohort search, preview and criteria were exercised separately; the single script cannot claim exhaustive browser end-to-end acceptance of every module. See retained browser evidence when present.
4. **Operational polish:** combined company/HR onboarding, independent interaction measurements for every common task, whole-screen accessibility/contrast audits and sustained higher-concurrency performance remain incomplete. Rich-directory p95 is documented rather than hidden.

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
.\\.venv\\Scripts\\python.exe scripts/validate_release.py
```

The command creates a separate PostgreSQL server and database, validates Flutter, runs all backend/security/contract tests, simulates 20 drives, runs grid/queue/concurrency/analytics checks, and verifies backup/restore. Any failed stage returns a nonzero exit code. `--backend-only` explicitly marks Flutter as not run. Skips are not passes. Logs and the dump remain under a generated `.runtime/release-validation-*` directory; its server is stopped in cleanup.

Manual browser acceptance can use `scripts/preview_release.py <artifact-directory>` and the printed loopback URL. It builds a separate frontend against the retained disposable API. Ctrl+C stops only owned services. Do not redirect it to the working database.

{provenance}
''')
print('Wrote six measured release reports; assessment remains NOT READY.')
