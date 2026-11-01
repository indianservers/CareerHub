"""Run selection/CRM regressions in a unique, disposable PostgreSQL database."""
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
    if url.host not in {'localhost', '127.0.0.1'}:
        raise RuntimeError('Workflow tests require local PostgreSQL')
    name = 'placement_test_workflows_' + secrets.token_hex(5)
    connection = await asyncpg.connect(user=url.username, password=url.password,
        database='postgres', host=url.host, port=url.port)
    await connection.execute('CREATE DATABASE "' + name + '"')
    try:
        test_url = url.set(database=name).render_as_string(hide_password=False)
        env = {**os.environ, 'DATABASE_URL': test_url, 'TEST_DATABASE_URL': test_url}
        targets = sys.argv[1:] or [
            'backend/tests/test_student_directory.py',
            'backend/tests/test_selection_2a.py',
            'backend/tests/test_operations.py',
            'backend/tests/test_operations_1b.py',
            'backend/tests/test_crm_workspaces.py',
            'backend/tests/test_outreach.py',
            'backend/tests/test_phase2.py',
        ]
        result = await asyncio.to_thread(subprocess.run,
            [sys.executable, '-m', 'pytest', '-q', *targets], env=env, check=False)
        return result.returncode
    finally:
        await connection.execute('DROP DATABASE "' + name + '"')
        await connection.close()

if __name__ == '__main__':
    raise SystemExit(asyncio.run(run()))
