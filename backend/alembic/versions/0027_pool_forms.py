"""Add isolated pool candidates, applications and immutable form snapshots.

Rollback removes only these new domains. Export their records before downgrade;
institutional student records and existing recruitment drives are preserved.
"""
from alembic import op

revision = '0027'
down_revision = '0026'
branch_labels = None
depends_on = None

TABLES = ['pool_colleges', 'external_candidates', 'form_definitions', 'form_versions',
          'pool_drive_settings', 'drive_participating_colleges', 'pool_drive_applications',
          'recruitment_audit_events', 'form_campaigns', 'form_responses', 'external_candidate_sessions',
          'registration_verifications', 'pool_saved_views']


def upgrade():
    from backend.app.pool import models
    from backend.app.core import Base
    for name in TABLES:
        Base.metadata.tables[name].create(op.get_bind())
    if op.get_bind().dialect.name == 'postgresql':
        op.execute("""CREATE FUNCTION public.pool_application_guard() RETURNS trigger
        LANGUAGE plpgsql SET search_path = pg_catalog AS $$
        DECLARE configured jsonb; expected text; position integer;
        BEGIN
          IF NOT EXISTS (SELECT 1 FROM public.pool_drive_settings p
              WHERE p.id=NEW.drive_id AND p.institution_id=NEW.institution_id) THEN
            RAISE EXCEPTION 'Drive scope mismatch' USING ERRCODE='23514';
          END IF;
          IF NEW.external_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.external_candidates c
              WHERE c.id=NEW.external_id AND c.institution_id=NEW.institution_id) THEN
            RAISE EXCEPTION 'Candidate scope mismatch' USING ERRCODE='23514';
          END IF;
          IF NEW.student_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.students s
              WHERE s.id=NEW.student_id AND s.institution_id=NEW.institution_id) THEN
            RAISE EXCEPTION 'Student scope mismatch' USING ERRCODE='23514';
          END IF;
          IF TG_OP='UPDATE' THEN
            IF OLD.drive_id<>NEW.drive_id OR OLD.institution_id<>NEW.institution_id
                OR OLD.external_id IS DISTINCT FROM NEW.external_id
                OR OLD.student_id IS DISTINCT FROM NEW.student_id THEN
              RAISE EXCEPTION 'Application identity is immutable' USING ERRCODE='23514';
            END IF;
            IF NEW.stage=OLD.stage THEN RETURN NEW; END IF;
            IF OLD.stage IN ('joined','ineligible','rejected','withdrawn','no_show') THEN
              RAISE EXCEPTION 'Application is closed' USING ERRCODE='23514';
            END IF;
            IF NEW.stage IN ('rejected','withdrawn','no_show') THEN RETURN NEW; END IF;
            IF OLD.stage IN ('registered','verification_pending') THEN
              expected := OLD.eligibility->>'outcome';
            ELSE
              SELECT p.stages::jsonb INTO configured FROM public.pool_drive_settings p WHERE p.id=OLD.drive_id;
              SELECT ordinality::integer INTO position FROM jsonb_array_elements_text(configured) WITH ORDINALITY AS s(value,ordinality) WHERE value=OLD.stage;
              expected := configured->>position;
            END IF;
            IF NEW.stage IS DISTINCT FROM expected THEN
              RAISE EXCEPTION 'Invalid recruitment transition' USING ERRCODE='23514';
            END IF;
          END IF;
          RETURN NEW;
        END $$""")
        op.execute('CREATE TRIGGER pool_application_integrity BEFORE INSERT OR UPDATE ON public.pool_drive_applications FOR EACH ROW EXECUTE FUNCTION public.pool_application_guard()')


def downgrade():
    if op.get_bind().dialect.name == 'postgresql':
        op.execute('DROP TRIGGER pool_application_integrity ON public.pool_drive_applications')
        op.execute('DROP FUNCTION public.pool_application_guard()')
    for name in reversed(TABLES):
        op.drop_table(name)
