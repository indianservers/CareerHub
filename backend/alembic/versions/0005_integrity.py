"""Concurrency-safe company identity and explicit drive approval provenance."""
from alembic import op
import sqlalchemy as sa
revision='0005'
down_revision='0004'
branch_labels=None
depends_on=None


def upgrade():
    op.execute("CREATE UNIQUE INDEX uq_company_website ON companies (institution_id,website) WHERE website <> ''")
    op.add_column('recruitment_drives',sa.Column('approved_at',sa.DateTime(timezone=True),nullable=True))
    op.add_column('recruitment_drives',sa.Column('approved_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id'),nullable=True))
    op.execute('UPDATE recruitment_drives SET approved_at=published_at,approved_by=published_by WHERE published_at IS NOT NULL')


def downgrade():
    op.drop_column('recruitment_drives','approved_by')
    op.drop_column('recruitment_drives','approved_at')
    op.execute('DROP INDEX uq_company_website')
