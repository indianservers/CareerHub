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
        # Verify the migrated SQL boundary, not just ORM-created test tables.
        from uuid import uuid4
        campus_a, campus_b, department, student = [uuid4() for _ in range(4)]
        for key, code in [(campus_a, 'MIG-A'), (campus_b, 'MIG-B')]:
            await check.execute("INSERT INTO institutions(id,name,code,config,editable_fields,created_at,updated_at) VALUES($1,$2,$2,'{}','[]',now(),now())", key, code)
        assert await check.fetchval('SELECT status FROM institutions WHERE id=$1',campus_a)=='active'
        await check.execute("INSERT INTO departments(id,institution_id,name,code,created_at,updated_at) VALUES($1,$2,'Department','D',now(),now())",department,campus_b)
        insert="INSERT INTO students(id,institution_id,department_id,full_name,roll_number,registration_number,status,identity,created_at,updated_at) VALUES($1,$2,$3,'Migration Student','M1','MR1','active','{}',now(),now())"
        try:
            await check.execute(insert,student,campus_a,department)
        except asyncpg.CheckViolationError:pass
        else:raise AssertionError('Cross-college SQL relationship was accepted')
        await check.execute(insert,student,campus_b,department)
        try:
            await check.execute('UPDATE students SET institution_id=$1 WHERE id=$2',campus_a,student)
        except asyncpg.CheckViolationError:pass
        else:raise AssertionError('SQL tenant ownership was mutable')
        try:
            await check.execute("INSERT INTO institutions(id,name,code,config,editable_fields,created_at,updated_at) VALUES($1,'Duplicate','mig-a','{}','[]',now(),now())",uuid4())
        except asyncpg.UniqueViolationError:pass
        else:raise AssertionError('College codes were case sensitive')
        print('Migrated SQL guards passed: cross-college references, immutable ownership, normalized college codes.')
        await check.close()
        print(f'Observed fresh schema: revision {version}, {tables} tables.')
        expected_head=ScriptDirectory.from_config(Config('backend/alembic.ini')).get_current_head()
        assert version == expected_head and tables >= len(Base.metadata.tables)+1
        print(f'Fresh migration chain passed: revision {version}, {tables} tables.')
    finally:
        await connection.execute('DROP DATABASE "' + name + '"')
        await connection.close()


asyncio.run(run())
