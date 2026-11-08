# Native DigitalOcean deployment: shared 1 GB Droplet

Prepared target: **Ubuntu 24.04 LTS, x86_64, Python 3.12, PostgreSQL 16**. No Docker, Flutter SDK, compiler toolchain or malware scanner runs on the Droplet. A different OS/CPU requires adapting and retesting this profile before setup.

The workflow builds on GitHub, runs backend/frontend checks, packages the frontend and Linux Python wheels, then exercises a disposable native Ubuntu VM before deployment. Production SSH deployment is disabled until repository variable `DO_DEPLOY_ENABLED` is set to `true`. These files alone do not establish production acceptance or capacity.

## Resource profile

- Nginx serves static Flutter files and proxies `/api/` to loopback port 8018. The frontend uses `/api`, so no domain or secrets are compiled into it.
- One Uvicorn process runs the existing embedded background workers. Do not add API replicas or workers without separating/coordining those workers first.
- The API has a 256 MB memory pressure threshold and a 384 MB hard limit. A request exceeding that budget can restart the process; these are containment settings, not measured capacity guarantees.
- A dedicated `16/campushub` PostgreSQL cluster listens only on `127.0.0.1:55434`, with 64 MB shared buffers, 24 connections and 1 MB query work memory. Existing PostgreSQL clusters are not retuned or stopped.
- Each application connection pool has one connection and zero overflow. PostgreSQL connections are lazy; separate account pools remain separate for authorization.
- Backups stream into age encryption, keep seven days of local files, and briefly stop the API for a coherent database/document snapshot. Each successful release keeps the active release plus two predecessors and removes its uploaded archive.
- No swap file is automatically created. Swap can soften an occasional memory spike but cannot establish acceptable capacity for multiple applications. Check RAM/disk usage under representative concurrent login, import, report and export workloads before admitting users or adding more apps.

## Information to supply later

1. Droplet IP, SSH port, existing SSH/sudo username and confirmation of Ubuntu 24.04 x86_64.
2. App domain/subdomain and a contact email for TLS certificate issuance. Its DNS must point to this Droplet before setup.
3. Institution name, unique institution code and first officer email. Enter the officer password privately during bootstrap.
4. A deployment SSH public key to install for that user, with its private key held in GitHub environment secrets; a verified server SSH host key.
5. SMTP provider/server/port/sender and private credentials when account recovery email should be enabled. Optional AI/calendar/Drive integrations need their own server-only credentials.

No DigitalOcean API token is needed for this SSH-based workflow. Do not commit passwords, database dumps, private keys or generated `/etc/campushub` files.

## First installation

Commit/push the prepared source changes when ready. The `Native DigitalOcean release` workflow runs checks and publishes artifact `campushub-COMMIT_SHA`, containing `release.tar.gz` and `release.sha256`. Use a successful **main-branch** run for installation. Leave `DO_DEPLOY_ENABLED` unset initially.

Download that artifact. Copy it to the server using your normal trusted SSH access. On the server, verify it before extraction, from the directory containing both files:

```bash
sha256sum -c release.sha256
mkdir -p /tmp/campushub-first-install
tar -xzf release.tar.gz -C /tmp/campushub-first-install
sudo bash /tmp/campushub-first-install/infrastructure/digitalocean/setup.sh \
  YOUR_DOMAIN CERTIFICATE_CONTACT_EMAIL EXISTING_SSH_USER
```

Setup installs packages, creates the app's unprivileged OS user and dedicated database cluster, generates private credentials and MFA/JWT keys, configures PostgreSQL TLS and Nginx, obtains a real HTTPS certificate, and installs systemd units. It does not start an uninitialized API or create sample data. Re-running setup preserves credentials and refuses a different domain. Setup temporarily puts only the CampusHub vhost into maintenance mode for certificate issuance.

The installer grants the chosen non-root SSH user passwordless access to `/usr/local/sbin/campushub-release`. That command installs application code with root privileges; restrict its key and GitHub production access accordingly. It does not grant arbitrary passwordless sudo commands.

Public ingress needs TCP 80/443 and your SSH port. PostgreSQL 55434 and API 8018 must remain private. Use a DigitalOcean Cloud Firewall and preserve your working SSH access; the installer deliberately does not rewrite a shared server's firewall or SSH configuration.

Copy the release into the dedicated incoming directory, substituting the exact 40-character commit SHA from the workflow:

```bash
COMMIT=EXACT_40_CHARACTER_COMMIT_SHA
cp release.tar.gz "/opt/campushub/incoming/$COMMIT.tar.gz"
DIGEST=$(sha256sum release.tar.gz | cut -d ' ' -f 1)
sudo /usr/local/sbin/campushub-release \
  "/opt/campushub/incoming/$COMMIT.tar.gz" "$COMMIT" "$DIGEST"
```

The deployer validates the hash, commit manifest and archive paths, installs only prebuilt wheels, stops the API, backs up an existing installation, upgrades Alembic to its current head, provisions/refreshes all six database service accounts and row policies, verifies role restrictions, switches the release link and checks internal and public HTTPS health. The database administrator connection is available only to root maintenance commands, never to the serving API environment.

On the first installation, create the fresh institution/officer:

```bash
sudo /opt/campushub/current/.venv/bin/python \
  /opt/campushub/current/scripts/native_admin.py bootstrap
```

The command prompts for officer email, institution name/code and password. It refuses an existing email and adds no demo students or companies. MFA enrollment is optional by default. Users who enable an authenticator continue to verify it at sign-in and should save their recovery codes privately.

Set `REQUIRE_STAFF_MFA=false` for password-only access by staff who have not opted into MFA. Keep `MFA_ENCRYPTION_KEY` configured for optional enrollment. A release can explicitly update this non-secret policy by adding `"runtime_settings": {"REQUIRE_STAFF_MFA": false}` to `release.json`; native verification applies only this allowlisted boolean and retains a private original configuration backup. Omitting the field preserves the server's existing policy.

For a main platform operator, explicitly grant the additional permission after bootstrap:

```bash
sudo /opt/campushub/current/.venv/bin/python \
  /opt/campushub/current/scripts/native_admin.py grant-platform-admin --email TRUSTED_OPERATOR_EMAIL
```

On shared servers, back up and disable any previous vhost for this exact domain before the first installation; do not disable other applications' vhosts. ACME challenges use `/var/www/letsencrypt`, which also supports existing certificates issued with that common webroot.

## Private settings

`/etc/campushub/runtime.env` is root-owned and readable by the app group. It contains six separate PostgreSQL URLs, JWT/MFA secrets, exact HTTPS origin/host settings, verified database TLS trust, pool limits and persistent storage paths. Administrator credentials and database-role passwords remain in root-only `maintenance.env` and `db-roles.json`.

`MALWARE_SCANNER` is intentionally absent. Accepted validated PDFs retain `scan_status=not_configured`; they are not claimed to be malware-scanned. File type/size, active-PDF, authorization and private storage checks remain.

External delivery and recovery email start disabled. To configure SMTP, privately edit `runtime.env`, adding `SMTP_HOST`, `SMTP_PORT`, `SMTP_TLS`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_SENDER` and setting `EXTERNAL_DELIVERY_ENABLED=true` and `RECOVERY_EMAIL_ENABLED=true`. Use single-quoted values for passwords containing punctuation; do not place literal newlines in values. Then restart the service and test delivery to your inbox before relying on password recovery. Do not use development-only recovery files as a production mail service.

```bash
sudo systemctl restart campushub
sudo /opt/campushub/current/.venv/bin/python \
  /opt/campushub/current/scripts/native_admin.py health
```

Database certificates are generated with a localhost/IP SAN and expire after ten years; renew earlier under your certificate policy. Rebuild `/etc/campushub/ca-bundle.pem` from system CA certificates plus the app database certificate after CA-store changes. The public Let's Encrypt certificate renews through `certbot.timer`, with an Nginx reload hook.

## Enable GitHub deployments

Create a GitHub environment named `production`, restrict it to `main`, and add these secrets:

- `DO_HOST`: Droplet IP or SSH hostname.
- `DO_USER`: the existing SSH user passed to setup.
- `DO_PORT`: SSH port; defaults to 22.
- `DO_SSH_KEY`: deployment private key.
- `DO_KNOWN_HOSTS`: verified OpenSSH known_hosts entry for the server. For a nonstandard port use `[hostname]:port` syntax. Verify the fingerprint through the DigitalOcean console or an already trusted connection; do not blindly trust a newly scanned key.

Set **repository variable** `DO_DEPLOY_ENABLED=true` only after first-install acceptance. Successful main-branch pushes then deploy the exact artifact that passed native integration. Pull requests run checks/build/integration but never deployment. You can also use **Run workflow** on main. GitHub artifacts have seven-day retention; download what you need to retain longer.

Do not re-run deployment for an already installed SHA: existing release directories are protected against overwrite. If a deployment was interrupted, inspect its directory and migration state first; create a new reviewed commit/release for the retry.

## Backup and restoration verification

The installer generates `/etc/campushub/backup.key` and a public recipient file. Copy the private identity to your password manager or another private off-machine location. It is deliberately excluded from configuration backup archives.

After bootstrap, create and verify the first snapshot, then enable daily backups:

```bash
sudo flock -n /var/lock/campushub-deploy.lock \
  bash /opt/campushub/current/infrastructure/digitalocean/backup.sh
sudo bash /opt/campushub/current/infrastructure/digitalocean/verify-restore.sh \
  /var/backups/campushub/SNAPSHOT_DIRECTORY/database.dump.age \
  /etc/campushub/backup.key
sudo systemctl enable --now campushub-backup.timer
```

Restore verification creates a unique temporary database, imports the full dump with the existing cluster roles, checks the migration and representative counts, then drops only that temporary database. It never overwrites `placement`. Separately decrypt/list the document archive and confirm representative files match the database. Do not extract a backup over live document storage while the API is running.

Each snapshot has an encrypted database dump, encrypted document archive, encrypted private configuration archive, release metadata, SHA256 sums and a `complete` marker. Ignore incomplete snapshots. Daily retention removes snapshot files older than seven days only after a new successful snapshot.

These backups live on the same Droplet, so they do **not** protect against loss of the Droplet or disk. Copy complete encrypted snapshots elsewhere when possible. For disaster recovery onto a replacement machine, restore configuration and its permissions privately, initialize the dedicated cluster, recreate/provision the service roles using the saved passwords, and restore into an empty database before switching traffic. Verify database plus document recovery on an isolated host; the supplied verification command tests a database restore on the existing cluster, not a complete lost-server recovery.

## Failure handling and acceptance

If migration, role checks or internal health fails, the API remains stopped and maintenance mode remains enabled. Logs intentionally avoid echoing administrator database connection errors, which can contain secrets. An administrator can investigate the command privately on the server. Do not restart uncertain schema/code combinations.

There is no automatic Alembic downgrade or database restore. A previous code release may be selected only after confirming compatibility with the current schema. Backups are taken before upgrades so a reviewed recovery path remains available.

After installation, check HTTPS and renewal, first login/MFA, a representative upload/download, student/company workflows, mail recovery if configured, backup restoration, and memory/disk usage under your expected load. Useful commands:

```bash
sudo systemctl status campushub postgresql@16-campushub nginx
sudo systemctl show campushub -p MemoryCurrent -p MemoryPeak -p MemoryMax
free -m
df -h
sudo journalctl -u campushub -n 50 --no-pager
sudo systemctl list-timers campushub-backup.timer certbot.timer
```

Capacity on a shared 1 GB server is not certified. The account pools and memory cap contain this app's resource use; imports/reports can still fail under pressure, and other apps can exhaust host resources. Keep production access limited until the real deployment passes representative load tests.

## Local verification for these files

Run `python -m unittest discover -s deployment_tests -v`, ShellCheck and Bash syntax validation for `infrastructure/digitalocean/*.sh`, and the isolated PostgreSQL security runner for `test_database_roles.py`, `test_security_uploads.py` and `test_database_pool.py`. The GitHub workflow adds complete backend/frontend checks and native Ubuntu integration. Windows-local checks do not establish systemd/Nginx/Let's Encrypt acceptance.

Preparation checks on 4 November 2026: seven deployment tests passed; 16 isolated PostgreSQL regressions passed after fresh migrations, including real role/RLS dispatch and upload behavior. ShellCheck 0.11.0, Bash syntax, actionlint 1.7.12, Python compilation and Git whitespace checks passed. Isolated PostgreSQL evidence is retained locally under `.runtime/security-validation-rgyf7t4q/`. The GitHub workflow, native Linux integration, real certificate issuance and 1 GB capacity tests have not yet run.
