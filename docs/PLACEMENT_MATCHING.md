# Phase 3: Placement Intelligence

Phase 3 adds officer research and decision support. It never sends messages, schedules alerts, enrolls students or automates outreach.

## Workspace

- `/placement/intelligence`: actual requirement counts, drafts, matching runs, missing-data review and stored alignment results.
- `/placement/requirements`: searchable, status-filtered, paginated requirements.
- `/placement/requirements/:id`: overview, eligibility rules, matching students, skill gaps and sources/history.
- `/companies/fit`: cohort-based company relevance and on-demand company research briefs.
- `/settings/placement-matching`: administrator-approved scoring, aliases, course equivalences and certification mappings.

Company and saved prospect actions open matching requirements. Company details can create a hiring requirement. Authorized Student 360 and student-directory actions open company fit with a selected cohort.

## Requirements and approval

Use the four-tab editor to associate a company or saved prospect, enter role and academic criteria, define required/preferred skills and evidence, and review source text. Saving creates an immutable draft version. Approval requires `matching.approve`, explicit review and no unresolved ambiguities. Editing an approved requirement creates a new draft; old runs remain historical and become stale. Close and reopen are reasoned actions. Source proposal, corrections, actor, template version and approval history remain available.

Pasted text and text-based PDF/DOCX uploads are bounded to 5 MB, 60 PDF pages and 50,000 extracted characters. Existing private document inspection and malware scanning are reused. Scanned or empty documents produce an explicit unsupported/OCR message. Source text remains available for manual entry when AI is unavailable. An extracted proposal is editable and cannot approve itself. Unsupported numeric or other factual claims are removed and marked ambiguous; vague academic language is never converted to a threshold.

## Deterministic behavior

Eligibility has three outcomes: Eligible, Needs review and Ineligible. A known mandatory failure dominates missing information. Academic unit and scale must be explicit. Cross-scale percentages come only from configured institutional grading schemes; unverified or incomplete academics and missing required semesters remain unknown. Active and historical backlogs are evaluated separately. Additional rules use a limited academic/professional field allowlist. Government IDs, gender, family details and unrelated personal fields never participate.

Skills retain exact source references and evidence kinds: declared, document supported, assessment supported and officer reviewed. Each requested evidence kind must be established; one kind does not pretend to establish another. Approved aliases are exact, case-insensitive mappings; Java and JavaScript remain distinct. Project evidence uses recorded technology names, not speculative narrative keywords. Certification-to-skill mappings require administrator review.

The versioned skill alignment index is independent of eligibility. Default weights are required criteria 60, preferred criteria 25 and supported evidence 15. Each component exposes matched/total and its contribution. Categories absent from a requirement are excluded from the denominator; unknown student data receives no credit. No reliable denominator produces an unknown score. The index is neither a hiring probability nor an override of failed eligibility. Settings changes create a new configuration version and invalidate older results.

## Jobs, shortlists and exports

Matching and company fit reuse the existing recoverable `ExportJob` queue and startup recovery. Identical matching inputs reuse the same run; workers hold an advisory lock, compute in bounded chunks and check authorization and input revisions before publishing. Incomplete results are hidden. Failed jobs require an explicit retry. Company fit caches also track company, requirement, job-opening and completed-run changes. Unknown hiring criteria remain visibly unknown; sector/funding never establishes a technology stack or hiring relationship.

Saved shortlists reuse recruitment shortlist entities. Eligibility snapshots stay immutable while reasoned inclusion/removal/review/selection actions retain notes, reviewer and history. Officer approval is required for exceptions and manual selection decisions. Stale runs cannot create/change current shortlists or export. Legacy rule/shortlist mutations cannot bypass the complete matching evaluator.

Exports reuse the existing private export worker and download pipeline. Eligible candidates, shortlist, rule outcomes and gaps have an editable permitted-column preview and explicit confirmation. Requirement version, matching date, outcome and manual-selection metadata are mandatory. Tenant, current permissions and field policy are checked before queueing, processing and download. Formula-like spreadsheet values are escaped. No export is shared externally.

## Server configuration and AI contract

Manual requirements and deterministic matching need no AI credentials. Optional `MATCHING_AI_URL` and `MATCHING_AI_KEY` use the existing trusted HTTPS structured-service pattern; `DISCOVERY_AI_URL/KEY` are fallback values. Keys stay on the server. The service receives JSON with `task`, `template_version`, `instruction`, minimal `input` and a JSON `schema`; it must return the schema instance directly. Tasks are `extract_hiring_requirement`, `suggest_skill_aliases`, `company_research_brief` and `suggest_learning_topics`.

Responses are validated, bounded to 100 KB, time out after 20 seconds and are not automatically retried or redirected. Usage rows track actor, task, template and success/failure. Limits default to five calls/minute, 20 calls/user/day and 100 calls/college/day. Only redacted job text, minimal company facts or aggregate skill names/counts are sent. Full Student 360 records are never sent. Semantic suggestions require administrator approval in settings; learning suggestions do not assert course availability. Briefs separate source facts, unknowns, AI suggestions and company questions, with controlled refresh. Licensed provider-retention restrictions still apply.

`MATCHING_MAX_STUDENTS` defaults to 50,000. `PLACEMENT_MATCHING_DEMO=true` enables an administrator-only local/test fixture action; production always denies fixture creation.

## Migration and local demo

Back up and verify the database using `scripts/backup_restore.py`, then run `python -m alembic -c backend/alembic.ini upgrade head`. Migration `0024` adds matching entities, three permissions and optional links on existing shortlists. It preserves existing records. Downgrade refuses to discard used requirement history. Reprovision restricted database roles using the existing deployment runbook after adding tables.

For an isolated demonstration, enable `PLACEMENT_MATCHING_DEMO=true`, sign in as officer, open Matching Settings and select the labeled demo-fixture action. This creates two company types, six students spanning passing/failing/missing academics, 10/4 grading scales, active/historical backlogs and evidence levels, plus three draft requirements. Open the first requirement, approve it, choose **Use labeled demo cohort**, then run matching. Inspect all three outcomes, explanations and skill-gap contributing records. Save eligible students into a shortlist and record a reasoned exception for a failed case. Edit the requirement to verify stale warnings and explicitly approve/recompute. The ambiguous extraction fixture is labeled DEMO and refuses approval until clarified; it is never a live AI response.

## Validation

Run `python scripts/validate_security.py` for the full suite against a fresh disposable PostgreSQL database. Focused tests are `backend/tests/test_placement_matching.py` and `frontend/test/placement_intelligence_test.dart`. Run Flutter analysis, tests and a release web build from `frontend`. Local browser acceptance uses `scripts/preview_release.py` against a retained synthetic simulation; it does not use working student records. Validation evidence and screenshots are recorded in `.runtime/placement-matching-validation.json` after acceptance.

Live AI verification remains pending unless a trusted service and credentials are configured. OCR is intentionally unsupported. These conditions do not block manual requirements, fixture extraction review or deterministic matching.


### Local acceptance result (30 October 2026)

The full isolated PostgreSQL suite passed 254 tests. The final matching and actual database-role checks passed 17 tests after the last worker/brief/fit refinements. Flutter passed all 204 tests, the final five matching widget checks passed, analysis is clean, and the release web build passed. A browser run processed 20,006 synthetic students: 3,575 Eligible, 300 Needs review and 16,131 Ineligible. An explicit second-version recomputation reproduced these counts. The 3,575-row private candidate XLSX reached ready state and the authorized download action worked. Browser checks covered manual creation, source capture, approval, stale results, explanations, shortlist notes/history, company fit, source-only briefs, gap drilldowns and existing Company/HR/Student 360 entry points. Mobile acceptance used a 390-pixel viewport.

The working database was backed up and independently restored before migration 0024. Its 20,003 students, 310 companies, 21,099 applications and 201 offers remain unchanged; matching test fixtures were confined to the disposable simulation. Test services and the temporary browser tab were stopped. Full evidence is in `.runtime/placement-matching-validation.json`; earlier failed validation logs are retained with the corrected final runs identified. Live AI verification is pending configuration and is not claimed.

For the local application, use the updated locked backend environment (`.runtime/completion-venv` in this workspace), restart the existing API process and rebuild/restart the Flutter frontend with its normal API URL. The acceptance build points at the stopped disposable test API and is not the working application build.
