"""Versioned, officer-only resume analysis reports."""
from alembic import op

revision = '0026'
down_revision = '0025'
branch_labels = None
depends_on = None


def upgrade():
    from backend.app.ruhi_models import ResumeAnalysis
    ResumeAnalysis.__table__.create(op.get_bind())


def downgrade():
    op.drop_table('ruhi_resume_analyses')
