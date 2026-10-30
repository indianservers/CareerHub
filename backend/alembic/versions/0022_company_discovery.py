"""Phase 1 company discovery, saved prospects and usage."""
from alembic import op
revision='0022'
down_revision='0021'
branch_labels=None
depends_on=None

def upgrade():
    from backend.app.discovery.models import Prospect,Source,SavedSearch,Activity,Usage,Import
    for model in [Prospect,Source,SavedSearch,Activity,Usage,Import]:model.__table__.create(op.get_bind())

def downgrade():
    for table in ['company_prospect_imports','company_discovery_usage','company_prospect_activities','company_discovery_searches','company_prospect_sources','company_prospects']:op.drop_table(table)
