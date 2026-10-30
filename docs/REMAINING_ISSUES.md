# Remaining acceptance work — 30 October 2026

Implementation details and current verification evidence are in [Module completion](MODULE_COMPLETION.md). Earlier 87/120-test and missing-MFA/onboarding reports are historical and superseded.

## Application gaps closed in the latest pass

- Saved student intake drafts restore private photos/PDFs; submission publishes records/files/evidence links together with rollback and retry protection.
- Combined CRM onboarding uses the full shared HR field set, private drafts and atomic multi-contact save.
- Scheduled reports support versioned editing, pause/resume and run-now, with owner/permission/timezone validation.
- Search shows request errors, retry, empty states and page navigation.
- Account security supports recovery-code renewal and policy-aware MFA removal; account-recovery delivery uses a committed encrypted outbox.
- Officer settings expose configuration readiness without exposing secrets. Backup tooling supports authenticated replica verification and conservative retention.
- Grid default pinning and labelled screen-reader cell controls are covered by regression tests.

## Deployment and device acceptance still required

- Configure institution SMTP/WhatsApp accounts, approved templates and signed callbacks; verify real sandbox receipts and inbox delivery. External delivery remains disabled locally.
- Install/configure the upload scanner; verify current signatures and real rejection behavior.
- Provision production service accounts, MFA enforcement, TLS/DNS/ingress, real off-machine backup destinations, key escrow and maintenance scheduling. Run an operational restore drill.
- Complete physical Android/iOS, screen-reader, large-font, rotation, native file sharing/download, QR/camera and dialer/email handoff acceptance. Only the previously observed Android emulator is available; iOS requires an Apple build/device environment.
- Complete exhaustive manual acceptance of every control and sustained production-concurrency/mobile-frame-rate measurements. The scoped desktop CRM browser journey and automated responsive tests do not establish these results.
- Restart the existing application and synchronize its dependencies to the updated lock. Windows held the old cryptography binary open; final release validation uses the fully upgraded isolated `.runtime/completion-venv` environment. Do not deploy the old runtime.

The confirmed local development database was backed up and upgraded to migration `0021`. No student/company records were reset. Dependency scan evidence is retained in `.runtime/completion-pip-audit-fixed.json`; it reports no known advisories for the updated lock, not a guarantee against unknown vulnerabilities.
