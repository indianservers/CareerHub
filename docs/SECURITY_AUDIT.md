# Security audit scope — 30 October 2026

The complete backend suite passed against a fresh isolated PostgreSQL database: 120 tests covering authentication/session rotation, institution scoping, field permissions, protected student records, reviewed bulk operations, export authorization, lifecycle gates and competing operations. This is regression coverage, not an independent penetration-test certification.

Live checks additionally verified that a student cannot query the staff directory, an assistant cannot preview officer-only bulk verification, and authorized student previews do not expose storage keys or password hashes. Existing synthetic fixtures were used; no external communication was dispatched by this audit.

The mobile fixes change presentation only. They do not widen API permissions, relax document access, change eligibility rules, disable TLS in production or modify migrations. The debug APK points to a loopback API through `adb reverse`; it is a local development artifact.

Native UI experiments used existing synthetic credentials without printing access tokens or passwords. The experimental key-injection runner was removed after unreliable emulator input. Device screenshots and test account files remain under ignored `.runtime` storage. Treat that evidence as private because authenticated screenshots can contain student information.

No new confirmed critical security defect was identified in the checks performed. Open work includes an endpoint-by-endpoint manual authorization review, a fresh dependency advisory scan, physical-device secure-storage and logout/relaunch checks, and native file-sharing/download checks. These are unverified areas, not a claim of known exploitation.
