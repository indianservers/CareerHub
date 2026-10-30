# Concurrent placement operations

Evidence: `.runtime/release-validation-uc_0lpka/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements.

- **200 distinct student identities**, maximum **20 requests in flight**, 400 application/retry requests in 9.087 seconds. No duplicate applications. This is not a claim of 200 simultaneous requests.
- Two distinct officers editing one company: HTTP **200 / 409**, zero lost updates.
- Two distinct officers editing one shortlist: HTTP **200 / 409**, zero lost updates.
- Additional PostgreSQL regressions exercise two assistants writing attendance, two officers approving an offer, and profile changes during evaluation. See `.runtime/release-additional-races.log` and the final complete PostgreSQL suite.
- Existing PostgreSQL regressions cover competing offer acceptance, calendar overlap races, idempotent student submissions and transactional bulk rollback.
- Concurrent XLSX exports: one **20,000-row** cohort and one **4,000-row** CSE cohort. Both completed in 3.861 seconds end-to-end together. Zero foreign/out-of-filter rows.
- Two local queue workers processed **1800** targeted jobs in **0.213 seconds**. 1638 local previews and 162 opt-out suppressions; zero duplicate attempts for previews. These are not delivered email/WhatsApp messages.

## Snapshot correction

Eligibility compares source revision signatures before and after loading normalized facts. A concurrent profile change yields an actionable HTTP 409, with no mixed-version eligibility persistence. This optimistic check avoids holding locks on all 20,000 profiles. It may require a retry during active editing; sustained write-heavy traffic still needs production-scale profiling.
