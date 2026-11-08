#!/usr/bin/env bash
# Verifies a backup in an isolated temporary database; never replaces placement.
set -Eeuo pipefail
[[ $(id -u) == 0 && $# == 2 ]] || { echo 'Usage: sudo bash verify-restore.sh DATABASE.dump.age PRIVATE_AGE_IDENTITY'; exit 1; }
name="campus_restore_$(date -u +%Y%m%d%H%M%S)_$RANDOM"
[[ "$name" =~ ^campus_restore_[0-9_]+$ ]] || exit 1
pg=(runuser -u postgres --)
pg_bin=/usr/lib/postgresql/16/bin
"${pg[@]}" "$pg_bin/createdb" -h /var/run/postgresql -p 55434 "$name"
cleanup() { "${pg[@]}" "$pg_bin/dropdb" -h /var/run/postgresql -p 55434 --if-exists "$name"; }
trap cleanup EXIT
age -d -i "$2" "$1" | "${pg[@]}" "$pg_bin/pg_restore" -h /var/run/postgresql -p 55434 --exit-on-error --no-owner --no-acl -d "$name"
"${pg[@]}" "$pg_bin/psql" -X -h /var/run/postgresql -p 55434 -d "$name" -v ON_ERROR_STOP=1 \
    -c 'SELECT version_num FROM alembic_version' \
    -c 'SELECT count(*) AS institutions FROM institutions' \
    -c 'SELECT count(*) AS users FROM users' \
    -c 'SELECT count(*) AS students FROM students'
echo 'Isolated database restore passed. Check decrypted document archives separately.'
