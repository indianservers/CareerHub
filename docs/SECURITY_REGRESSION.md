# Security regression

Final isolated PostgreSQL regression count: **131 passed**. Negative checks and existing tests cover institution/student isolation, assistant restrictions, protected documents, field-policy redaction, JWT/refresh handling, export authorization/revocation, bulk review/version checks and eligibility override controls.

Live stress checks additionally rejected cross-student profile access, student communication-history access and assistant channel configuration. Both filtered exports excluded the foreign student. The academic-preview correction only fills fields permitted by the existing projection; the confidential-CGPA regression still passes.

No real bulk messages were sent. Communication load tests use synthetic local ledger fixtures and local adapters. Actual email and WhatsApp sandbox-provider acceptance remains blocked on provider configuration. Provider secrets were neither requested in chat nor written into reports.

Evidence: `.runtime/release-validation-uc_0lpka/validation.json`, `simulation.json`, `stress.json`, stage logs and the isolated `simulation.dump`. Timings are local loopback HTTP, not remote production or mobile-device measurements.

This is regression evidence, not a penetration-test certification. Exhaustive endpoint-by-endpoint manual testing, a fresh dependency advisory scan and physical-device secure-storage/file-sharing checks remain outstanding.
