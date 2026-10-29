"""Complete multi-degree semester ownership and dated academic gaps."""
from alembic import op
import sqlalchemy as sa
revision = '0006'
down_revision = '0005'
branch_labels = None
depends_on = None

def upgrade():
    connection = op.get_bind()
    for constraint in sa.inspect(connection).get_unique_constraints('student_semesters'):
        if set(constraint['column_names']) == {'student_id', 'number'}:
            op.drop_constraint(constraint['name'], 'student_semesters', type_='unique')
    op.create_unique_constraint('uq_semester_degree_number', 'student_semesters', ['degree_enrollment_id', 'number'])
    op.create_index('uq_legacy_semester_number', 'student_semesters', ['student_id', 'number'], unique=True, postgresql_where=sa.text('degree_enrollment_id IS NULL'))
    op.create_table('student_academic_gaps',
        sa.Column('id', sa.Uuid(as_uuid=False), primary_key=True),
        sa.Column('institution_id', sa.Uuid(as_uuid=False), sa.ForeignKey('institutions.id'), nullable=False),
        sa.Column('student_id', sa.Uuid(as_uuid=False), sa.ForeignKey('students.id'), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('record_version', sa.Integer(), nullable=False),
        sa.Column('archived_at', sa.DateTime(timezone=True)),
        sa.Column('verification', sa.String(20), nullable=False),
        sa.Column('verified_by', sa.Uuid(as_uuid=False), sa.ForeignKey('users.id')),
        sa.Column('verified_at', sa.DateTime(timezone=True)),
        sa.Column('start_date', sa.Date()), sa.Column('end_date', sa.Date()),
        sa.Column('reason', sa.Text()), sa.Column('impact', sa.Text()),
        sa.CheckConstraint('end_date >= start_date', name='ck_academic_gap_dates'))
    op.create_index('ix_student_academic_gaps_student_id', 'student_academic_gaps', ['student_id'])
    op.create_index('ix_student_academic_gaps_institution_id', 'student_academic_gaps', ['institution_id'])

def downgrade():
    raise RuntimeError('Forward-only migration preserves multiple degree histories.')
