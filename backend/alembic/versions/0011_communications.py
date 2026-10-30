"""Communication ledger, local outbox, inbox, templates and consent."""
from pathlib import Path
from alembic import op
revision='0011'
down_revision='0010'
branch_labels=None
depends_on=None
def upgrade():
    for statement in Path(__file__).with_name('0011_schema.sql').read_text(encoding='utf-8').split(';'):
        if statement.strip():op.execute(statement)
def downgrade():raise RuntimeError('Forward-only: preserve consent and delivery history')
