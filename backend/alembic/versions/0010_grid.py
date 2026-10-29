"""Per-user grid layouts and short-lived, scoped selection/edit proposals."""
from alembic import op
import sqlalchemy as sa
revision='0010'
down_revision='0009'
branch_labels=None
depends_on=None

def upgrade():
    common=lambda:[sa.Column('id',sa.Uuid(as_uuid=False),primary_key=True),sa.Column('institution_id',sa.Uuid(as_uuid=False),sa.ForeignKey('institutions.id'),nullable=False),sa.Column('created_at',sa.DateTime(timezone=True),nullable=False),sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False),sa.Column('user_id',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id'),nullable=False),sa.Column('module',sa.String(80),nullable=False)]
    op.create_table('placement_grid_views',*common(),sa.Column('name',sa.String(100),nullable=False),sa.Column('shared',sa.Boolean(),nullable=False),sa.Column('layout',sa.JSON(),nullable=False),sa.Column('record_version',sa.Integer(),nullable=False),sa.UniqueConstraint('user_id','module','name'))
    op.create_table('placement_grid_tokens',*common(),sa.Column('kind',sa.String(20),nullable=False),sa.Column('payload',sa.JSON(),nullable=False),sa.Column('fingerprint',sa.String(64),nullable=False),sa.Column('expires_at',sa.DateTime(timezone=True),nullable=False),sa.Column('used',sa.Boolean(),nullable=False))
    for table in ['placement_grid_views','placement_grid_tokens']:op.create_index('ix_'+table+'_institution_id',table,['institution_id'])
    op.create_index('ix_grid_views_owner','placement_grid_views',['institution_id','user_id','module'])
    op.create_index('ix_grid_tokens_expiry','placement_grid_tokens',['expires_at'])
    # PostgreSQL trigram indexes accelerate bounded contains searches; existing deployments
    # need the extension installed by their database owner when this migration is applied.
    op.execute('CREATE EXTENSION IF NOT EXISTS pg_trgm')
    op.execute('CREATE INDEX ix_student_search_trgm ON students USING gin ((full_name || \' \' || roll_number || \' \' || registration_number) gin_trgm_ops)')
    op.execute('CREATE INDEX ix_company_name_trgm ON companies USING gin (name gin_trgm_ops)')

def downgrade():raise RuntimeError('Forward-only: preserve user layouts and review history.')
