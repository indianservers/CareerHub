"""Private placement conversations, membership, attachments and scheduled messages."""
from alembic import op
import sqlalchemy as sa

revision = '0039_placement_conversations'
down_revision = '0038_tpo_professional_details'
branch_labels = depends_on = None


def upgrade():
    from backend.app.communications.chat import TABLES
    connection = op.get_bind()
    for model in TABLES:
        model.__table__.create(connection)
    if connection.dialect.name != 'postgresql':
        return
    for model in TABLES:
        table = model.__tablename__
        arguments = []
        for fk in model.__table__.foreign_keys:
            if 'institution_id' in fk.column.table.c:
                arguments.extend([fk.parent.name, fk.column.table.name])
        args = ','.join("'" + value + "'" for value in arguments)
        op.execute(f'CREATE TRIGGER tenant_relationship_integrity BEFORE INSERT OR UPDATE ON public.{table} FOR EACH ROW EXECUTE FUNCTION public.tenant_relationship_guard({args})')
        op.execute(f'ALTER TABLE public.{table} ENABLE ROW LEVEL SECURITY')
        op.execute(f'ALTER TABLE public.{table} FORCE ROW LEVEL SECURITY')
        for role, grants in [('campus_auth','SELECT,INSERT,UPDATE'), ('campus_worker','SELECT,UPDATE'), ('campus_migration','ALL')]:
            if connection.scalar(sa.text('SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=:role)'), {'role': role}):
                op.execute(f'GRANT {grants} ON public.{table} TO {role}')
                op.execute(f'CREATE POLICY chat_{role} ON public.{table} TO {role} USING (true) WITH CHECK (true)')
    if connection.scalar(sa.text("SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='campus_auth')")):
        for table in ('company_hr_contacts','student_field_permissions','departments','courses','academic_batches'):
            op.execute(f'GRANT SELECT ON public.{table} TO campus_auth')


def downgrade():
    raise RuntimeError('Export conversation history before removing messaging tables')
