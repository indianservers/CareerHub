"""Complete Student 360 intake, accommodation, preferences and private drafts."""
from alembic import op
import sqlalchemy as sa

revision = '0012'
down_revision = '0011'
branch_labels = None
depends_on = None

def upgrade():
    # Explicit additions to existing tables; new tables share scoped audit columns.
    from backend.app.student360.intake_models import MASTER_FIELDS, EXTENSIONS, EXTRA_EXTENSIONS, NEW_SECTIONS, StudentIntakeDraft
    from backend.app.student360.models import EXTRA_MODELS
    from backend.app.models import SECTION_MODELS
    for key, kind in MASTER_FIELDS.items():
        op.add_column('students', sa.Column(key, kind, nullable=True))
    for section, fields in EXTENSIONS.items():
        for key, kind in fields.items():
            op.add_column(SECTION_MODELS[section].__tablename__, sa.Column(key, kind, nullable=True))
    for section in NEW_SECTIONS:
        EXTRA_MODELS[section].__table__.create(op.get_bind())
    for section, fields in EXTRA_EXTENSIONS.items():
        for key, kind in fields.items():
            op.add_column(EXTRA_MODELS[section].__tablename__, sa.Column(key, kind, nullable=True))
    StudentIntakeDraft.__table__.create(op.get_bind())

def downgrade():
    raise RuntimeError('Forward-only: preserve student identity, consent and drafts')
