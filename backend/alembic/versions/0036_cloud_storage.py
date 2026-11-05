"""Private college cloud storage register; existing attachments remain unchanged."""
from alembic import op
revision='0036_cloud_storage'
down_revision='0035_tenant_onboarding'
branch_labels=None
depends_on=None

def upgrade():
    from backend.app.storage.models import Connection, Policy, OAuthAttempt, StoredFile
    import sqlalchemy as sa
    models = (Connection,Policy,OAuthAttempt,StoredFile)
    for model in models: model.__table__.create(op.get_bind())
    if op.get_bind().dialect.name != 'postgresql': return
    for model in models:
        table = model.__tablename__
        args = []
        for fk in model.__table__.foreign_keys:
            if 'institution_id' in fk.column.table.c:
                args.extend([fk.parent.name, fk.column.table.name])
        arguments = ','.join("'"+a+"'" for a in args)
        op.execute(f'CREATE TRIGGER tenant_relationship_integrity BEFORE INSERT OR UPDATE ON public.{table} FOR EACH ROW EXECUTE FUNCTION public.tenant_relationship_guard({arguments})')
        op.execute(f'ALTER TABLE public.{table} ENABLE ROW LEVEL SECURITY')
        op.execute(f'ALTER TABLE public.{table} FORCE ROW LEVEL SECURITY')
        for role in ('campus_auth','campus_migration'):
            if op.get_bind().scalar(sa.text('SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=:role)'), {'role':role}):
                op.execute(f'GRANT SELECT,INSERT,UPDATE,DELETE ON public.{table} TO {role}')
                op.execute(f'CREATE POLICY storage_{role} ON public.{table} TO {role} USING (true) WITH CHECK (true)')

def downgrade():
    raise RuntimeError('Cloud file metadata must not be discarded automatically')
