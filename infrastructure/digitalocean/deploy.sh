#!/usr/bin/env bash
# Installed root-owned as /usr/local/sbin/campushub-release.
set -Eeuo pipefail
# Releases and virtual environments must be traversable by the service account,
# even when a root caller uses a private-file umask.
umask 022
[[ $(id -u) == 0 ]] || { echo 'Run through sudo'; exit 1; }
[[ $# == 3 ]] || { echo 'Usage: campushub-release ARCHIVE COMMIT_SHA ARCHIVE_SHA256'; exit 1; }
archive=$(realpath -e -- "$1")
commit=$2
digest=$3
[[ "$commit" =~ ^[a-f0-9]{40}$ && "$digest" =~ ^[a-f0-9]{64}$ ]] || exit 1
[[ "$archive" == "/opt/campushub/incoming/$commit.tar.gz" ]] || { echo 'Archive must be in the dedicated incoming directory'; exit 1; }
exec 9>/var/lock/campushub-deploy.lock
flock -n 9 || { echo 'Deployment or backup already running'; exit 1; }
available_kb=$(df --output=avail /opt/campushub | tail -n 1)
(( available_kb >= 2097152 )) || { echo 'Keep at least 2 GiB free before deploying'; exit 1; }
release="/opt/campushub/releases/$commit"
python3 /usr/local/lib/campushub/release_archive.py "$archive" "$release" "$commit" "$digest"
chmod -R u=rwX,go=rX "$release"
python3.12 -m venv "$release/.venv"
"$release/.venv/bin/python" -m pip install --no-cache-dir --no-index --find-links "$release/wheelhouse" -r "$release/backend/requirements.lock.txt" >/dev/null
# Dependencies are installed before downtime. No source/package builds on host.
touch /var/lib/campushub/maintenance
systemctl stop campushub
if [[ -L /opt/campushub/current ]]; then
    bash /opt/campushub/current/infrastructure/digitalocean/backup.sh
fi
admin=("$release/.venv/bin/python" "$release/scripts/native_admin.py")
"${admin[@]}" init-db
"${admin[@]}" migrate
"${admin[@]}" verify-roles
# Migration failures leave serving stopped. Never silently undo a DB migration.
ln -s "$release" /opt/campushub/current.next
mv -Tf /opt/campushub/current.next /opt/campushub/current
systemctl start campushub
healthy=false
for _attempt in {1..30}; do
    if "${admin[@]}" health >/dev/null 2>&1; then healthy=true; break; fi
    sleep 2
done
if ! "$healthy"; then
    systemctl stop campushub
    echo 'Health check failed; API remains stopped and maintenance mode remains on' >&2
    exit 1
fi
rm -f /var/lib/campushub/maintenance
domain=$(python3 -c "import json; print(json.load(open('/etc/campushub/deployment.json'))['domain'])")
if ! curl --fail --silent --show-error --retry 5 --retry-delay 2 "https://$domain/api/health" >/dev/null; then
    touch /var/lib/campushub/maintenance
    systemctl stop campushub
    echo 'Public HTTPS health failed; API stopped for investigation' >&2
    exit 1
fi
printf '%s\n' "$commit" > /opt/campushub/current-release
touch "$release/.deployed"
"$release/.venv/bin/python" "$release/scripts/native_prune.py"
rm -f -- "$archive"
echo 'Release healthy. Inspect memory usage and complete live acceptance before admitting users.'

