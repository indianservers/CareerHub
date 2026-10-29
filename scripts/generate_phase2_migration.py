"""One-time additive schema snapshot generator. Inspect generated SQL before applying."""
import asyncio, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import inspect
from sqlalchemy.schema import CreateTable, CreateColumn, CreateIndex
from sqlalchemy.dialects import postgresql
from backend.app.core import Base, engine
from backend.app import models

def snapshot(connection):
    inspector = inspect(connection); existing = set(inspector.get_table_names()); sql = []; dialect = postgresql.dialect()
    for table in Base.metadata.sorted_tables:
        if table.name not in existing:
            sql.append(str(CreateTable(table).compile(dialect=dialect)).strip())
        else:
            columns = {row['name'] for row in inspector.get_columns(table.name)}
            for column in table.columns:
                if column.name not in columns:
                    sql.append(f'ALTER TABLE {table.name} ADD COLUMN '+str(CreateColumn(column).compile(dialect=dialect)))
                    for fk in column.foreign_keys:
                        sql.append(f'ALTER TABLE {table.name} ADD FOREIGN KEY ({column.name}) REFERENCES {fk.column.table.name} ({fk.column.name})')
        indexes = {row['name'] for row in inspector.get_indexes(table.name)} if table.name in existing else set()
        for index in table.indexes:
            if index.name not in indexes: sql.append(str(CreateIndex(index).compile(dialect=dialect)))
    sql.append('ALTER TABLE interview_rounds ADD CONSTRAINT uq_round_sequence UNIQUE (job_role_id, sequence)')
    sql.extend([
        "UPDATE recruitment_drives SET eligible_batch_ids='[]' WHERE eligible_batch_ids IS NULL",
        "UPDATE interview_rounds SET assessment_type='technical_interview',duration_minutes=60,maximum_score=100,passing_score=50,rubric='[]',record_version=1,status='planned' WHERE record_version IS NULL",
        "UPDATE student_interviews SET ends_at=scheduled_at + interval '60 minutes',resource_ids='[]',status='scheduled',record_version=1 WHERE status IS NULL",
        "UPDATE interview_attendance SET record_version=1 WHERE record_version IS NULL",
        "UPDATE student_offers SET status='draft',record_version=1,fixed_compensation=annual_ctc,variable_compensation=0,joining_bonus=0 WHERE status IS NULL",
    ])
    return sql

async def run():
    async with engine.connect() as connection: sql = await connection.run_sync(snapshot)
    Path('backend/alembic/versions/0007_schema.sql').write_text(';\n\n'.join(sql)+';\n', encoding='utf-8')
    print(f'Wrote {len(sql)} additive statements.')
asyncio.run(run())
