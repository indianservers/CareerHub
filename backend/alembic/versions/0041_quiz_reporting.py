"""Make student names and roll numbers available to the quiz reporting gateway."""
from alembic import op
import sqlalchemy as sa

revision = '0041_quiz_reporting'
down_revision = '0040_quizzes'
branch_labels = depends_on = None


def grant(action, direction):
    connection = op.get_bind()
    if connection.dialect.name == 'postgresql' and connection.scalar(sa.text(
            "SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='campus_auth')")):
        op.execute(f'{action} SELECT(full_name,roll_number) ON public.students {direction} campus_auth')


def upgrade():
    grant('GRANT', 'TO')


def downgrade():
    grant('REVOKE', 'FROM')
