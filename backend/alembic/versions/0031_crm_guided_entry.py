"""Persist guided company/contact entry details."""
from alembic import op
import sqlalchemy as sa
revision = '0031_crm_guided_entry'
down_revision = '0030_pool_boundaries'
branch_labels = None
depends_on = None

COMPANY = {'contact_email':254,'contact_phone':30,'city':100,'state':100,'country':100,'postal_code':20}
CONTACT = {'reporting_to':160,'availability':500}

def upgrade():
    for name, size in COMPANY.items():
        op.add_column('companies',sa.Column(name,sa.String(size),nullable=True))
    for name, size in CONTACT.items():
        op.add_column('company_hr_contacts',sa.Column(name,sa.String(size),nullable=True))

def downgrade():
    for name in reversed(CONTACT): op.drop_column('company_hr_contacts',name)
    for name in reversed(COMPANY): op.drop_column('companies',name)
