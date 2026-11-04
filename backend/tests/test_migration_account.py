"""Maintenance credentials must remain usable after least-privilege provisioning."""
import os
import secrets
from pathlib import Path
from uuid import uuid4
import asyncpg
import pytest
from sqlalchemy.engine import make_url
from backend.app.database_roles import provision, ROLES


@pytest.mark.asyncio
async def test_provisioned_migration_account_can_bootstrap_and_update_data(client):
    url = make_url(os.environ.get('TEST_DATABASE_URL', 'sqlite+aiosqlite:///:memory:'))
    if url.get_backend_name() != 'postgresql':
        pytest.skip('Requires the isolated PostgreSQL security runner')
    admin = await asyncpg.connect(user=url.username, password=url.password, host=url.host, port=url.port, database=url.database)
    try:
        directory = Path(await admin.fetchval('SHOW data_directory')).resolve()
        runtime = (Path(__file__).resolve().parents[2] / '.runtime').resolve()
        if not directory.is_relative_to(runtime) or not directory.parent.name.startswith('security-validation-'):
            pytest.skip('Never change cluster-wide roles on a shared test server')
        passwords = {key: secrets.token_urlsafe(48) for key in ROLES}
        await provision(admin, passwords)
        migration = await asyncpg.connect(user=ROLES['migration'], password=passwords['migration'], host=url.host, port=url.port, database=url.database)
        try:
            assert await migration.fetchval('SELECT count(*) FROM users') > 0
            assert not await migration.fetchval('SELECT rolsuper FROM pg_roles WHERE rolname=current_user')
            async with migration.transaction():
                await migration.execute("INSERT INTO permissions(id,name,created_at,updated_at) VALUES($1,'synthetic.migration.bootstrap',now(),now())", uuid4())
                await migration.execute("UPDATE permissions SET name='synthetic.migration.updated' WHERE name='synthetic.migration.bootstrap'")
                assert await migration.fetchval("SELECT count(*) FROM permissions WHERE name='synthetic.migration.updated'") == 1
                await migration.execute("DELETE FROM permissions WHERE name='synthetic.migration.updated'")
        finally:
            await migration.close()
    finally:
        await admin.close()
