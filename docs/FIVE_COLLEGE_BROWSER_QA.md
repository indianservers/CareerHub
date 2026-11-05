# Five-college local browser and API acceptance

## Follow-up fixes — 5 November 2026

The mandatory college setup checklist now checks college identity, departments,
branches, courses, batches and academic year. Business APIs return a structured
409 until setup is complete; the application routes staff to the checklist.
Settings and account recovery remain accessible. Aarohan was completed through
the browser (CSE/ECE branches and academic year 2026–2027). The other four QA
colleges still need those settings; they are intentionally not auto-completed.

The shared mobile shell removes duplicate breadcrumbs, the floating chat lane
and the permanent footer on phones. Chat remains available in the header and
branding in the drawer. Navigation targets are larger, detail tabs and page
headings are more compact, and primary heading actions can remain inline.
Desktop header overflow at 1050px was corrected. The chat launcher now avoids
measuring hidden or unlaid-out render trees, addressing the startup-layout risk
recorded below. The actual reproduced desktop startup exception came from
geometric focus traversal; the app wrapper now uses logical widget-order focus
traversal. A final desktop reload, accessibility enablement and keyboard Tab
check produced no new console errors.

Verification: 55 focused Flutter tests pass, including 320/390/600/1050px shell
checks, retained hidden panels, student layouts, CRM layouts, onboarding and
historical student choices. Another 38 navigation, detail, setup and storage UI
tests pass. Flutter analysis and the local web build pass. Separately, 77 backend
regressions passed for setup, onboarding, database roles, data entry, student
records and cloud storage. Cloud provider tests use controlled responses; real
OAuth sign-ins remain deferred by the user.

Actual follow-up browser checks covered the dashboard, student directory,
student profile and Documents tab, companies, campus drives, setup checklist and
storage settings at 320px/390px, plus desktop startup at 1280px. This is a shared
layout upgrade and representative browser audit, not a claim that every screen
and dialog was manually retested. Evidence is under
`outputs/mobile-priority1-qa/`, including before/after dashboard screenshots and
the final empty desktop error log.

The acceptance results below describe the earlier five-college run. Rerunning
business-operation checks now requires completing each college's setup. New
cloud-backed export checks also require a configured storage provider; existing
legacy attachments remain readable.

Tested on 5 November 2026 against `http://localhost:5188` and
`http://localhost:8018/api`. The production domain was not contacted or deployed.
All new colleges, students, employers and drives are synthetic local QA records.
External delivery remained disabled.

## Dataset retained for review

Five active, distinct college tenants each contain **52 student accounts, five
published recruitment drives and five employers**: **260 students, 25 drives and
25 employers** in total.

- LOCAL QA Aarohan Institute of Technology — `LOCALQA-AAROHAN`, Hyderabad.
- LOCAL QA Vedanta Engineering College — `LOCALQA-VEDANTA`, Vijayawada.
- LOCAL QA Sahyadri College of Engineering — `LOCALQA-SAHYADRI`, Pune.
- LOCAL QA Kaveri Institute of Science — `LOCALQA-KAVERI`, Bengaluru.
- LOCAL QA Himalaya Technical University — `LOCALQA-HIMALAYA`, Dehradun.

Roll numbers `QA001`–`QA052` and corresponding registration numbers deliberately
repeat between colleges, while user emails and internal identities are distinct.
Each college has two departments, one course and an academic batch. Ten students
per college have verified school, degree, semester and assessment evidence.
Every drive produces **5 eligible, 5 ineligible and 42 pending** evaluations. The
remaining students intentionally exercise incomplete academic-data handling.

Private synthetic login details are in
`.runtime/five-college-browser-qa/access.json`. The fixtures remain active so they
can be inspected locally. They should not be copied into a production dataset.

## Work performed in the actual browser

Used the live browser with the Flutter accessibility tree and visible controls.
This was not a widget-test substitute.

- Submitted all five college registrations using the signup form, verified their
  local email tokens, then approved all five from the platform administration UI.
- Signed in as each college's officer. Verified its own dashboard counts, student
  directory and five published drives. Switching accounts changed institution
  identity and data; the preceding college's records were not retained.
- Searched for another college's students in each directory: zero results.
- Opened foreign drive URLs in every officer session: `Record not found`.
- Checked student pagination with 51 initial records, including the second page.
- Signed in as a student in all five colleges. Verified own opportunities and own
  profile. Foreign profile URLs were denied; peer-profile denial was also exercised
  in four of the five browser student sessions and all five API student sessions.
- Submitted an eligible Aarohan student's application using the browser's preview
  and confirmation flow. The application appeared in the student's application
  grid and in the officer's dashboard count.
- Submitted student 052's Aarohan self-signup using college search/selection and the
  student form. Sign-in was rejected while approval was pending. Following email
  verification and browser approval, the student could sign in and view their own
  profile.
- Prepared one pending self-signup request in each other college through the local
  API, then approved each from that college's browser session. Each queue showed
  only its own student and cleared after approval. This raised all five colleges
  from 51 to 52 students.
- Reviewed and downloaded Aarohan's 52-student Excel export through the browser's
  asynchronous export history. Parsed the downloaded workbook: 52 data rows plus
  header, 15 columns, correct first/last students, and no foreign-college names.
- Opened the local health and five-college lookup API responses directly in browser
  tabs. Health returned `ok`; lookup returned all five test colleges.
- Reloaded the local application and confirmed the authenticated 52-student
  dashboard remained available.

The bulk student profiles, accounts, academic evidence, employers, openings and
drives were populated through real local APIs using
`scripts/five_college_browser_qa.py`. Browser operations above were performed
through the application UI. Development email verification used the private
outbox; actual external email delivery was not tested.

## API verification

The final API matrix contains **150 recorded checks**, covering all **20 directed
college-pair combinations**. Some recorded checks include several HTTP assertions.

- Authorized college lists contain only their own 52 students, five drives and
  five companies. Student opportunity lists contain only their own five drives.
- Foreign student, Student 360, company and drive reads return 404.
- Cross-college department references and foreign-company drive creation fail.
- Foreign student edits, skill inserts and drive-status changes return 404.
- Foreign student searches are empty; exports restricted to foreign IDs contain
  a header and no student records.
- Authorized CSV exports contain all 52 own-college students and no foreign names.
- College officers cannot access platform college requests or tenant management.
- Students cannot list college students/users, review enrollment, download staff
  exports, read peers, or apply to another institution's job role.
- Student responses omit confidential staff drive notes.
- All five newly browser-approved students sign in with only `self.read` and
  `self.write` permissions and the correct institution.

Additional acceptance:

- **20 foreign enrollment approval attempts denied**; all five pending applicants
  were unable to sign in before their respective approvals.
- Browser-export download: owner 200, four foreign officers 404, student 403.
- Application safeguards: duplicate submission 409, ineligible student 422,
  incomplete academic record 422.

## Finding to address before production

The browser console recorded a `Bad state: RenderBox was not laid out` error and
its minified stack on the initial load and again on a hard reload. The UI rendered
and the functional workflows above completed. Four console entries represent two
occurrences plus their stacks; no root cause was isolated in this acceptance run.
This remains an open startup/layout issue, so this report does not certify an
error-free browser console or production readiness.

The testing automation also required waiting for Flutter form initialization and
grid rendering before acting on fields or rows. Intermediate validation/loading
states were retried only after inspecting the visible state. Reported successful
steps refer to the verified completed state.

This session did not rerun every pre-existing unit/regression test. Previously
documented unrelated suite failures remain described in `MULTI_TENANT_UPGRADE.md`.

## Evidence and rerun

Screenshots, browser accessibility transcripts, console output and browser test
records are in `outputs/five-college-browser-qa/`. Useful screenshots include:

- `platform-five-colleges.jpg`
- `aarohan-dashboard-final52.jpg`
- `aarohan-foreign-drive-denied.jpg`
- `aarohan-student-application.jpg`
- `aarohan-student-approval-queue.jpg`
- `aarohan-approved-student052.jpg`
- `aarohan-export-review-52.jpg`
- Each college's `*-students.jpg`, `*-drives.jpg` and `*-student-opportunities.jpg`.

The actual browser-downloaded workbook is
`outputs/five-college-browser-qa/aarohan-browser-export.xlsx`.

Private machine-readable reports are under `.runtime/five-college-browser-qa/`:
`api-results.json`, `enrollment-isolation-results.json`,
`export-security-results.json`, and `application-validation-results.json`.

Rerun core API checks with:

```powershell
.\.venv\Scripts\python scripts/five_college_browser_qa.py check
```

The script refuses non-development settings, a remote database host, or enabled
external delivery. `seed` is resumable for these named QA tenants; `enroll` prepares
student 052's request for browser review. No automatic cleanup deletes this dataset.
