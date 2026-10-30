"""Bound directory lookup and freshness work by tenant and student."""
from alembic import op
revision='0018'
down_revision='0017'
branch_labels=None
depends_on=None
INDEXES=[
 ('ix_directory_degree_lookup','student_degree_enrollments',['institution_id','student_id','created_at','id']),
 ('ix_directory_attempt_rank','student_subject_attempts',['institution_id','subject_id','attempt_number']),
 ('ix_directory_offer_status','student_offers',['institution_id','student_id','status']),
 ('ix_directory_document_state','student_documents',['institution_id','student_id','verification']),
 ('ix_directory_application_status','student_applications',['institution_id','student_id','status']),
 ('ix_directory_evaluation_latest','student_eligibility_evaluations',['institution_id','rule_id','student_id','evaluated_at','id']),
]
def upgrade():
    for name,table,columns in INDEXES:op.create_index(name,table,columns)
def downgrade():
    for name,table,_ in reversed(INDEXES):op.drop_index(name,table_name=table)
