#!/usr/bin/env bash
# Integration on a fresh GitHub-hosted Ubuntu VM; never use on a real Droplet.
set -Eeuo pipefail
[[ ${NATIVE_SMOKE_DISPOSABLE:-} == true && ${GITHUB_ACTIONS:-} == true && $(id -u) == 0 ]] || exit 1
[[ ! -e /etc/campushub && ! -e /opt/campushub/current ]] || exit 1
SOURCE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
apt-get update -qq
apt-get install -y python3.12-venv postgresql-16 nginx age
useradd --system --home-dir /var/lib/campushub --shell /usr/sbin/nologin campushub
install -d -m 755 /opt/campushub /opt/campushub/releases
install -d -m 751 -o campushub -g campushub /var/lib/campushub
python3 "$SOURCE/scripts/native_config.py" --domain ci.example.org --email ci@example.org
chown root:campushub /etc/campushub /etc/campushub/runtime.env
bash "$SOURCE/infrastructure/digitalocean/database.sh"
release=/opt/campushub/releases/ci
mkdir "$release"
cp -R "$SOURCE/backend" "$SOURCE/scripts" "$SOURCE/infrastructure" "$SOURCE/wheelhouse" "$SOURCE/web" "$release/"
chmod -R a+rX "$release"
python3.12 -m venv "$release/.venv"
"$release/.venv/bin/pip" install --no-cache-dir --no-index --find-links "$release/wheelhouse" -r "$release/backend/requirements.lock.txt" >/dev/null
admin=("$release/.venv/bin/python" "$release/scripts/native_admin.py")
"${admin[@]}" init-db
"${admin[@]}" migrate
"${admin[@]}" migrate
# Role verification also synchronizes the browser policy, so its real vhost
# and TLS files must exist before running that maintenance command.
install -d /etc/letsencrypt/live/ci.example.org /var/www/letsencrypt
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=ci.example.org' -addext 'subjectAltName=DNS:ci.example.org' \
    -keyout /etc/letsencrypt/live/ci.example.org/privkey.pem -out /etc/letsencrypt/live/ci.example.org/fullchain.pem >/dev/null 2>&1
sed 's/__DOMAIN__/ci.example.org/g' "$SOURCE/infrastructure/digitalocean/nginx.conf.template" > /etc/nginx/sites-available/campushub
ln -s /etc/nginx/sites-available/campushub /etc/nginx/sites-enabled/campushub
"${admin[@]}" verify-roles
export BOOTSTRAP_NONINTERACTIVE=true BOOTSTRAP_EMAIL=ci@example.org BOOTSTRAP_INSTITUTION=CI BOOTSTRAP_CODE=CI
: "${BOOTSTRAP_PASSWORD:?Synthetic CI password is required}"
"${admin[@]}" bootstrap
ln -s "$release" /opt/campushub/current
printf 'synthetic-ci\n' > /opt/campushub/current-release
install -m 644 "$release/infrastructure/digitalocean/campushub.service" /etc/systemd/system/campushub.service
systemctl daemon-reload
systemctl start campushub
for _attempt in {1..30}; do
    if "${admin[@]}" health >/dev/null 2>&1; then break; fi
    sleep 2
done
"${admin[@]}" health
"$release/.venv/bin/python" "$release/scripts/native_smoke.py"
# Validate the configured Nginx TLS vhost and exercise it against the service.
nginx -t
systemctl restart nginx
curl --fail --silent --noproxy '*' --resolve ci.example.org:443:127.0.0.1 --cacert /etc/letsencrypt/live/ci.example.org/fullchain.pem https://ci.example.org/api/health
curl --fail --silent --noproxy '*' --resolve ci.example.org:443:127.0.0.1 --cacert /etc/letsencrypt/live/ci.example.org/fullchain.pem https://ci.example.org/students >/tmp/campus-ci-deep-link.html
cmp "$release/web/index.html" /tmp/campus-ci-deep-link.html
age-keygen -o /etc/campushub/backup.key 2>/dev/null
age-keygen -y /etc/campushub/backup.key > /etc/campushub/backup-recipient.txt
bash "$SOURCE/infrastructure/digitalocean/backup.sh"
dump=$(find /var/backups/campushub -name database.dump.age -type f | head -n 1)
bash "$SOURCE/infrastructure/digitalocean/verify-restore.sh" "$dump" /etc/campushub/backup.key
"${admin[@]}" health
echo 'Native systemd, PostgreSQL TLS/roles/migrations, Nginx TLS/deep links, MFA and backup/restore integration passed.'
