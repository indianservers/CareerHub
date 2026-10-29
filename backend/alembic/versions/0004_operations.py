"""Company CRM and recruitment operations; reuse Student 360 entities."""
from pathlib import Path
from alembic import op
import sqlalchemy as sa
revision='0004'
down_revision='0003'
branch_labels=None
depends_on=None


def upgrade():
    for statement in Path(__file__).with_name('0004_schema.sql').read_text(encoding='utf-8').split(';'):
        if statement.strip():
            op.execute(sa.text(statement))
    op.execute("UPDATE companies SET record_version=1")
    op.execute("UPDATE company_hr_contacts SET record_version=1,full_name=data->>'full_name',official_email=data->>'official_email',business_phone=data->>'business_mobile',designation=data->>'designation'")
    op.execute("UPDATE recruitment_drives SET record_version=1,mode='on_campus'")
    # Assistant academic writes now require explicit per-field grants via /api/v1.
    op.execute("DELETE FROM role_permissions WHERE role_id IN (SELECT id FROM roles WHERE name='assistant') AND permission_id IN (SELECT id FROM permissions WHERE name='academics.write')")


def downgrade():
    raise RuntimeError('Operations history is retained. Restore a verified backup to roll back.')
