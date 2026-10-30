"""Prevent forged initial stages and preserve published response schemas."""
from alembic import op

revision = '0030_pool_boundaries'
down_revision = '0029'
branch_labels = None
depends_on = None


def upgrade():
    if op.get_bind().dialect.name != 'postgresql':
        return
    op.execute("""CREATE FUNCTION public.pool_initial_stage_guard() RETURNS trigger
        LANGUAGE plpgsql SET search_path=pg_catalog AS $$ BEGIN
        IF NEW.stage<>'verification_pending' THEN
          RAISE EXCEPTION 'New applications require verification' USING ERRCODE='23514';
        END IF;
        RETURN NEW; END $$""")
    op.execute('CREATE TRIGGER pool_initial_stage_integrity BEFORE INSERT ON public.pool_drive_applications FOR EACH ROW EXECUTE FUNCTION public.pool_initial_stage_guard()')
    op.execute("""CREATE FUNCTION public.pool_immutable_record_guard() RETURNS trigger
        LANGUAGE plpgsql SET search_path=pg_catalog AS $$ BEGIN
        RAISE EXCEPTION 'Published schemas and recruitment audit records are immutable' USING ERRCODE='23514';
        END $$""")
    for table in ['form_versions', 'recruitment_audit_events']:
        op.execute(f'CREATE TRIGGER pool_immutable_record BEFORE UPDATE OR DELETE ON public.{table} FOR EACH ROW EXECUTE FUNCTION public.pool_immutable_record_guard()')


def downgrade():
    if op.get_bind().dialect.name != 'postgresql':
        return
    for table in ['form_versions', 'recruitment_audit_events']:
        op.execute(f'DROP TRIGGER pool_immutable_record ON public.{table}')
    op.execute('DROP FUNCTION public.pool_immutable_record_guard()')
    op.execute('DROP TRIGGER pool_initial_stage_integrity ON public.pool_drive_applications')
    op.execute('DROP FUNCTION public.pool_initial_stage_guard()')
