"""Store private institute and contact details for TPO approval."""
from alembic import op
import sqlalchemy as sa

revision = '0038_tpo_professional_details'
down_revision = '0037_placement_documents'
branch_labels = depends_on = None


def upgrade():
    columns = {column['name'] for column in sa.inspect(op.get_bind()).get_columns('enrollment_requests')}
    if 'professional_details' not in columns:
        op.add_column('enrollment_requests', sa.Column('professional_details', sa.JSON(), nullable=False, server_default='{}'))


def downgrade():
    op.drop_column('enrollment_requests', 'professional_details')
