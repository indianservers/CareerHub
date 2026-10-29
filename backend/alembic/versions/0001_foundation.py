"""Initial institution-scoped foundation.

Revision ID: 0001
"""
from alembic import op
from pathlib import Path
import sqlalchemy as sa

revision = '0001'
down_revision = None
branch_labels = None
depends_on = None


def upgrade():
    source = Path(__file__).with_name('0001_schema.sql').read_text()
    for statement in source.split(';'):
        if statement.strip():
            op.execute(sa.text(statement))


def downgrade():
    raise RuntimeError('Initial schema is irreversible. Restore from a verified backup.')
