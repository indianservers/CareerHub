"""Indexes for tenant directory search, latest academics and result aggregation."""
from alembic import op
revision='0015'
down_revision='0014'
branch_labels=None
depends_on=None
def upgrade():
    op.execute('CREATE INDEX ix_dir_student_scope ON students (institution_id, status, department_id, batch_id)')
    op.execute('CREATE INDEX ix_dir_qualification ON student_qualifications (institution_id, student_id, qualification_type, passing_year DESC, created_at DESC)')
    op.execute('CREATE INDEX ix_dir_degree_latest ON student_degree_enrollments (institution_id, student_id, created_at DESC, id DESC)')
    op.execute('CREATE INDEX ix_dir_evaluation_latest ON student_eligibility_evaluations (institution_id, student_id, rule_id, evaluated_at DESC)')
    op.execute('CREATE INDEX ix_dir_documents ON student_documents (institution_id, student_id, verification)')
    op.execute('CREATE INDEX ix_dir_skills ON student_skills (institution_id, student_id, lower(name))')
    op.execute('CREATE INDEX ix_dir_contacts ON student_contacts (institution_id, student_id, contact_type)')
def downgrade():
    for name in ['ix_dir_student_scope','ix_dir_qualification','ix_dir_degree_latest','ix_dir_evaluation_latest','ix_dir_documents','ix_dir_skills','ix_dir_contacts']:
        op.drop_index(name)
