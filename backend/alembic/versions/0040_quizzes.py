"""Institution quizzes and personal results."""
from alembic import op
import sqlalchemy as sa

revision = '0040_quizzes'
down_revision = '0039_placement_conversations'
branch_labels = depends_on = None


def upgrade():
    from backend.app.quizzes import TABLES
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

        for role, grants in [('campus_auth','SELECT,INSERT,UPDATE'), ('campus_migration','ALL')]:
            if connection.scalar(sa.text('SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=:role)'), {'role': role}):
                op.execute(f'GRANT {grants} ON public.{table} TO {role}')
                op.execute(f'CREATE POLICY quiz_{role} ON public.{table} TO {role} USING (true) WITH CHECK (true)')

def downgrade():
    from backend.app.quizzes import TABLES
    for model in reversed(TABLES):
        model.__table__.drop(op.get_bind())
