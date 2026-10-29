"""Add one-time password reset tokens."""
from alembic import op
import sqlalchemy as sa
revision = '0002'
down_revision = '0001'
branch_labels = None
depends_on = None


def upgrade():
    # Existing development installations may already contain this table.
    if not sa.inspect(op.get_bind()).has_table('password_resets'):
        op.create_table('password_resets', sa.Column('id', sa.String(36), primary_key=True),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False), sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id'), nullable=False),
            sa.Column('digest', sa.String(64), nullable=False, unique=True),
            sa.Column('expires', sa.DateTime(timezone=True), nullable=False), sa.Column('used', sa.Boolean(), nullable=False))
        op.create_index('ix_password_resets_user_id', 'password_resets', ['user_id'])


def downgrade():
    op.drop_table('password_resets')
