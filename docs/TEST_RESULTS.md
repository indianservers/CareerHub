# Application audit test results — 30 October 2026

This is an evidence ledger, not a statement that every screen or control has been manually tested.

- **PostgreSQL: 120 passed.** `python scripts/verify_student_directory.py backend/tests` created a separate temporary PostgreSQL server and database, migrated it, ran the complete backend suite and stopped that server. Working records were not reset. Evidence: `.runtime/mobile-audit-postgres.log`; detailed output in `.runtime/directory-pg-test-wjz_7lvz/validation.log`.
- **Flutter: 87 passed.** `flutter test --no-pub`. Evidence: `.runtime/mobile-audit-flutter-final.log`.
- **Analyzer: no issues.** `flutter analyze --no-pub`. Evidence: `.runtime/mobile-audit-analyze-final.log`.
- **Android debug APK built.** Evidence: `.runtime/mobile-apk-final.log`; artifact: `frontend/build/app/outputs/flutter-apk/app-debug.apk`.
- **Fresh migration chain passed:** revision `0016`, 113 database tables including Alembic's version table. Evidence: `.runtime/mobile-audit-migrations.log`. No new migration was required by these mobile changes.
- **Live officer/assistant/student access check passed:** six directory views use consistent counts, authorized previews work, and students receive 403 for the staff directory. Evidence: `.runtime/mobile-audit-live-workspace.log`.
- **Live lifecycle persistence check passed:** the existing synthetic joined offer, three interview rounds, and unique-company timeline remain intact. Evidence: `.runtime/mobile-audit-lifecycle.log`. This is a persisted-fixture recheck, not a newly created lifecycle or server-restart exercise.

The initial SQLite run had 115 passes, one skip and four failures: calendar resource concurrency, competing offer acceptance, concurrent application idempotency and timezone serialization. All four passed on PostgreSQL. SQLite does not validate PostgreSQL row locking or timestamp behavior. Do not describe that SQLite run as a passing suite.

The initial Flutter run caught a transient compile error while another active workspace edit was in progress, and a real narrow-screen directory pagination failure. The final complete run passed after the directory correction and the other edit completed.

## Device evidence

ADB and Flutter detected only `emulator-5556`, Android 17/API 37, x86_64. The native app was installed and the login page rendered at 720×1280 physical pixels. `.runtime/mobile-emulator-login.png` captures that page. Widget regression tests explicitly model system bars and an open keyboard. These checks are separate from physical-phone verification.

**Physical phone testing remains pending.** No authorized physical device appeared in ADB. Do not mark physical Android, iOS, camera/file-picker behavior, native download handling or every role's native workflow as passed based on widget tests.

The native officer dashboard also rendered after login; `.runtime/mobile-dashboard.png` captures it with synthetic QA counts. This is an observed native login/dashboard check, not acceptance of every officer action.

An experimental ADB key-injection login runner was unreliable on this emulator: input-value verification failed before submission on its final attempt. It was removed rather than delivered as a passing automated smoke test. No per-role native acceptance result is claimed. Native email/browser/dialer handoff is covered by three passing channel-contract tests; actual external-app handoff remains pending.

The release web build also passed; evidence: `.runtime/mobile-audit-web-build.log`. Use `scripts/build-android-local.ps1` for the repeatable local debug build with process-scoped Java temporary-directory settings.
