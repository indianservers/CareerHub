"""MFA and provider delivery metadata."""
from alembic import op
import sqlalchemy as sa
revision='0017'
down_revision='0016'
branch_labels=None
depends_on=None

def upgrade():
    op.add_column('refresh_sessions',sa.Column('mfa_verified',sa.Boolean(),nullable=False,server_default=sa.false()))
    from backend.app.mfa import MFAFactor
    MFAFactor.__table__.create(op.get_bind())
    from backend.app.auth_limits import AuthBudget
    AuthBudget.__table__.create(op.get_bind())
    from backend.app.grids.schedules import ReportSchedule,ReportRun
    ReportSchedule.__table__.create(op.get_bind())
    ReportRun.__table__.create(op.get_bind())
    op.add_column('communication_deliveries',sa.Column('provider_payload',sa.JSON(),nullable=True))

def downgrade():
    op.drop_column('refresh_sessions','mfa_verified')
    op.drop_table('report_runs')
    op.drop_table('report_schedules')
    op.drop_column('communication_deliveries','provider_payload')
    op.drop_table('user_mfa_factors')
    op.drop_table('auth_request_budgets')
