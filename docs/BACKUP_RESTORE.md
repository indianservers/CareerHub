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
