"""Private resumable student intake attachments."""
from alembic import op
revision='0020'
down_revision='0019'
branch_labels=None
depends_on=None

def upgrade():
    from backend.app.student360.intake_models import StudentIntakeAttachment
    StudentIntakeAttachment.__table__.create(op.get_bind())

def downgrade():
    op.drop_table('student_intake_attachments')
