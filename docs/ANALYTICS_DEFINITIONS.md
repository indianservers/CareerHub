# Analytics definitions and reporting coverage

All metrics use real PostgreSQL records scoped to the institution and current non-archived student cohort. Optional department/batch filters narrow that cohort. Date filters are UTC and inclusive by date. This is a current-cohort period report, not a reconstruction of the institution's historical enrollment denominator.

- **Total students:** current non-archived students in the cohort, including students with no placement records.
- **Eligible students:** distinct cohort students with an eligible outcome among the latest persisted evaluation per student/rule in the period. Saved snapshots can include historical rule versions and do not substitute for a fresh official eligibility calculation. The eligibility engine revalidates before applications/shortlist actions.
- **Students applied:** distinct students with applications whose applied_at is in the period.
- **Students shortlisted:** distinct students whose period applications currently have shortlisted, assessment_scheduled, assessment_completed, interview_scheduled, interviewing, interviewed, selected or offer_released status. This is a current-state progression measure, not a count of all past shortlist transitions.
- **Students interviewed:** distinct students with present/late attendance on interviews scheduled in the period. Scheduled-only interviews do not count.
- **Students selected:** distinct students whose period applications currently have selected or offer_released status.
- **Offers released:** offer records currently released, viewed, accepted or joined, with offered_at in the period. Withdrawn/expired offers are excluded; this is not an immutable historical issuance counter.
- **Offers accepted:** offer records currently accepted or joined, with offered_at in the period.
- **Students placed:** distinct students with at least one live released/viewed/accepted/joined offer dated in the period. Multiple offers count the student once.
- **Students joined:** distinct students whose period-dated offers currently have joined status. This is separate from released-offer placement.
- **Students unplaced:** current cohort total minus unique placed students under the preceding definition.
- **Placement percentage:** unique placed / cohort total × 100; null for an empty cohort.
- **Average, median and highest CTC:** select the highest live offer per student per currency, then compute arithmetic average, true median and maximum. Currencies are never averaged together. An empty package cohort produces no package rows, not a fabricated zero.
- **Multiple-offer students:** distinct students with more than one live period-dated offer.
- **Policy exceptions:** approved exception records created in the period for the cohort, not a count of inferred policy violations.

Department/batch breakdowns report cohort totals and placed students. Company/job/drive summaries report live offer counts and distinct offer holders. Salary bands use annual amounts within each currency. Historical trends group offer dates by year and retain the current-cohort restriction.

Application, interview, evaluation and offer metrics have different event-date filters. Their ratios are not automatically a same-application-cohort conversion funnel. Use the application conversion report and selected cohorts when interpreting progression. Data coverage reports how many current students have saved eligibility evaluations and how many have none. No missing academic values are treated as zero, and no AI model makes official eligibility decisions.
