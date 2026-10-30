# Local backup and isolated restore

Run from the repository root with the existing .env and virtual environment:

```powershell
.\.venv\Scripts\python scripts/backup_restore.py backup
.\.venv\Scripts\python scripts/backup_restore.py verify .runtime/backups/placement-YYYYMMDD-HHMMSS.dump
```

Set PG_BIN to the directory containing pg_dump/pg_restore when their installed location differs. Credentials come from DATABASE_URL and are supplied to child processes through PGPASSWORD, not printed in command arguments. This utility refuses non-loopback database hosts.

Backups use PostgreSQL custom format, exclude owner/ACL assignments and are stored under the Git-ignored .runtime/backups directory. The verify command creates a random placement_restore_* database, restores with exit-on-error, checks its migration and core record counts/size, writes .runtime/restore-verification.json, closes the connection and drops only that generated database. There is no option to restore over the working database.

Verified during Phase 3: a 76,468,184-byte backup at migration 0011 restored 20,003 students, 4 companies, 20,051 applications and one offer into an isolated 537,686,499-byte database. Subsequent migrations/benchmark fixtures require a new backup; see the final completion evidence for the latest verification.

Database backups do not include private filesystem documents, photos, offer letters or exports. Back up the configured STORAGE_PATH together with its database snapshot and protect both with institution-approved encryption/access. Export files are temporary and are not a substitute for a database backup. A production disaster recovery procedure and off-machine retention policy are outside this local-only utility.

## Encrypted database and file recovery bundles

When Google Drive storage is connected, recovery bundles also include the encrypted `GOOGLE_DRIVE_CREDENTIALS_PATH` tree under `drive-vault/`. Restore that tree to the configured private vault location alongside the database and retain `GOOGLE_DRIVE_ENCRYPTION_KEY` separately. Drive file contents stay in Google Drive and are not copied into the bundle; account access and institution retention remain necessary. See [Google Drive storage](GOOGLE_DRIVE_STORAGE.md).

`scripts/recovery_bundle.py` creates an authenticated AES-256-GCM bundle containing the PostgreSQL custom dump, private storage files and a SHA-256 manifest. It streams encryption and rejects unsafe archive paths, duplicate entries and checksum changes. Stop the API and all workers before capture so the database and files form one consistent backup. Supply `PG_BIN` and a private `BACKUP_ENCRYPTION_KEY` (URL-safe base64 encoding of 32 random bytes); keep that key separately from backups.

```
python scripts/recovery_bundle.py backup <new-backup-path>.bundle --application-stopped
python scripts/recovery_bundle.py verify <backup-path>.bundle
```

Verification authenticates/decrypts in temporary private storage, checks every file and runs the existing isolated database restore utility. It never overwrites working storage or a working database. Run verification against a dedicated loopback verification database account/environment; the existing restore utility intentionally refuses remote hosts. For recovery, provision a new environment, restore the verified database with deployment administration credentials, copy the verified storage tree, provision service roles, then run acceptance before directing traffic there.

The release runner exercises bundle capture and verification with a disposable key and database. Its encrypted artifact is test evidence, not an operational backup. Production still needs a scheduled maintenance/snapshot process, off-machine encrypted copies, separate key escrow, retention/ACL policy and a restore drill. The code does not guess a remote destination or install scheduled jobs on this machine.

## Verified replication and retention policy

`scripts/backup_policy.py deploy/backup-policy.example.json --application-stopped` captures an encrypted bundle, verifies an isolated restore, copies it to a preprovisioned replica directory with checksum verification, then applies retention. Configure real destinations before use. Production requires `BACKUP_VERIFICATION_DATABASE_URL` for a dedicated loopback restore environment and the separately protected encryption key.

The authenticated ownership index binds both directories. Retention only removes indexed, restore-verified bundles with intact copies, preserving at least two newest snapshots. Unindexed files are untouched; altered manifests, missing/corrupt protected copies, symlinks and escaping paths stop retention. The sample replica path does not prove off-machine storage: the operator must provision and verify that storage, ACLs, key escrow and maintenance scheduling. No scheduled job or real remote copy was installed by this implementation.
