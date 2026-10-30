"""Repair older local 0017 databases missing refresh-session MFA metadata.

Fresh installations already receive the column in 0017. Some retained previews
applied the earlier 0017 definition before this column was added there.
"""
from alembic import op
import sqlalchemy as sa

revision='0019'
down_revision='0018'
branch_labels=None
depends_on=None

def upgrade():
    columns={column['name']for column in sa.inspect(op.get_bind()).get_columns('refresh_sessions')}
    if 'mfa_verified'not in columns:
        op.add_column('refresh_sessions',sa.Column('mfa_verified',sa.Boolean(),nullable=False,server_default=sa.false()))

def downgrade():
    # The column belongs to 0017; its downgrade removes it on both paths.
    pass
