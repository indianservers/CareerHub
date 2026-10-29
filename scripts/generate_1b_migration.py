import asyncio
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import inspect
from sqlalchemy.schema import CreateTable, CreateColumn, CreateIndex, AddConstraint
from backend.app.core import Base, engine
from backend.app import models


def generate(connection):
    inspector=inspect(connection); dialect=connection.dialect; existing=set(inspector.get_table_names()); statements=[]
    new=[]
    for table in Base.metadata.sorted_tables:
        if table.name not in existing:
            new.append(table)
        else:
            old={c['name'] for c in inspector.get_columns(table.name)}
            old_fk={tuple(c['constrained_columns']) for c in inspector.get_foreign_keys(table.name)}
            for column in table.columns:
                if column.name not in old:
                    statements.append(f'ALTER TABLE "{table.name}" ADD COLUMN '+str(CreateColumn(column).compile(dialect=dialect)))
            for constraint in table.foreign_key_constraints:
                if tuple(c.name for c in constraint.columns) not in old_fk:
                    # Add after new referenced tables exist.
                    pass
    for table in new:
        statements.append(str(CreateTable(table).compile(dialect=dialect)))
        statements.extend(str(CreateIndex(index).compile(dialect=dialect)) for index in table.indexes)
    for table in Base.metadata.sorted_tables:
        if table.name in existing:
            old_fk={tuple(c['constrained_columns']) for c in inspector.get_foreign_keys(table.name)}
            for constraint in table.foreign_key_constraints:
                if tuple(c.name for c in constraint.columns) not in old_fk:
                    statements.append(str(AddConstraint(constraint).compile(dialect=dialect)))
    statements.extend(['ALTER TABLE drive_eligibility_rules ALTER COLUMN job_role_id DROP NOT NULL',
        'ALTER TABLE drive_eligibility_rules ADD CONSTRAINT uq_ruleset_version UNIQUE (rule_set_id,version)',
        'CREATE INDEX ix_evaluations_version_outcome ON student_eligibility_evaluations (institution_id,rule_id,outcome)',
        'CREATE INDEX ix_student_institution_status ON students (institution_id,status,full_name)'])
    Path('backend/alembic/versions/0004_schema.sql').write_text(';\n\n'.join(s.strip() for s in statements)+';',encoding='utf-8')
    print(f'Frozen {len(statements)} additive statements.')


async def run():
    async with engine.connect()as connection:
        await connection.run_sync(generate)
    await engine.dispose()
asyncio.run(run())
