"""Persistent CRM calls, follow-ups and profile extensions."""
from alembic import op
import sqlalchemy as sa
revision='0016'
down_revision='0015'
branch_labels=None
depends_on=None

def upgrade():
    for name,kind in {'description':sa.Text(),'address':sa.Text(),'notes':sa.Text(),'tags':sa.String(1000),'hiring_status':sa.String(30)}.items():
        op.add_column('companies',sa.Column(name,kind,nullable=True))
    for name,kind in {'alternate_email':sa.String(254),'office_phone':sa.String(30),'extension':sa.String(15),'linkedin_url':sa.String(300),'tags':sa.String(1000),'notes':sa.Text(),'assigned_owner_id':sa.Uuid(as_uuid=False)}.items():
        op.add_column('company_hr_contacts',sa.Column(name,kind,nullable=True))
    op.create_foreign_key('fk_crm_contact_owner','company_hr_contacts','users',['assigned_owner_id'],['id'])
    for name,kind in {'details':sa.JSON(),'occurred_at':sa.DateTime(timezone=True),'request_key':sa.String(80)}.items():
        op.add_column('company_relationship_events',sa.Column(name,kind,nullable=True))
    op.create_unique_constraint('uq_crm_activity_request','company_relationship_events',['institution_id','actor_id','request_key'])
    from backend.app.operations.models import CRMFollowUp
    CRMFollowUp.__table__.create(op.get_bind())
    op.create_index('ix_crm_contact_scope','company_hr_contacts',['institution_id','company_id','archived_at'])
    op.create_index('ix_crm_event_scope','company_relationship_events',['institution_id','company_id','occurred_at'])

def downgrade():
    op.drop_table('crm_follow_ups')
    op.drop_index('ix_crm_contact_scope',table_name='company_hr_contacts')
    op.drop_index('ix_crm_event_scope',table_name='company_relationship_events')
    op.drop_constraint('uq_crm_activity_request','company_relationship_events',type_='unique')
    for name in ['details','occurred_at','request_key']:op.drop_column('company_relationship_events',name)
    op.drop_constraint('fk_crm_contact_owner','company_hr_contacts',type_='foreignkey')
    for name in ['alternate_email','office_phone','extension','linkedin_url','tags','notes','assigned_owner_id']:op.drop_column('company_hr_contacts',name)
    for name in ['description','address','notes','tags','hiring_status']:op.drop_column('companies',name)
