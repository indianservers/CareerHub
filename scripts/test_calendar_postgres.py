"""Run calendar regressions in a unique disposable local PostgreSQL database."""
import asyncio
import os
from pathlib import Path
import secrets
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.core import settings


async def run():
    url = make_url(settings().database_url)
    if url.host not in {'localhost','127.0.0.1'}:
        raise RuntimeError('Calendar regression runner requires local PostgreSQL')
    name = 'placement_test_calendar_' + secrets.token_hex(5)
    connection = await asyncpg.connect(user=url.username,password=url.password,database='postgres',host=url.host,port=url.port)
    await connection.execute('CREATE DATABASE "' + name + '"')
    try:
        test_url = url.set(database=name).render_as_string(hide_password=False)
        env = {**os.environ,'DATABASE_URL':test_url,'TEST_DATABASE_URL':test_url}
        command = [sys.executable,'-m','alembic','-c','backend/alembic.ini','upgrade','head']
        migration = await asyncio.to_thread(subprocess.run, command, env=env, check=False)
        if migration.returncode:
            return migration.returncode
        result = await asyncio.to_thread(subprocess.run,[sys.executable,'-m','pytest','-q',
            'backend/tests/test_calendar_workspace.py','backend/tests/test_phase2.py',
            'backend/tests/test_operations_1b.py'], env=env, check=False)
        return result.returncode
    finally:
        await connection.execute('DROP DATABASE "' + name + '"')
        await connection.close()


if __name__ == '__main__':
    raise SystemExit(asyncio.run(run()))
