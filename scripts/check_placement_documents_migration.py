"""Check upgrade of a previous storage schema without touching live data."""
import asyncio
import os
from pathlib import Path
import secrets
import subprocess
import sys
import uuid
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.core import settings


async def run():
    url = make_url(settings().database_url)
    if url.host not in {'localhost', '127.0.0.1'}:
        raise RuntimeError('Migration verification requires local PostgreSQL')
    name = 'placement_test_documents_' + secrets.token_hex(5)
    admin = await asyncpg.connect(user=url.username, password=url.password, host=url.host, port=url.port, database='postgres')
    await admin.execute('CREATE DATABASE "' + name + '"')
    env = {**os.environ, 'DATABASE_URL': url.set(database=name).render_as_string(hide_password=False)}
    try:
        def migrate(target):
            subprocess.run([sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', 'upgrade', target], env=env, check=True)
        await asyncio.to_thread(migrate, '0036_cloud_storage')
        connection = await asyncpg.connect(user=url.username, password=url.password, host=url.host, port=url.port, database=name)
        try:
            # 0036 creates ORM tables on fresh installs. Remove the new fields
            # to reproduce the actual already-installed pre-feature schema.
            for column in ('operation_key','document_category','student_id','company_id','offer_id','placement_drive_id'):
                await connection.execute('ALTER TABLE stored_files DROP COLUMN IF EXISTS ' + column)
            for column in ('filename','mime_type'):
                await connection.execute('ALTER TABLE document_versions DROP COLUMN IF EXISTS ' + column)
            institution, file_id = uuid.uuid4(), uuid.uuid4()
            await connection.execute("INSERT INTO institutions(id,name,code,config,editable_fields,created_at,updated_at) VALUES($1,'Migration fixture','DOC-MIG','{}','[]',now(),now())", institution)
            await connection.execute("""INSERT INTO stored_files(id,institution_id,provider,cloud_file_id,original_filename,mime_type,size_bytes,checksum,module,record_type,status,deletion_state,attempts,legacy_subdirectory,created_at,updated_at)
                VALUES($1,$2,'google_drive','must-remain','legacy.pdf','application/pdf',123,'legacy-checksum','documents','student','ready','active',1,'',now(),now())""", file_id, institution)
            await asyncio.to_thread(migrate, 'head')
            row = await connection.fetchrow('SELECT * FROM stored_files WHERE id=$1', file_id)
            assert row['cloud_file_id'] == 'must-remain' and row['original_filename'] == 'legacy.pdf' and row['status'] == 'ready'
            assert row['operation_key'] is None and row['student_id'] is None
            assert await connection.fetchval('SELECT version_num FROM alembic_version') == '0037_placement_documents'
            print('Previous storage schema upgraded; existing file identity, metadata and state preserved.')
        finally:
            await connection.close()
    finally:
        await admin.execute('DROP DATABASE "' + name + '"')
        await admin.close()

if __name__ == '__main__':
    asyncio.run(run())
