"""Lifecycle constraints, query indexes and prepared communication drafts."""
from alembic import op
import sqlalchemy as sa
revision='0008'
down_revision='0007'
branch_labels=None
depends_on=None

def upgrade():
    op.create_index('ix_application_drive_status','student_applications',['institution_id','job_role_id','status'])
    op.execute('CREATE INDEX ix_evaluation_latest ON student_eligibility_evaluations (institution_id,rule_id,student_id,evaluated_at DESC)')
    op.create_index('ix_interview_round_status','student_interviews',['institution_id','round_id','status'])
    op.create_check_constraint('ck_round_parameters','interview_rounds','sequence > 0 AND duration_minutes BETWEEN 5 AND 1440 AND maximum_score > 0 AND passing_score BETWEEN 0 AND maximum_score')
    op.create_check_constraint('ck_interview_schedule','student_interviews','ends_at > scheduled_at')
    op.create_check_constraint('ck_offer_compensation','student_offers','annual_ctc > 0 AND fixed_compensation >= 0 AND variable_compensation >= 0 AND joining_bonus >= 0')
    op.create_table('placement_communication_drafts',
        sa.Column('id',sa.Uuid(as_uuid=False),primary_key=True),
        sa.Column('institution_id',sa.Uuid(as_uuid=False),sa.ForeignKey('institutions.id'),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False),sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False),
        sa.Column('drive_id',sa.Uuid(as_uuid=False),sa.ForeignKey('recruitment_drives.id'),nullable=False),
        sa.Column('subject',sa.String(200),nullable=False),sa.Column('body',sa.Text(),nullable=False),
        sa.Column('channel',sa.String(20),nullable=False),sa.Column('student_ids',sa.JSON(),nullable=False),
        sa.Column('status',sa.String(20),nullable=False),sa.Column('created_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id'),nullable=False),
        sa.Column('approved_by',sa.Uuid(as_uuid=False),sa.ForeignKey('users.id')))
    op.create_index('ix_placement_communication_drafts_institution_id','placement_communication_drafts',['institution_id'])

def downgrade():
    raise RuntimeError('Forward-only migration preserves prepared records and lifecycle history.')
