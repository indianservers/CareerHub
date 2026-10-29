"""Recruitment rounds, attendance, evaluation, policies, offers and bulk previews."""
from pathlib import Path
from alembic import op
revision = '0007'
down_revision = '0006'
branch_labels = None
depends_on = None

def upgrade():
    for statement in Path(__file__).with_name('0007_schema.sql').read_text(encoding='utf-8').split(';'):
        if statement.strip(): op.execute(statement)

def downgrade():
    raise RuntimeError('Forward-only lifecycle migration preserves recruitment history.')
