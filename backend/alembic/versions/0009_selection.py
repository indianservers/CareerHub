"""Selection governance and template lifecycle."""
from alembic import op
import sqlalchemy as sa
revision='0009'
down_revision='0008'
branch_labels=None
depends_on=None

def upgrade():
    op.add_column('student_applications',sa.Column('submission_key',sa.String(128)))
    op.create_index('uq_application_submission_key','student_applications',['student_id','submission_key'],unique=True)
    op.add_column('export_jobs',sa.Column('progress_count',sa.Integer(),server_default='0'))
    op.add_column('eligibility_rule_sets',sa.Column('archived_at',sa.DateTime(timezone=True)))
    op.add_column('recruitment_shortlists',sa.Column('record_version',sa.Integer(),server_default='1'))
    op.add_column('recruitment_shortlists',sa.Column('approved_at',sa.DateTime(timezone=True)))
    op.add_column('recruitment_shortlists',sa.Column('approved_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id')))
    op.add_column('recruitment_shortlist_members',sa.Column('override_reason',sa.String(1000)))
    op.add_column('recruitment_shortlist_members',sa.Column('override_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id')))
    op.create_table('recruitment_shortlist_events',
        sa.Column('id',sa.Uuid(as_uuid=False),primary_key=True),
        sa.Column('institution_id',sa.Uuid(as_uuid=False),sa.ForeignKey('institutions.id'),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False),sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False),
        sa.Column('shortlist_id',sa.Uuid(as_uuid=False),sa.ForeignKey('recruitment_shortlists.id'),nullable=False),
        sa.Column('actor_id',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id'),nullable=False),
        sa.Column('action',sa.String(40),nullable=False),sa.Column('detail',sa.JSON(),nullable=False))
    op.create_index('ix_recruitment_shortlist_events_institution_id','recruitment_shortlist_events',['institution_id'])
    op.create_index('ix_recruitment_shortlist_events_shortlist_id','recruitment_shortlist_events',['shortlist_id'])

def downgrade():
    raise RuntimeError('Forward-only: selection snapshots and approval history must be preserved.')
