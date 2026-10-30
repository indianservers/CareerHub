"""Verify all migrations from an empty temporary PostgreSQL database."""
import asyncio
import os
import secrets
import subprocess
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.core import settings, Base
from backend.app import models
from alembic.config import Config
from alembic.script import ScriptDirectory


async def run():
    url = make_url(settings().database_url)
    if url.host not in {'localhost', '127.0.0.1'}:
        raise RuntimeError('Migration smoke test is restricted to local PostgreSQL')
    name = 'placement_migration_' + secrets.token_hex(4)
    connection = await asyncpg.connect(user=url.username, password=url.password, database='postgres', host=url.host, port=url.port)
    await connection.execute('CREATE DATABASE "' + name + '"')
    try:
        env = {**os.environ, 'DATABASE_URL': url.set(database=name).render_as_string(hide_password=False)}
        result = await asyncio.to_thread(subprocess.run, [sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', 'upgrade', 'head'], env=env, check=True)
        check = await asyncpg.connect(user=url.username, password=url.password, database=name, host=url.host, port=url.port)
        version = await check.fetchval('SELECT version_num FROM alembic_version')
        tables = await check.fetchval("SELECT count(*) FROM information_schema.tables WHERE table_schema='public'")
        await check.close()
        print(f'Observed fresh schema: revision {version}, {tables} tables.')
        expected_head=ScriptDirectory.from_config(Config('backend/alembic.ini')).get_current_head()
        assert version == expected_head and tables >= len(Base.metadata.tables)+1
        print(f'Fresh migration chain passed: revision {version}, {tables} tables.')
    finally:
        await connection.execute('DROP DATABASE "' + name + '"')
        await connection.close()


asyncio.run(run())
