#!/usr/bin/env bash
# Caller owns /var/lock/campushub-deploy.lock; direct calls must use flock.
set -Eeuo pipefail
[[ $(id -u) == 0 ]] || exit 1
umask 077
root=/var/backups/campushub
mkdir -p "$root"
available_kb=$(df --output=avail "$root" | tail -n 1)
(( available_kb >= 1048576 )) || { echo 'Backup refused: less than 1 GiB free'; exit 1; }
directory=$(mktemp -d "$root/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")
recipient=$(cat /etc/campushub/backup-recipient.txt)
was_running=false
had_maintenance=false
[[ -f /var/lib/campushub/maintenance ]] && had_maintenance=true
systemctl is-active --quiet campushub && was_running=true
touch /var/lib/campushub/maintenance
resume() {
    if "$was_running"; then
        systemctl start campushub
        # Keep maintenance on if restart/health fails.
        for _attempt in {1..30}; do
            if /opt/campushub/current/.venv/bin/python /opt/campushub/current/scripts/native_admin.py health >/dev/null 2>&1; then
                if ! "$had_maintenance"; then rm -f /var/lib/campushub/maintenance; fi
                return
            fi
            sleep 2
        done
        echo 'API did not recover after backup; maintenance remains enabled' >&2
        return 1
    fi
}
trap resume EXIT
systemctl stop campushub
# PostgreSQL administrator includes every tenant despite FORCE RLS.
runuser -u postgres -- /usr/lib/postgresql/16/bin/pg_dump -h /var/run/postgresql -p 55434 -U postgres -d placement -Fc --no-owner --no-acl \
    | age -r "$recipient" -o "$directory/database.dump.age"
tar -C /var/lib/campushub --exclude=acme --exclude=maintenance -czf - . \
    | age -r "$recipient" -o "$directory/documents.tar.gz.age"
# Backup keys are deliberately excluded; keep the identity off-machine.
tar -C /etc/campushub --exclude=backup.key -czf - . \
    | age -r "$recipient" -o "$directory/config.tar.gz.age"
if [[ -f /opt/campushub/current-release ]]; then
    cat /opt/campushub/current-release > "$directory/release.txt"
else
    printf 'initial-release\n' > "$directory/release.txt"
fi
(cd "$directory" && sha256sum ./*.age > SHA256SUMS)
touch "$directory/complete"
# Bound local retention to seven days, only after a successful new snapshot.
find "$root" -mindepth 2 -maxdepth 2 -type f -mtime +7 -delete
echo "Encrypted database/files/config snapshot created: $directory"
echo 'Local backups share the Droplet failure domain. Copy complete snapshots and the private identity elsewhere.'

