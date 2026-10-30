"""Link semester marksheets and internship completion evidence."""
from alembic import op
import sqlalchemy as sa
revision = '0014'
down_revision = '0013'
branch_labels = None
depends_on = None
def upgrade():
    op.add_column('student_semesters', sa.Column('percentage', sa.Numeric(6, 3), nullable=True))
    op.add_column('student_semesters', sa.Column('marksheet_document_id', sa.Uuid(as_uuid=False), sa.ForeignKey('student_documents.id'), nullable=True))
    op.add_column('student_internships', sa.Column('completion_document_id', sa.Uuid(as_uuid=False), sa.ForeignKey('student_documents.id'), nullable=True))
def downgrade():
    raise RuntimeError('Forward-only: preserve linked academic evidence')
