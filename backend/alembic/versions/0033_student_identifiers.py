"""Enforce case-insensitive student identifiers within each institution."""
from alembic import op
import sqlalchemy as sa

revision = '0033_student_identifiers'
down_revision = '0032_hr_relationships'
branch_labels = None
depends_on = None

FIELDS = ['roll_number', 'registration_number', 'student_code', 'admission_number']


def upgrade():
    for field in FIELDS:
        op.create_index(f'uq_students_normalized_{field}', 'students',
                        ['institution_id', sa.text(f'lower(trim({field}))')], unique=True)


def downgrade():
    for field in reversed(FIELDS):
        op.drop_index(f'uq_students_normalized_{field}', table_name='students')
