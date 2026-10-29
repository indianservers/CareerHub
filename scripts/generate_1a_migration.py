"""One-off generator: freeze schema SQL before applying revision 0003."""
import asyncio
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import inspect, Uuid, Numeric
from sqlalchemy.schema import CreateTable, CreateColumn, CreateIndex, AddConstraint
from backend.app.core import Base, engine
from backend.app import models
from backend.app.student360 import schemas


def generate(connection):
    inspector = inspect(connection)
    dialect = connection.dialect
    existing = set(inspector.get_table_names())
    statements = []
    # All current ids were generated UUIDs. Fail transactionally if corrupted historical ids exist.
    foreign_keys = []
    for table_name in sorted(existing - {'alembic_version'}):
        for constraint in inspector.get_foreign_keys(table_name):
            foreign_keys.append((table_name, constraint))
            statements.append(f'ALTER TABLE "{table_name}" DROP CONSTRAINT "{constraint["name"]}"')
    statements.append('ALTER TABLE student_academic_qualifications RENAME TO student_qualifications')
    old_name = lambda name: 'student_academic_qualifications' if name == 'student_qualifications' else name
    for table in Base.metadata.sorted_tables:
        if old_name(table.name) not in existing:
            continue
        columns = {column['name']: column for column in inspector.get_columns(old_name(table.name))}
        for column in table.columns:
            if column.name not in columns:
                statements.append(f'ALTER TABLE "{table.name}" ADD COLUMN ' + str(CreateColumn(column).compile(dialect=dialect)))
            elif isinstance(column.type, Uuid):
                statements.append(f'ALTER TABLE "{table.name}" ALTER COLUMN "{column.name}" TYPE UUID USING "{column.name}"::uuid')
            elif table.name == 'student_semesters' and column.name in {'sgpa', 'cgpa', 'total_credits', 'earned_credits'}:
                statements.append(f'ALTER TABLE "{table.name}" ALTER COLUMN "{column.name}" TYPE {column.type.compile(dialect=dialect)}')
    for constraint in inspector.get_check_constraints('student_semesters'):
        if 'sgpa' in constraint['sqltext'] or 'cgpa' in constraint['sqltext']:
            statements.append(f'ALTER TABLE student_semesters DROP CONSTRAINT "{constraint["name"]}"')
    for table in Base.metadata.sorted_tables:
        if old_name(table.name) not in existing:
            statements.append(str(CreateTable(table).compile(dialect=dialect)))
            statements.extend(str(CreateIndex(index).compile(dialect=dialect)) for index in table.indexes)
    for table in Base.metadata.sorted_tables:
        if old_name(table.name) not in existing:
            continue
        for constraint in table.foreign_key_constraints:
            statements.append(str(AddConstraint(constraint).compile(dialect=dialect)))
        if table.name == 'students':
            for constraint in table.constraints:
                if constraint.name in {'uq_students_code', 'uq_students_admission'}:
                    statements.append(str(AddConstraint(constraint).compile(dialect=dialect)))
        if table.name in {'student_semesters', 'student_qualifications'}:
            for constraint in table.constraints:
                if constraint.name and constraint.name.startswith('ck_'):
                    statements.append(str(AddConstraint(constraint).compile(dialect=dialect)))
    Path('backend/alembic/versions/0003_schema.sql').write_text(';\n\n'.join(s.strip() for s in statements) + ';', encoding='utf-8')
    print(f'Frozen {len(statements)} schema statements.')


async def run():
    async with engine.connect() as connection:
        await connection.run_sync(generate)
    await engine.dispose()


asyncio.run(run())
