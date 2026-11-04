#!/usr/bin/env bash
# Run once from an extracted GitHub release on Ubuntu 24.04 x86_64.
set -Eeuo pipefail
[[ $(id -u) == 0 ]] || { echo 'Run with sudo'; exit 1; }
[[ $# == 3 ]] || { echo 'Usage: setup.sh DOMAIN CERTIFICATE_EMAIL EXISTING_SSH_USER'; exit 1; }
# shellcheck source=/dev/null
source /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 && $(uname -m) == x86_64 ]] || { echo 'This profile requires Ubuntu 24.04 x86_64'; exit 1; }
SOURCE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
domain=${1,,}
email=$2
deploy_user=$3
[[ "$deploy_user" =~ ^[a-z_][a-z0-9_-]*$ ]] && id "$deploy_user" >/dev/null
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y python3.12-venv nginx postgresql-common openssl ca-certificates certbot age
# Suppress automatic creation of an unused default cluster during this install.
install -d /etc/postgresql-common/createcluster.d
cluster_option=/etc/postgresql-common/createcluster.d/99-campushub-install.conf
[[ ! -e "$cluster_option" ]] || { echo 'Remove the stale installer option after review'; exit 1; }
printf 'create_main_cluster = false\n' > "$cluster_option"
trap 'rm -f -- "$cluster_option"' EXIT
DEBIAN_FRONTEND=noninteractive apt-get install -y postgresql-16
rm -f -- "$cluster_option"
trap - EXIT
id campushub >/dev/null 2>&1 || useradd --system --home-dir /var/lib/campushub --shell /usr/sbin/nologin campushub
install -d -m 755 /opt/campushub /opt/campushub/releases /usr/local/lib/campushub
# Traverse-only permission lets Nginx reach the public ACME directory. Private
# app subdirectories are created with the service's 0077 umask.
install -d -m 751 -o campushub -g campushub /var/lib/campushub
install -d -m 755 /var/www/letsencrypt
install -d -m 700 /var/backups/campushub
install -d -m 700 -o "$deploy_user" -g "$(id -gn "$deploy_user")" /opt/campushub/incoming
if [[ ! -f /etc/campushub/deployment.json ]]; then
    python3 "$SOURCE/scripts/native_config.py" --domain "$domain" --email "$email"
fi
# Do not rotate credentials or silently switch an existing installation's domain.
python3 - "$domain" <<'PY'
import json,sys
assert json.load(open('/etc/campushub/deployment.json'))['domain'] == sys.argv[1].lower(), 'Existing domain differs'
PY
chown root:campushub /etc/campushub /etc/campushub/runtime.env
chmod 750 /etc/campushub
chmod 640 /etc/campushub/runtime.env
bash "$SOURCE/infrastructure/digitalocean/database.sh"
install -m 644 "$SOURCE/infrastructure/digitalocean/campushub.service" /etc/systemd/system/campushub.service
install -m 644 "$SOURCE/infrastructure/digitalocean/campushub-backup.service" /etc/systemd/system/campushub-backup.service
install -m 644 "$SOURCE/infrastructure/digitalocean/campushub-backup.timer" /etc/systemd/system/campushub-backup.timer
install -m 755 "$SOURCE/infrastructure/digitalocean/deploy.sh" /usr/local/sbin/campushub-release
install -m 644 "$SOURCE/scripts/release_archive.py" /usr/local/lib/campushub/release_archive.py
if [[ "$deploy_user" != root ]]; then
    sudoers_file=$(mktemp)
    printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/campushub-release *\n' "$deploy_user" > "$sudoers_file"
    visudo -cf "$sudoers_file"
    install -m 440 "$sudoers_file" /etc/sudoers.d/campushub-deploy
    rm -f "$sudoers_file"
fi
if [[ ! -f /etc/campushub/backup.key ]]; then
    age-keygen -o /etc/campushub/backup.key 2>/dev/null
    chmod 600 /etc/campushub/backup.key
fi
age-keygen -y /etc/campushub/backup.key > /etc/campushub/backup-recipient.txt
# First obtain a certificate with an HTTP-only vhost; no placeholder TLS key.
python3 - "$domain" <<'PY'
from pathlib import Path
import sys
domain=sys.argv[1]
Path('/etc/nginx/sites-available/campushub').write_text('server { listen 80; server_name '+domain+'; root /var/www/letsencrypt; location / { return 503; } location ^~ /.well-known/acme-challenge/ { try_files $uri =404; } }\n')
PY
ln -sfn /etc/nginx/sites-available/campushub /etc/nginx/sites-enabled/campushub
nginx -t
if systemctl is-active --quiet nginx; then systemctl reload nginx; else systemctl start nginx; fi
certbot certonly --non-interactive --agree-tos --webroot -w /var/www/letsencrypt -d "$domain" -m "$email"
python3 - "$SOURCE" "$domain" <<'PY'
from pathlib import Path
import sys
template=Path(sys.argv[1], 'infrastructure/digitalocean/nginx.conf.template').read_text()
Path('/etc/nginx/sites-available/campushub').write_text(template.replace('__DOMAIN__', sys.argv[2]))
PY
install -d /etc/letsencrypt/renewal-hooks/deploy
printf '#!/bin/sh\nnginx -t && systemctl reload nginx\n' > /etc/letsencrypt/renewal-hooks/deploy/campushub-nginx
chmod 755 /etc/letsencrypt/renewal-hooks/deploy/campushub-nginx
nginx -t
if systemctl is-active --quiet nginx; then systemctl reload nginx; else systemctl start nginx; fi
systemctl daemon-reload
systemctl enable campushub
systemctl enable --now certbot.timer
echo 'Host configured. Run the first release, then bootstrap your institution and enable the backup timer.'
echo 'Copy /etc/campushub/backup.key to private off-machine storage before relying on backups.'

