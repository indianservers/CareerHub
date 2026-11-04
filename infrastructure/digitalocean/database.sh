#!/usr/bin/env bash
# Configure ONLY the dedicated 16/campushub PostgreSQL cluster.
set -Eeuo pipefail
[[ $(id -u) == 0 ]] || exit 1
SOURCE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
if ! pg_lsclusters --no-header | awk '$1 == "16" && $2 == "campushub" {found=1} END {exit !found}'; then
    if ss -ltnH 'sport = :55434' | grep -q .; then echo 'Port 55434 is already in use'; exit 1; fi
    pg_createcluster 16 campushub --port 55434 --start-conf auto
fi
cluster=/etc/postgresql/16/campushub
if [[ ! -f "$cluster/server.crt" ]]; then
    umask 077
    openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
        -keyout "$cluster/server.key" -out "$cluster/server.crt" \
        -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' \
        -addext 'basicConstraints=critical,CA:TRUE' >/dev/null 2>&1
fi
chown postgres:postgres "$cluster/server.key" "$cluster/server.crt"
chmod 600 "$cluster/server.key"
chmod 644 "$cluster/server.crt"
cat /etc/ssl/certs/ca-certificates.crt "$cluster/server.crt" > /etc/campushub/ca-bundle.pem
chmod 644 /etc/campushub/ca-bundle.pem
install -m 644 "$SOURCE/infrastructure/digitalocean/postgresql.conf" "$cluster/conf.d/campushub.conf"
install -m 640 -o postgres -g postgres "$SOURCE/infrastructure/digitalocean/pg_hba.conf" "$cluster/pg_hba.conf"
systemctl restart postgresql@16-campushub
