"""Connected opportunities, approved outreach and watch evidence on existing services."""
from alembic import op
import sqlalchemy as sa
import uuid
revision='0025'
down_revision='0024'
branch_labels=None
depends_on=None

def upgrade():
    from backend.app.outreach.models import Opportunity,Submission,Draft,Approval,Watchlist,Alert,MessageEvent
    for model in [Opportunity,Submission,Draft,Approval,Watchlist,Alert]:model.__table__.create(op.get_bind())
    for table in ['companies','company_hr_contacts']:op.add_column(table,sa.Column('do_not_contact',sa.Boolean(),nullable=True))
    for table in ['company_relationship_events','crm_follow_ups','calendar_events']:
        name='fk_followup_outreach_opportunity' if table=='crm_follow_ups' else None
        columns={c['name'] for c in sa.inspect(op.get_bind()).get_columns(table)}
        if 'opportunity_id' not in columns:op.add_column(table,sa.Column('opportunity_id',sa.Uuid(as_uuid=False),sa.ForeignKey('placement_opportunities.id',name=name),nullable=True))
        elif table=='crm_follow_ups':op.create_foreign_key(name,table,'placement_opportunities',['opportunity_id'],['id'])
    op.alter_column('crm_follow_ups','assigned_to',nullable=True)
    op.alter_column('calendar_events','drive_id',nullable=True)
    op.add_column('calendar_events',sa.Column('company_id',sa.Uuid(as_uuid=False),sa.ForeignKey('companies.id'),nullable=True))
    for name,type_ in [('timezone',sa.String(80)),('participants',sa.JSON()),('location',sa.String(500)),('notes',sa.Text()),('outcome',sa.Text()),('invitation_state',sa.String(40)),('request_key',sa.String(100))]:op.add_column('calendar_events',sa.Column(name,type_,nullable=True))
    op.create_unique_constraint('uq_outreach_meeting_request','calendar_events',['institution_id','request_key'])
    op.create_foreign_key('fk_outreach_draft_meeting','placement_outreach_drafts','calendar_events',['meeting_id'],['id'])
    op.alter_column('communication_deliveries','student_id',nullable=True)
    for name,target in [('outreach_draft_id','placement_outreach_drafts.id'),('contact_id','company_hr_contacts.id'),('alert_id','placement_discovery_alerts.id')]:op.add_column('communication_deliveries',sa.Column(name,sa.Uuid(as_uuid=False),sa.ForeignKey(target),nullable=True))
    op.create_index('ix_outreach_delivery_queue','communication_deliveries',['outreach_draft_id','status'])
    op.add_column('communication_templates',sa.Column('purpose',sa.String(40),nullable=True))
    MessageEvent.__table__.create(op.get_bind())
    bind=op.get_bind();officer=bind.execute(sa.text("SELECT id FROM roles WHERE name='officer'")).scalar()
    for name in ['outreach.send','outreach.approve','outreach.share']:
        permission=bind.execute(sa.text('SELECT id FROM permissions WHERE name=:name'),{'name':name}).scalar()
        if not permission:
            permission=uuid.uuid4();bind.execute(sa.text('INSERT INTO permissions (id,name,created_at,updated_at) VALUES (:id,:name,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP)'),{'id':permission,'name':name})
        if officer:bind.execute(sa.text('INSERT INTO role_permissions (role_id,permission_id) VALUES (:role,:permission) ON CONFLICT DO NOTHING'),{'role':officer,'permission':permission})

def downgrade():raise RuntimeError('Forward-only: retain outreach approvals, recipient snapshots and audit history')
