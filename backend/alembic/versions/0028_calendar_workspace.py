"""Persist calendar details, working preferences and blackout/hold overlays."""
from alembic import op

revision = '0028'
down_revision = '0027'
branch_labels = None
depends_on = None

TABLES = ['calendar_details', 'calendar_blocks', 'calendar_preferences']


def upgrade():
    from backend.app.operations import calendar_workspace
    from backend.app.operations import calendar_connections
    from backend.app.core import Base
    for name in TABLES:
        Base.metadata.tables[name].create(op.get_bind())


def downgrade():
    for name in reversed(TABLES):
        op.drop_table(name)
