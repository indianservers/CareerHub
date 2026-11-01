"""Allow an HR identity to exist before its first employer association."""
from alembic import op
import sqlalchemy as sa

revision = '0034_independent_hr'
down_revision = '0033_student_identifiers'
branch_labels = None
depends_on = None

def upgrade():
    op.alter_column('company_hr_contacts', 'company_id', existing_type=sa.String(), nullable=True)
    op.alter_column('company_relationship_events', 'company_id', existing_type=sa.String(), nullable=True)

def downgrade():
    # Existing independent identities must be explicitly mapped before rollback.
    op.alter_column('company_relationship_events', 'company_id', existing_type=sa.String(), nullable=False)
    op.alter_column('company_hr_contacts', 'company_id', existing_type=sa.String(), nullable=False)
