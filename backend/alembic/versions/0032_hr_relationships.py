"""Preserve HR identity across company associations and verification changes."""
from alembic import op
import sqlalchemy as sa
revision='0032_hr_relationships'
down_revision='0031_crm_guided_entry'
branch_labels=None
depends_on=None

def upgrade():
    op.add_column('recruitment_drives',sa.Column('backup_hr_contact_id',sa.Uuid(as_uuid=False),sa.ForeignKey('company_hr_contacts.id'),nullable=True))
    op.add_column('company_hr_contacts',sa.Column('person_id',sa.Uuid(as_uuid=False),sa.ForeignKey('company_hr_contacts.id'),nullable=True))
    op.add_column('company_hr_contacts',sa.Column('verified_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id'),nullable=True))
    for name in ['verified_at','association_ended_at']:
        op.add_column('company_hr_contacts',sa.Column(name,sa.DateTime(timezone=True),nullable=True))
    op.add_column('company_hr_contacts',sa.Column('responsibilities',sa.Text(),nullable=True))

def downgrade():
    op.drop_column('recruitment_drives','backup_hr_contact_id')
    for name in ['responsibilities','association_ended_at','verified_at','verified_by','person_id']:
        op.drop_column('company_hr_contacts',name)
