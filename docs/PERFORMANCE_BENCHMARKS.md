# Performance benchmarks

Evidence: `.runtime/release-validation-uc_0lpka/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements.

Method: one warmup and 20 measured requests per query, concurrency four. Shared synthetic dataset and completed placement fixtures; all queries use the server-side cohort.

- **multi_sort**: average **533.462 ms**, p95 **595.744 ms** (20 samples).
- **advanced_filter**: average **203.037 ms**, p95 **233.66 ms** (20 samples).
- **grouping**: average **62.761 ms**, p95 **73.22 ms** (20 samples).
- **search**: average **69.288 ms**, p95 **90.723 ms** (20 samples).
- **rich_directory**: average **3276.106 ms**, p95 **3375.677 ms** (20 samples).

Application requests (new plus idempotent retries): average **435.478 ms**, p95 **947.148 ms**, 401 successful samples on the busiest application endpoint.
Filtered 4,000-row query/selection/export/download/parse: **0.84 seconds**. Concurrent 20,000-row and 4,000-row exports: **3.861 seconds** together.

Analytics reconciled against independent SQL: unique placed students, live offer count, average/highest/median of each student’s highest live INR offer. Twenty offers belong to one placed student; offer count must not be displayed as twenty placed students.

Recorded hardware: {"processor": "Intel64 Family 6 Model 151 Stepping 5, GenuineIntel", "logical_cpus": 12}.

Rich-directory latency remains a tuning opportunity. These numbers do not establish mobile-device responsiveness, release frame rate, sustained hundreds-of-request concurrency or remote production latency. Previous working-database benchmark results use different query/data states and are not a controlled before/after comparison.

## Current module-completion measurements

The new release run `.runtime/release-validation-2f2nhl_f` passed 20,000-student stress and reconciliation checks. Full HTTP p95 values (20 samples, concurrency four): search 103.101 ms; advanced filters 281.808 ms; grouping 79.982 ms; multi-sort 959.823 ms; rich directory 4,333.219 ms. These remain local measurements.

A subsequent authoritative attempt-history fold removed a redundant full-history scan/join while retaining latest/best grading and backlog history. A controlled before/after direct-service benchmark on the same retained fixture produced identical responses across 20,000 students; p95 decreased from 2,177.004 to 1,789.757 ms (20 samples per variant, concurrency four). This measurement excludes HTTP and must not be presented as a replacement for the earlier HTTP percentile or as a production/mobile guarantee. Evidence is retained in `directory-optimization.json` and the query-plan files alongside the release validation.

PostgreSQL statement and idle-transaction budgets now bound future expensive requests. A pre-existing read-only directory statement running over 13 hours was cancelled to unblock the local additive schema upgrade. It was not a write transaction.
