"""Phase 2 recruiter research and explicitly granted paid operations."""
from alembic import op
import sqlalchemy as sa
import uuid
revision='0023'
down_revision='0022'
branch_labels=None
depends_on=None

def upgrade():
    from backend.app.recruiters.models import Prospect,Source,Verification,Activity,SavedSearch,Usage,Import
    for model in [Prospect,Source,Verification,Activity,SavedSearch,Usage,Import]:model.__table__.create(op.get_bind())
    bind=op.get_bind()
    officer=bind.execute(sa.text("SELECT id FROM roles WHERE name='officer'")).scalar()
    for name in ['contacts.enrich','contacts.verify']:
        permission=bind.execute(sa.text('SELECT id FROM permissions WHERE name=:name'),{'name':name}).scalar()
        if not permission:
            permission=uuid.uuid4()
            bind.execute(sa.text('INSERT INTO permissions (id,name,created_at,updated_at) VALUES (:id,:name,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP)'),{'id':permission,'name':name})
        if officer:bind.execute(sa.text('INSERT INTO role_permissions (role_id,permission_id) VALUES (:role,:permission) ON CONFLICT DO NOTHING'),{'role':officer,'permission':permission})

def downgrade():
    bind=op.get_bind()
    bind.execute(sa.text("DELETE FROM role_permissions WHERE permission_id IN (SELECT id FROM permissions WHERE name IN ('contacts.enrich','contacts.verify'))"))
    bind.execute(sa.text("DELETE FROM permissions WHERE name IN ('contacts.enrich','contacts.verify')"))
    for name in ['recruiter_imports','recruiter_usage','recruiter_searches','recruiter_activities','contact_verifications','recruiter_sources','recruiter_prospects']:op.drop_table(name)
