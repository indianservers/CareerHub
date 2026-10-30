"""Approved hiring requirements and explainable matching on existing rules/jobs/shortlists."""
from alembic import op
import sqlalchemy as sa
import uuid
revision='0024'
down_revision='0023'
branch_labels=None
depends_on=None
def upgrade():
    from backend.app.matching.models import Requirement,Source,Version,Configuration,Run,Result,Activity,AIUsage,Brief
    for m in [Requirement,Source,Version,Configuration,Run,Result,Activity,AIUsage,Brief]:m.__table__.create(op.get_bind())
    op.create_foreign_key('fk_matching_run_job','placement_match_runs','export_jobs',['job_id'],['id'])
    op.alter_column('recruitment_shortlists','job_role_id',nullable=True)
    op.add_column('recruitment_shortlists',sa.Column('requirement_version_id',sa.Uuid(as_uuid=False),sa.ForeignKey('hiring_requirement_versions.id'),nullable=True))
    op.add_column('recruitment_shortlists',sa.Column('match_run_id',sa.Uuid(as_uuid=False),sa.ForeignKey('placement_match_runs.id'),nullable=True))
    op.add_column('recruitment_shortlist_members',sa.Column('review_data',sa.JSON(),nullable=True))
    bind=op.get_bind()
    for name in ['matching.run','matching.approve','matching.export']:
        permission=bind.execute(sa.text('SELECT id FROM permissions WHERE name=:name'),{'name':name}).scalar()
        if not permission:
            permission=uuid.uuid4();bind.execute(sa.text('INSERT INTO permissions (id,name,created_at,updated_at) VALUES (:id,:name,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP)'),{'id':permission,'name':name})
        roles=['officer','assistant'] if name=='matching.run' else ['officer']
        for role_name in roles:
            role=bind.execute(sa.text('SELECT id FROM roles WHERE name=:name'),{'name':role_name}).scalar()
            if role:bind.execute(sa.text('INSERT INTO role_permissions (role_id,permission_id) VALUES (:role,:permission) ON CONFLICT DO NOTHING'),{'role':role,'permission':permission})
def downgrade():
    # Preserve shared shortlist history: removing Phase 3 after use requires an
    # explicit archival migration rather than silently discarding audit records.
    if op.get_bind().execute(sa.text('SELECT count(*) FROM hiring_requirements')).scalar():raise RuntimeError('Archive Phase 3 records explicitly before downgrade')
    op.drop_column('recruitment_shortlist_members','review_data')
    op.drop_column('recruitment_shortlists','match_run_id');op.drop_column('recruitment_shortlists','requirement_version_id')
    for name in ['company_research_briefs','placement_ai_usage','placement_matching_activities','placement_student_matches','placement_match_runs','placement_matching_configurations','hiring_requirement_versions','hiring_requirement_sources','hiring_requirements']:op.drop_table(name)
