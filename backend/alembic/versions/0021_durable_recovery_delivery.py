"""Durable encrypted password reset email outbox."""
from alembic import op
import sqlalchemy as sa
revision='0021'
down_revision='0020'
branch_labels=None
depends_on=None

def upgrade():
    op.add_column('password_resets',sa.Column('encrypted_token',sa.String(500),nullable=True))
    op.add_column('password_resets',sa.Column('delivery_status',sa.String(32),nullable=False,server_default='local'))
    op.add_column('password_resets',sa.Column('delivery_attempts',sa.Integer(),nullable=False,server_default='0'))
    op.add_column('password_resets',sa.Column('provider_id',sa.String(200),nullable=True))
    op.create_index('ix_password_resets_delivery_status','password_resets',['delivery_status'])

def downgrade():
    op.drop_index('ix_password_resets_delivery_status',table_name='password_resets')
    for name in ['provider_id','delivery_attempts','delivery_status','encrypted_token']:op.drop_column('password_resets',name)
