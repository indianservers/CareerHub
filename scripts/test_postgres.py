"""Run migrations and API tests in a dedicated disposable PostgreSQL database."""
import asyncio
import os
import subprocess
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.core import settings


async def prepare():
    url = make_url(settings().database_url)
    connection = await asyncpg.connect(user=url.username, password=url.password, database='postgres', host=url.host, port=url.port)
    if not await connection.fetchval("SELECT 1 FROM pg_database WHERE datname='placement_test'"):
        await connection.execute('CREATE DATABASE placement_test')
    await connection.close()
    test_connection = await asyncpg.connect(user=url.username, password=url.password, database='placement_test', host=url.host, port=url.port)
    assert await test_connection.fetchval('SELECT current_database()') == 'placement_test'
    await test_connection.execute('DROP SCHEMA public CASCADE')
    await test_connection.execute('CREATE SCHEMA public')
    await test_connection.close()
    return url.set(database='placement_test').render_as_string(hide_password=False)


url = asyncio.run(prepare())
env = {**os.environ, 'DATABASE_URL': url, 'TEST_DATABASE_URL': url}
subprocess.run([sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', 'upgrade', 'head'], env=env, check=True)
result = subprocess.run([sys.executable, '-m', 'pytest', '-q'], env=env)
raise SystemExit(result.returncode)
