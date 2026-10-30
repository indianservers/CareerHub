# Real-world operational simulation

Evidence: `.runtime/release-validation-uc_0lpka/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements.

- Primary institution: **20,000 synthetic students**, five used departments and three academic batches. One additional foreign student and company test institution isolation; backup totals therefore include 20,001 students and 101 companies.
- Companies: **100 synthetic recruiters** with HR contacts. Drives: **20** completed through eligibility, versioned shortlist, application, two attended/evaluated interview rounds, offer approval/release, student acceptance and joining.
- End-to-end candidate: one deliberately complete Student 360 record with eight semesters, subjects/attempts, school/diploma records, guardian, contact, project and internship. Other students are deliberately heterogeneous stress fixtures; this does not claim 20,000 fully completed personal/family/document profiles.
- Total applications after background fixtures: **2,220**. The 2,000 background applications are seeded fixture records; 220 applications were created through operational APIs, including the 200-student submission exercise.
- Independent eligibility checks: **400,000**, with **0 mismatches**. Outcomes: 230,179 eligible, 133,933 ineligible and 35,888 incomplete. These are scenario-outcome totals across 20 drives, not distinct student counts.
- The oracle uses deterministic fixture formulas plus a separate three-valued interpreter. It does not calculate expected outcomes by calling the production evaluator. The drive wizard's known-graduation-year baseline is included explicitly.

## Twenty scenarios

1. No existing offers — two rounds and joined offer verified.
2. CSE/IT and CGPA 7.5 — two rounds and joined offer verified.
3. Zero active backlogs — two rounds and joined offer verified.
4. No historical backlogs — two rounds and joined offer verified.
5. School marks above 75 — two rounds and joined offer verified.
6. Education gap at most one year — two rounds and joined offer verified.
7. Diploma entry — two rounds and joined offer verified.
8. Python skill — two rounds and joined offer verified.
9. Selected graduation batches — two rounds and joined offer verified.
10. CGPA 8 or above — two rounds and joined offer verified.
11. Class 10 at least 80 — two rounds and joined offer verified.
12. Class 12 at least 80 — two rounds and joined offer verified.
13. Zero education gap — two rounds and joined offer verified.
14. CSE/ECE branches — two rounds and joined offer verified.
15. Known graduation year — two rounds and joined offer verified.
16. At most one backlog — two rounds and joined offer verified.
17. CGPA and school performance — two rounds and joined offer verified.
18. Backlogs and school performance — two rounds and joined offer verified.
19. Diploma or Class 12 — two rounds and joined offer verified.
20. Graduate academic readiness — two rounds and joined offer verified.

## Integrity and recovery

The working database was not reset or restored. Migrations, one-step downgrade/re-upgrade, backup and restore were exercised on isolated PostgreSQL. The retained custom-format dump excludes private document bytes; those are separately retained under the run's `storage` directory. The restore verifier creates and removes only its generated restore database.

Early harness attempts failed on UUID serialization, required recruiter setup, baseline-oracle setup and HTTP 202 handling. Those logs remain retained. They are test-harness corrections, not counted as application defects. Final successful acceptance evidence is separate from those failures.

## Limits

This is a local operational simulation. It does not establish production capacity, real institutional data quality, actual provider delivery, physical mobile performance or exhaustive screen/control acceptance.
