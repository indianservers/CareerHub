"""Generate the initial schema snapshot once; subsequent changes use new revisions."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import create_mock_engine
from backend.app.core import Base
from backend.app import models

statements = []
def emit(sql, *args, **kwargs):
    statements.append(str(sql.compile(dialect=engine.dialect)).strip() + ';')
engine = create_mock_engine('postgresql://', emit)
Base.metadata.create_all(engine, tables=[table for table in Base.metadata.sorted_tables if table.name != 'password_resets'])
Path('backend/alembic/versions/0001_schema.sql').write_text('\n\n'.join(statements))
