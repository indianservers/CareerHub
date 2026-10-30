"""Cover latest saved eligibility analytics without sorting full fact payloads."""
from alembic import op
revision='0013'
down_revision='0012'
branch_labels=None
depends_on=None
def upgrade():
    op.execute('CREATE INDEX ix_eligibility_analytics_cover ON student_eligibility_evaluations (institution_id, rule_id, student_id, evaluated_at DESC, id) INCLUDE (outcome)')
def downgrade():
    op.drop_index('ix_eligibility_analytics_cover',table_name='student_eligibility_evaluations')
