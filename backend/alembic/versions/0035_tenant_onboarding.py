"""College lifecycle, private enrollment requests and tenant relationship guards."""
from alembic import op
import sqlalchemy as sa

revision = '0035_tenant_onboarding'
down_revision = '0034_independent_hr'
branch_labels = None
depends_on = None


def upgrade():
    from backend.app.onboarding import Enrollment
    op.add_column('institutions', sa.Column('status', sa.String(24), nullable=False, server_default='active'))
    op.create_check_constraint('ck_institution_status', 'institutions', "status IN ('active','suspended','closed')")
    Enrollment.__table__.create(op.get_bind())
    # Fail on existing ambiguous codes rather than merging colleges.
    op.create_index('uq_institution_code_ci', 'institutions', [sa.text('upper(code)')], unique=True)
    if op.get_bind().dialect.name != 'postgresql':
        return
    op.execute("""CREATE FUNCTION public.tenant_relationship_guard() RETURNS trigger
        LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
        DECLARE linked_tenant uuid; linked_id text; i integer;
        BEGIN
          IF TG_OP='UPDATE' AND NEW.institution_id<>OLD.institution_id THEN
            RAISE EXCEPTION 'Institution ownership is immutable' USING ERRCODE='23514';
          END IF;
          FOR i IN 0..TG_NARGS/2-1 LOOP
            linked_id=to_jsonb(NEW)->>TG_ARGV[i*2];
            IF linked_id IS NOT NULL THEN
              EXECUTE format('SELECT institution_id FROM public.%I WHERE id=$1::uuid', TG_ARGV[i*2+1]) INTO linked_tenant USING linked_id;
              IF linked_tenant IS NOT NULL AND linked_tenant<>NEW.institution_id THEN
                RAISE EXCEPTION 'Cross-college relationship is not allowed' USING ERRCODE='23514';
              END IF;
            END IF;
          END LOOP;
          RETURN NEW;
        END $$""")
    op.execute('REVOKE ALL ON FUNCTION public.tenant_relationship_guard() FROM PUBLIC')
    rows = op.get_bind().execute(sa.text("""
      SELECT src.relname AS source, a.attname AS column_name, dst.relname AS target
      FROM pg_constraint fk JOIN pg_class src ON src.oid=fk.conrelid
      JOIN pg_namespace ns ON ns.oid=src.relnamespace
      JOIN pg_class dst ON dst.oid=fk.confrelid
      JOIN pg_attribute a ON a.attrelid=src.oid AND a.attnum=fk.conkey[1]
      WHERE fk.contype='f' AND ns.nspname='public' AND cardinality(fk.conkey)=1
      AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=src.oid AND attname='institution_id' AND NOT attisdropped)
      AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=dst.oid AND attname='institution_id' AND NOT attisdropped)
    """)).mappings().all()
    grouped = {}
    for row in rows:
        quote = op.get_bind().dialect.identifier_preparer.quote
        source, column, target = (quote(row[key]) for key in ['source', 'column_name', 'target'])
        inconsistent = op.get_bind().execute(sa.text(f'SELECT 1 FROM public.{source} s JOIN public.{target} t ON t.id=s.{column} WHERE s.institution_id<>t.institution_id LIMIT 1')).first()
        if inconsistent:
            raise RuntimeError('Resolve existing cross-college references before migration: ' + row['source'] + '.' + row['column_name'])
        grouped.setdefault(row['source'], []).extend([row['column_name'], row['target']])
    tables = op.get_bind().execute(sa.text("""SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relkind='r' AND EXISTS(SELECT 1 FROM pg_attribute a
      WHERE a.attrelid=c.oid AND a.attname='institution_id' AND NOT a.attisdropped)""")).scalars().all()
    for table in tables:
        args = ','.join("'" + item.replace("'", "''") + "'" for item in grouped.get(table, []))
        quoted = op.get_bind().dialect.identifier_preparer.quote(table)
        op.execute(f'CREATE TRIGGER tenant_relationship_integrity BEFORE INSERT OR UPDATE ON public.{quoted} FOR EACH ROW EXECUTE FUNCTION public.tenant_relationship_guard({args})')


def downgrade():
    if op.get_bind().dialect.name == 'postgresql':
        op.execute('DROP FUNCTION public.tenant_relationship_guard() CASCADE')
    op.drop_index('uq_institution_code_ci', table_name='institutions')
    op.drop_table('enrollment_requests')
    op.drop_constraint('ck_institution_status', 'institutions', type_='check')
    op.drop_column('institutions', 'status')
