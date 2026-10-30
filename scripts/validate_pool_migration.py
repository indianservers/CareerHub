"""Exercise pool integrity triggers and rollback on a new local database."""
import asyncio
import os
import secrets
import subprocess
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy import text, select, func
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.exc import IntegrityError
from backend.app.core import settings
from backend.app.models import Institution, Company, now, Student
from backend.app.operations.models import Drive
from backend.app.pool.models import PoolDrive, College, ExternalCandidate, PoolApplication


async def run():
    url = make_url(settings().database_url)
    if url.host not in {'127.0.0.1', 'localhost'}:
        raise RuntimeError('Local disposable databases only')
    database = 'placement_pool_validation_' + secrets.token_hex(5)
    admin = await asyncpg.connect(user=url.username, password=url.password, host=url.host, port=url.port, database='postgres')
    await admin.execute('CREATE DATABASE "' + database + '"')
    test_url = url.set(database=database).render_as_string(hide_password=False)
    env = {**os.environ, 'DATABASE_URL': test_url, 'ENVIRONMENT': 'test',
           **{key: test_url for key in ['AUTH_DATABASE_URL', 'STUDENT_DATABASE_URL',
              'STUDENT_WRITE_DATABASE_URL', 'WORKER_DATABASE_URL', 'MIGRATION_DATABASE_URL']}}
    async def migrate(*arguments):
        await asyncio.to_thread(subprocess.run, [sys.executable, '-m', 'alembic', '-c', 'backend/alembic.ini', *arguments], env=env, check=True)
    engine = create_async_engine(test_url)
    try:
        await migrate('upgrade', 'head')
        factory = async_sessionmaker(engine, expire_on_commit=False)
        async with factory() as session:
            institution = Institution(name='Pool validation', code=database)
            session.add(institution)
            await session.flush()
            company = Company(institution_id=institution.id, name='Validation employer', normalized_name='validationemployer', record_version=1)
            college = College(institution_id=institution.id, name='Visiting college', code='VISIT')
            session.add_all([company, college])
            await session.flush()
            drive = Drive(institution_id=institution.id, company_id=company.id, title='Validation drive')
            person = ExternalCandidate(institution_id=institution.id, full_name='Validation candidate', email='validation@example.com', college_id=college.id)
            session.add_all([drive, person])
            await session.flush()
            pool = PoolDrive(institution_id=institution.id, drive_id=drive.id, code='CHECK', job_title='Engineer', stages=['eligible', 'shortlisted', 'joined'], registration_token=secrets.token_urlsafe(32))
            session.add(pool)
            await session.flush()
            application = PoolApplication(institution_id=institution.id, drive_id=pool.id, external_id=person.id, eligibility={'outcome': 'eligible'})
            session.add(application)
            await session.commit()
            identity = application.id
            try:
                import uuid
                await session.execute(text("""INSERT INTO pool_drive_applications
                    (id,institution_id,drive_id,external_id,stage,eligibility,record_version,created_at,updated_at)
                    SELECT :new_id,institution_id,drive_id,external_id,'joined',eligibility,1,now(),now()
                    FROM pool_drive_applications WHERE id=:id"""), {'new_id': str(uuid.uuid4()), 'id': identity})
                await session.commit()
                raise RuntimeError('Database permitted a forged initial stage')
            except IntegrityError as error:
                assert error.orig.sqlstate == '23514'
                await session.rollback()
            try:
                await session.execute(text("UPDATE pool_drive_applications SET stage='joined' WHERE id=:id"), {'id': identity})
                await session.commit()
                raise RuntimeError('Database permitted a stage skip')
            except IntegrityError:
                await session.rollback()
            for stage in ['eligible', 'shortlisted', 'joined']:
                await session.execute(text('UPDATE pool_drive_applications SET stage=:stage WHERE id=:id'), {'stage': stage, 'id': identity})
                await session.commit()
            assert await session.scalar(select(func.count()).select_from(Student)) == 0
        await engine.dispose()
        await migrate('downgrade', '0026')
        await migrate('upgrade', 'head')
        print('PASS: PostgreSQL scope/transition guard, external isolation, downgrade and re-upgrade')
    finally:
        await engine.dispose()
        await admin.execute('DROP DATABASE "' + database + '"')
        await admin.close()


asyncio.run(run())
