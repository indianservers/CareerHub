"""Back up and activate enrollment on a development-only, loopback database.

Never runs against production or shared service-role deployments. Creates a
dedicated platform operator and writes its generated password only to .runtime.
"""
import asyncio
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from sqlalchemy import select
from sqlalchemy.engine import make_url
from backend.app.core import Session, settings
from backend.app.models import Institution, User
from backend.app.security import hasher
from scripts.grant_platform_admin import run as grant


async def operator():
    email = 'platform-admin@campus.local'
    password = None
    async with Session() as session:
        institution = await session.scalar(select(Institution).where(Institution.code == 'CAMPUSHUB-PLATFORM'))
        if not institution:
            institution = Institution(name='CampusHub Platform Operations', code='CAMPUSHUB-PLATFORM', config={'public_signup': False})
            session.add(institution)
            await session.flush()
        user = await session.scalar(select(User).where(User.email == email))
        if user and user.institution_id != institution.id:
            raise RuntimeError('Reserved local operator email is already used by another institution')
        if not user:
            password = 'Platform-' + secrets.token_urlsafe(32) + 'A1'
            user = User(institution_id=institution.id, email=email, name='Local Platform Administrator', password_hash=hasher.hash(password))
            session.add(user)
        await session.commit()
    await grant(email)
    access = ROOT / '.runtime' / 'multitenant-platform-access.json'
    if password:
        access.write_text(json.dumps({'email': email, 'password': password, 'login': 'http://localhost:5188', 'scope': 'Local development platform operator only'}, indent=2), encoding='utf-8')
    print('Local operator credentials: .runtime/multitenant-platform-access.json')


def main():
    config = settings()
    url = make_url(config.database_url)
    if config.environment != 'development' or url.get_backend_name() != 'postgresql' or url.host not in {'127.0.0.1', 'localhost'} or config.auth_database_url:
        raise SystemExit('Only the local development PostgreSQL installation can use this helper')
    pg_bin = Path(os.environ.get('PG_BIN', r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
    folder = ROOT / '.runtime' / 'backups'
    folder.mkdir(parents=True, exist_ok=True)
    backup = folder / ('before-multi-tenant-' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ') + '.dump')
    environment = {**os.environ, 'PGPASSWORD': url.password or ''}
    subprocess.run([str(pg_bin / 'pg_dump.exe'), '-h', url.host, '-p', str(url.port or 5432), '-U', url.username,
                    '-d', url.database, '-Fc', '-f', str(backup)], env=environment, check=True,
                   creationflags=subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0)
    print('Pre-upgrade database backup: ' + str(backup))
    subprocess.run([sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', 'upgrade', 'head'], cwd=ROOT, check=True)
    asyncio.run(operator())
    path = ROOT / '.env'
    content = path.read_text(encoding='utf-8')
    if re.search(r'^ONBOARDING_ENABLED=', content, flags=re.M):
        content = re.sub(r'^ONBOARDING_ENABLED=.*$', 'ONBOARDING_ENABLED=true', content, flags=re.M)
    else:
        content += '\nONBOARDING_ENABLED=true\n'
    path.write_text(content, encoding='utf-8')
    print('Local enrollment enabled. Restart the local API to load the new settings.')


if __name__ == '__main__':
    main()
