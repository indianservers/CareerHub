"""Write reproducible API/schema reference without exporting institution records."""
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from backend.app.main import app
from backend.app.core import Base
from alembic.config import Config
from alembic.script import ScriptDirectory

Path('docs/openapi.json').write_text(json.dumps(app.openapi(), indent=2), encoding='utf-8')
head = ScriptDirectory.from_config(Config('backend/alembic.ini')).get_current_head()
lines = ['# Database reference', '', f'Generated from SQLAlchemy metadata. Migrations 0001–{head} define the local PostgreSQL schema.', '']
for table in sorted(Base.metadata.tables.values(), key=lambda row: row.name):
    lines.extend(['## ' + table.name, ''])
    for column in table.columns:
        links = ', '.join(str(fk.target_fullname) for fk in column.foreign_keys)
        flags = ('; primary key' if column.primary_key else '') + ('; required' if not column.nullable else '') + (f'; references {links}' if links else '')
        lines.append(f'- `{column.name}`: {column.type}{flags}')
    lines.append('')
Path('docs/DATABASE_REFERENCE.md').write_text('\n'.join(lines), encoding='utf-8')
print(f'Documented {len(Base.metadata.tables)} tables and {len(app.openapi()["paths"])} API paths.')
