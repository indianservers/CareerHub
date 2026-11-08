"""Generate private native-Droplet settings. Does not contact the server."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import secrets

ROLES = {
    'DATABASE_URL': ('runtime', 'campus_runtime'),
    'AUTH_DATABASE_URL': ('auth', 'campus_auth'),
    'STUDENT_DATABASE_URL': ('student_read', 'campus_student_read'),
    'STUDENT_WRITE_DATABASE_URL': ('student_write', 'campus_student_write'),
    'WORKER_DATABASE_URL': ('worker', 'campus_worker'),
    'MIGRATION_DATABASE_URL': ('migration', 'campus_migration'),
}


def generate(directory, domain, email):
    domain = domain.lower()
    directory = Path(directory).resolve()
    workspace = Path(__file__).resolve().parents[1]
    if directory.is_relative_to(workspace):
        raise ValueError('Keep deployment secrets outside the repository')
    if not re.fullmatch(r'(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}', domain):
        raise ValueError('Supply a domain without a scheme, port or path')
    if not re.fullmatch(r'[A-Za-z0-9._+%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}', email):
        raise ValueError('Supply the certificate contact email')
    directory.mkdir(parents=True, exist_ok=True, mode=0o750)
    if any(directory.iterdir()):
        raise ValueError('Existing configuration is never overwritten or rotated')
    os.chmod(directory, 0o750)
    passwords = {key: secrets.token_urlsafe(48) for key, _ in ROLES.values()}
    admin_password = secrets.token_urlsafe(48)
    runtime = {
        'ENVIRONMENT': 'production', 'JWT_SECRET': secrets.token_urlsafe(64),
        'MFA_ENCRYPTION_KEY': base64.urlsafe_b64encode(os.urandom(32)).decode(),
        'REQUIRE_STAFF_MFA': 'false', 'COOKIE_SECURE': 'true',
        'CORS_ORIGINS': "'" + json.dumps(['https://' + domain]) + "'",
        'ALLOWED_HOSTS': "'" + json.dumps([domain]) + "'",
        'SSL_CERT_FILE': '/etc/campushub/ca-bundle.pem',
        'DATABASE_POOL_SIZE': '1', 'DATABASE_MAX_OVERFLOW': '0', 'DATABASE_POOL_TIMEOUT': '10',
        'STORAGE_PATH': '/var/lib/campushub/documents',
        'RESET_OUTBOX': '/var/lib/campushub/reset-outbox',
        'GOOGLE_DRIVE_CREDENTIALS_PATH': '/var/lib/campushub/drive-private',
        'CALENDAR_CREDENTIALS_PATH': '/var/lib/campushub/calendar-private',
        'EXTERNAL_DELIVERY_ENABLED': 'false', 'RECOVERY_EMAIL_ENABLED': 'false',
    }
    for variable, (key, username) in ROLES.items():
        runtime[variable] = f'postgresql+asyncpg://{username}:{passwords[key]}@127.0.0.1:55434/placement'
    admin_url = f'postgresql+asyncpg://campus_admin:{admin_password}@127.0.0.1:55434/placement'

    def write(name, content, mode):
        with (directory / name).open('x', encoding='utf-8', newline='\n') as handle:
            handle.write(content)
        os.chmod(directory / name, mode)

    write('runtime.env', ''.join(f'{key}={value}\n' for key, value in runtime.items()), 0o640)
    write('maintenance.env', f'DATABASE_ADMIN_URL={admin_url}\n', 0o600)
    write('db-roles.json', json.dumps(passwords, indent=2) + '\n', 0o600)
    write('deployment.json', json.dumps({'domain': domain.lower(), 'email': email, 'postgres_version': 16}, indent=2) + '\n', 0o644)
    return directory


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory', type=Path, default=Path('/etc/campushub'))
    parser.add_argument('--domain', required=True)
    parser.add_argument('--email', required=True)
    args = parser.parse_args()
    generate(args.directory, args.domain, args.email)
    print('Private configuration generated. No secrets were printed.')

