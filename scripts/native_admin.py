"""Root-only native deployment maintenance; credentials never enter HTTP startup."""
import argparse
import asyncio
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))


def run_private(command, **kwargs):
    result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, **kwargs)
    if result.returncode:
        raise RuntimeError('Maintenance command failed; inspect privately as administrator. Credentials were not printed.')
    return result.stdout.strip()


def load_environment(directory):
    from dotenv import dotenv_values
    for filename in ['runtime.env', 'maintenance.env']:
        values = dotenv_values(directory / filename, interpolate=False)
        if any(value is None for value in values.values()):
            raise ValueError('Invalid private environment file')
        os.environ.update(values)


def initialize_database():
    from sqlalchemy.engine import make_url
    url = make_url(os.environ['DATABASE_ADMIN_URL'])
    if (url.username, url.host, url.port, url.database) != ('campus_admin', '127.0.0.1', 55434, 'placement'):
        raise ValueError('Refusing administrator initialization outside the dedicated app database')
    if not re.fullmatch(r'[A-Za-z0-9_-]{32,}', url.password or ''):
        raise ValueError('Use the generated administrator password')
    base = ['runuser', '-u', 'postgres', '--', 'psql', '-X', '-h', '/var/run/postgresql', '-p', '55434', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At']
    exists = run_private(base, input="SELECT count(*) FROM pg_roles WHERE rolname='campus_admin';")
    if exists == '0':
        run_private(base, input=f"CREATE ROLE campus_admin LOGIN SUPERUSER PASSWORD '{url.password}';")
    exists = run_private(base, input="SELECT count(*) FROM pg_database WHERE datname='placement';")
    if exists == '0':
        run_private(base, input='CREATE DATABASE placement OWNER campus_admin;')


def apply_release_settings(directory):
    """Apply explicitly declared, allowlisted non-secret deployment settings."""
    manifest = ROOT / 'release.json'
    if not manifest.is_file():
        return
    release = json.loads(manifest.read_text())
    overrides = release.get('runtime_settings', {})
    if not isinstance(overrides, dict) or set(overrides) - {'REQUIRE_STAFF_MFA'}:
        raise ValueError('Unsupported release runtime setting')
    if any(type(value) is not bool for value in overrides.values()):
        raise ValueError('Release authentication policy must be boolean')
    if not overrides:
        return
    from dotenv import dotenv_values, set_key
    target = directory / 'runtime.env'
    current = dotenv_values(target, interpolate=False)
    changes = {key: str(value).lower() for key, value in overrides.items()
               if current.get(key) != str(value).lower()}
    if not changes:
        return
    original = target.stat()
    backup = directory / 'runtime.env.before-auth-policy'
    if not backup.exists():
        shutil.copy2(target, backup)
        backup.chmod(0o600)
    try:
        for key, value in changes.items():
            set_key(str(target), key, value, quote_mode='always')
    finally:
        target.chmod(original.st_mode & 0o777)
        if os.name == 'posix':
            os.chown(target, original.st_uid, original.st_gid)


def sync_browser_policy(target=Path('/etc/nginx/sites-available/campushub')):
    """Apply the release's CSP to this app's vhost, preserving TLS/proxy settings."""
    template = (ROOT / 'infrastructure/digitalocean/nginx.conf.template').read_text()
    pattern = r'^    add_header Content-Security-Policy .*?;$'
    expected = re.findall(pattern, template, re.M)
    original = target.read_text()
    if len(expected) != 1 or len(re.findall(pattern, original, re.M)) != 1:
        raise ValueError('Expected exactly one CampusHub browser policy')
    updated = re.sub(pattern, lambda _: expected[0], original, flags=re.M)
    # Replace only this application's static location, retaining API/TLS settings.
    static_pattern = r'^    location / \{\s*(?:#.*\n\s*|gzip(?:_\w+)? [^;]+;\s*)*try_files \$uri \$uri/ /index\.html;\s*\}'
    static_blocks = re.findall(static_pattern, template, re.M)
    if len(static_blocks) != 1:
        raise ValueError('Expected one application static location in template')
    updated = re.sub(static_pattern, lambda _: static_blocks[0], updated, flags=re.M)
    if original == updated:
        return
    backup = target.with_suffix('.conf.before-auth')
    backup.write_text(original)
    target.write_text(updated)
    try:
        run_private(['nginx', '-t'])
        run_private(['systemctl', 'reload', 'nginx'])
    except Exception:
        target.write_text(original)
        run_private(['nginx', '-t'])
        run_private(['systemctl', 'reload', 'nginx'])
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['init-db', 'migrate', 'bootstrap', 'grant-platform-admin', 'verify-roles', 'health'])
    parser.add_argument('--email')
    parser.add_argument('--config-dir', type=Path, default=Path('/etc/campushub'))
    args = parser.parse_args()
    if os.name == 'posix' and os.geteuid() != 0:
        raise ValueError('Run maintenance as root')
    if args.action == 'verify-roles':
        apply_release_settings(args.config_dir)
    load_environment(args.config_dir)
    if args.action == 'init-db':
        initialize_database()
    elif args.action == 'migrate':
        env = {**os.environ, 'MIGRATION_DATABASE_URL': os.environ['DATABASE_ADMIN_URL']}
        run_private([sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', 'upgrade', 'head'], env=env)
        run_private([sys.executable, 'scripts/provision_database_roles.py', '--password-file', str(args.config_dir / 'db-roles.json')], env=env)
    elif args.action == 'bootstrap':
        # Existing script prompts privately; never accept password CLI arguments.
        subprocess.run([sys.executable, 'scripts/bootstrap.py'], cwd=ROOT, check=True)
    elif args.action == 'grant-platform-admin':
        if not args.email:
            raise ValueError('An explicit trusted account email is required')
        run_private([sys.executable, 'scripts/grant_platform_admin.py', '--email', args.email])
    elif args.action == 'verify-roles':
        from backend.app.database_security import verify_deployment_roles
        asyncio.run(verify_deployment_roles())
        sync_browser_policy()
        # The dedicated app domain has its own vhost after domain activation.
        app_vhost = Path('/etc/nginx/sites-available/tpodesk.app')
        if app_vhost.is_file():
            sync_browser_policy(app_vhost)
    else:
        domain = json.loads((args.config_dir / 'deployment.json').read_text())['domain']
        request = urllib.request.Request('http://127.0.0.1:8018/api/health', headers={'Host': domain})
        with urllib.request.urlopen(request, timeout=8) as response:
            if json.load(response).get('status') != 'ok':
                raise RuntimeError('Health check failed')
    print(args.action + ' completed.')


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        # Database errors can contain credentials; keep stdout/journal inert.
        print('Native maintenance failed (' + type(error).__name__ + '). No secret values were printed.', file=sys.stderr)
        raise SystemExit(1) from None

