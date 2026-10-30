"""Recruiter booking links and external calendar publication records."""
from alembic import op

revision = '0029'
down_revision = '0028'
branch_labels = None
depends_on = None

TABLES = ['calendar_bookings', 'calendar_sync_records']


def upgrade():
    from backend.app.operations import calendar_workspace, calendar_connections
    from backend.app.core import Base
    for name in TABLES:
        Base.metadata.tables[name].create(op.get_bind())


def downgrade():
    for name in reversed(TABLES):
        op.drop_table(name)
