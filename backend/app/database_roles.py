"""Administrator-run, catalog-allowlisted PostgreSQL role/RLS provisioning.

Never run from an HTTP request. Passwords are supplied by protected deployment
configuration, not command-line arguments or committed SQL.
"""
import re
from .core import Base

ROLES={'runtime':'campus_runtime','auth':'campus_auth','student_read':'campus_student_read',
       'student_write':'campus_student_write','worker':'campus_worker','migration':'campus_migration'}
GLOBAL={'roles','permissions','role_permissions'}
AUTH_TABLES={'auth_request_budgets','user_mfa_factors','users','user_role_assignments','roles','permissions','role_permissions','refresh_sessions','password_resets','institutions','enrollment_requests'}
PUBLIC_DATA={'institutions','campuses','departments','courses','academic_batches','specializations','grading_schemes','skill_catalog',
    'student_field_permissions','document_types','companies','company_job_openings','drive_job_roles','recruitment_drives',
    'drive_eligibility_rules','eligibility_rule_sets','eligibility_conditions','interview_rounds','calendar_resources',
    'job_opening_locations','job_opening_skills','placement_policy_versions','drive_attachments'}
BLOCK_READ={'placement_opportunities','placement_candidate_submissions','placement_outreach_drafts','placement_outreach_approvals','placement_message_events','placement_watchlists','placement_discovery_alerts','hiring_requirements','hiring_requirement_versions','hiring_requirement_sources','placement_matching_configurations','placement_match_runs','placement_student_matches','placement_matching_activities','placement_ai_usage','company_research_briefs','recruiter_prospects','recruiter_sources','contact_verifications','recruiter_activities','recruiter_searches','recruiter_usage','recruiter_imports','company_prospects','company_prospect_sources','company_discovery_searches','company_prospect_activities','company_discovery_usage','company_prospect_imports','student_intake_attachments','report_schedules','report_runs','auth_request_budgets','user_mfa_factors','password_resets','refresh_sessions','audit_logs','communication_channels','student_import_jobs','student_intake_drafts',
    'company_notes','company_hr_contacts','company_locations','crm_follow_ups','company_saved_filters','company_export_templates',
    'company_relationship_history','company_relationship_events','placement_bulk_operations','placement_grid_tokens',
    'placement_grid_views','export_jobs','export_audit_logs','communication_batches','communication_templates'}
STUDENT_WRITE={'student_skills','student_certifications','student_projects','student_project_members','student_internships',
    'student_contacts','student_addresses','student_guardians','student_emergency_contacts','student_languages',
    'student_achievements','student_extracurricular_activities','student_training','student_work_experience',
    'student_placement_preferences','student_profile_consent','student_edit_requests','student_documents','document_versions',
    'student_applications','student_offer_decisions','student_eligibility_evaluations','eligibility_evaluation_details',
    'application_status_events','offer_status_events','interview_checkin_tokens','communication_consents',
    'placement_notification_events','student_change_history'}
WORKER_WRITE={'placement_message_events','placement_watchlists','placement_discovery_alerts','company_relationship_events','calendar_events','company_discovery_usage','report_schedules','report_runs','export_jobs','communication_deliveries','communication_batches','placement_notification_events','crm_follow_ups'}
BLOCK_READ.add('ruhi_resume_analyses')
BLOCK_READ.update({'calendar_details', 'calendar_blocks', 'calendar_preferences', 'calendar_bookings', 'calendar_sync_records'})
POOL_GATEWAY = {'pool_drive_settings', 'pool_colleges', 'drive_participating_colleges',
    'external_candidates', 'pool_drive_applications', 'recruitment_audit_events',
    'form_definitions', 'form_versions', 'form_responses', 'external_candidate_sessions',
    'registration_verifications', 'pool_saved_views', 'form_campaigns'}
BLOCK_READ.update(POOL_GATEWAY)
PUBLIC_DATA.add('pool_drive_settings')
BLOCK_READ.difference_update({'pool_drive_settings', 'pool_drive_applications'})
STUDENT_WRITE.update({'pool_drive_applications', 'recruitment_audit_events'})

def identifier(value):
    if not re.fullmatch(r'[a-z_][a-z0-9_]*',value):raise ValueError('Unsupported catalog identifier')
    return '"'+value+'"'

def reaches_student(table,seen=None):
    seen=set(seen or ())
    if table.name in seen:return False
    if table.name=='students' or 'student_id'in table.c:return True
    seen.add(table.name)
    return any(reaches_student(fk.column.table,seen) for fk in table.foreign_keys if fk.column.table.name!='users')

def own_predicate(table):
    ctx='portal_security.context()'
    if table.name=='placement_notification_events':return f"payload->>'student_id'=(SELECT student_id::text FROM {ctx})"
    if table.name=='students':return f'id=(SELECT student_id FROM {ctx})'
    if table.name=='users':return f'id=(SELECT user_id FROM {ctx})'
    if 'student_id'in table.c:return f'student_id=(SELECT student_id FROM {ctx})'
    if 'user_id'in table.c:return f'user_id=(SELECT user_id FROM {ctx})'
    # Self-revision links (e.g. supersedes_id) must never form a recursive RLS
    # policy. Prefer the direct student-owned parent over revision/history links.
    foreign_keys=sorted(table.foreign_keys,key=lambda fk:(not ('student_id'in fk.column.table.c or fk.column.table.name=='students'),fk.parent.name))
    for fk in foreign_keys:
        if fk.column.table is not table and reaches_student(fk.column.table):
            parent=identifier(fk.column.table.name);column=identifier(fk.parent.name)
            return f'EXISTS(SELECT 1 FROM public.{parent} parent WHERE parent.id={identifier(table.name)}.{column})'
    if table.name in PUBLIC_DATA:return 'true'
    for key in ['actor_id','created_by','owner_id','uploaded_by']:
        if key in table.c:return f'{identifier(key)}=(SELECT user_id FROM {ctx})'
    return 'false'

async def provision(connection,passwords):
    from .main import app  # Ensure all mapped tables are registered.
    if set(passwords)!=set(ROLES) or len(set(passwords.values()))!=6 or any(len(value)<32 for value in passwords.values()):raise ValueError('Supply six distinct strong service passwords')
    for key,name in ROLES.items():
        role=await connection.fetchrow('SELECT rolsuper,rolcreaterole,rolcreatedb,rolbypassrls FROM pg_roles WHERE rolname=$1',name)
        if role and any(role.values()):raise RuntimeError('Existing service role is privileged; administrator review required')
        if not role:await connection.execute(f'CREATE ROLE {identifier(name)} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS')
        if await connection.fetchval('SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member WHERE r.rolname=$1',name):raise RuntimeError('Service roles must not inherit other roles')
        # Administrative DDL does not support bind parameters. PostgreSQL format
        # quotes both values on the server; no user input enters identifier SQL.
        command=await connection.fetchval('SELECT format(\'ALTER ROLE %I PASSWORD %L\',$1::text,$2::text)',name,passwords[key])
        await connection.execute(command)
    names=','.join(identifier(name)for name in ROLES.values())
    database=await connection.fetchval('SELECT current_database()')
    await connection.execute(f'REVOKE ALL ON DATABASE {identifier(database)} FROM PUBLIC')
    await connection.execute(f'GRANT CONNECT ON DATABASE {identifier(database)} TO {names}')
    await connection.execute('REVOKE CREATE ON SCHEMA public FROM PUBLIC')
    await connection.execute(f'GRANT USAGE ON SCHEMA public TO {names}')
    await connection.execute('GRANT CREATE ON SCHEMA public TO campus_migration')
    await connection.execute('ALTER DEFAULT PRIVILEGES FOR ROLE campus_migration IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC')
    await connection.execute('REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC')
    await connection.execute(f'REVOKE ALL ON ALL TABLES IN SCHEMA public FROM {names}')
    await connection.execute('REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC')
    await connection.execute('CREATE SCHEMA IF NOT EXISTS portal_security')
    await connection.execute('CREATE TABLE IF NOT EXISTS portal_security.request_contexts (digest text PRIMARY KEY,institution_id uuid NOT NULL,user_id uuid NOT NULL,student_id uuid,actor_kind text NOT NULL CHECK(actor_kind IN (\'staff\',\'student\')),expires timestamptz NOT NULL)')
    await connection.execute('CREATE INDEX IF NOT EXISTS context_expiry ON portal_security.request_contexts(expires)')
    await connection.execute('ALTER SCHEMA portal_security OWNER TO campus_migration')
    await connection.execute('ALTER TABLE portal_security.request_contexts OWNER TO campus_migration')
    await connection.execute('REVOKE ALL ON SCHEMA portal_security FROM PUBLIC')
    await connection.execute(f'GRANT USAGE ON SCHEMA portal_security TO {names}')
    await connection.execute('REVOKE ALL ON portal_security.request_contexts FROM PUBLIC,campus_runtime,campus_student_read,campus_student_write,campus_worker')
    await connection.execute('GRANT SELECT,INSERT,DELETE ON portal_security.request_contexts TO campus_auth')
    await connection.execute("""CREATE OR REPLACE FUNCTION portal_security.context()
        RETURNS TABLE(institution_id uuid,user_id uuid,student_id uuid,actor_kind text)
        LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
        SELECT c.institution_id,c.user_id,c.student_id,c.actor_kind FROM portal_security.request_contexts c
        WHERE c.digest=encode(sha256(convert_to(current_setting('app.context_token',true),'UTF8')),'hex')
        AND c.expires>statement_timestamp() $$""")
    await connection.execute('ALTER FUNCTION portal_security.context() OWNER TO campus_migration')
    await connection.execute('REVOKE ALL ON FUNCTION portal_security.context() FROM PUBLIC')
    await connection.execute(f'GRANT EXECUTE ON FUNCTION portal_security.context() TO {names}')
    for name,table in Base.metadata.tables.items():
        quoted=identifier(name);qualified='public.'+quoted
        await connection.execute(f'ALTER TABLE {qualified} OWNER TO campus_migration')
        if name in {'quiz_banks','quiz_items','quiz_mocks','quiz_attempts'}:
            await connection.execute(f'GRANT SELECT,INSERT,UPDATE ON {qualified} TO campus_auth')
            await connection.execute(f'ALTER TABLE {qualified} ENABLE ROW LEVEL SECURITY')
            await connection.execute(f'ALTER TABLE {qualified} FORCE ROW LEVEL SECURITY')
            for role in ('campus_auth','campus_migration'):
                await connection.execute(f'DROP POLICY IF EXISTS quiz_{role} ON {qualified}')
                await connection.execute(f'CREATE POLICY quiz_{role} ON {qualified} TO {role} USING (true) WITH CHECK (true)')
            continue
        if name in {'communication_conversations','communication_members','communication_chat_messages','communication_chat_attachments'}:
            # Membership is checked through the auth gateway. No direct portal access.
            await connection.execute(f'GRANT SELECT,INSERT,UPDATE ON {qualified} TO campus_auth')
            await connection.execute(f'GRANT SELECT,UPDATE ON {qualified} TO campus_worker')
            await connection.execute(f'ALTER TABLE {qualified} ENABLE ROW LEVEL SECURITY')
            await connection.execute(f'ALTER TABLE {qualified} FORCE ROW LEVEL SECURITY')
            for role in ('campus_auth','campus_worker','campus_migration'):
                await connection.execute(f'DROP POLICY IF EXISTS chat_{role} ON {qualified}')
                await connection.execute(f'CREATE POLICY chat_{role} ON {qualified} TO {role} USING (true) WITH CHECK (true)')
            continue
        if name in {'company_hr_contacts','student_field_permissions','departments','courses','academic_batches'}:
            await connection.execute(f'GRANT SELECT ON {qualified} TO campus_auth')
        if name == 'enrollment_requests':
            # Applicants contain password hashes and secret receipts. Auth only.
            await connection.execute(f'GRANT SELECT,INSERT,UPDATE,DELETE ON {qualified} TO campus_auth')
            continue
        await connection.execute(f'GRANT SELECT ON {qualified} TO campus_runtime')
        if name not in {'password_resets','refresh_sessions','user_mfa_factors','auth_request_budgets'}:await connection.execute(f'GRANT SELECT ON {qualified} TO campus_worker')
        if name not in GLOBAL|{'audit_logs','export_audit_logs','document_access_logs','student_change_history','recruitment_audit_events','form_versions'}:await connection.execute(f'GRANT INSERT,UPDATE,DELETE ON {qualified} TO campus_runtime')
        if name in {'recruitment_audit_events','form_versions'}:await connection.execute(f'GRANT INSERT ON {qualified} TO campus_runtime')
        if name in {'export_audit_logs','document_access_logs','student_change_history'}:await connection.execute(f'GRANT INSERT ON {qualified} TO campus_runtime')
        if name in {'storage_connections','storage_policies','storage_oauth_attempts','stored_files'}:
            await connection.execute(f'GRANT SELECT,INSERT,UPDATE,DELETE ON {qualified} TO campus_auth')
            await connection.execute(f'REVOKE ALL ON {qualified} FROM campus_runtime,campus_worker,campus_student_read,campus_student_write')
            # Internal storage sessions are auth-only. Apply auth policy below.
        if name=='audit_logs':await connection.execute(f'GRANT INSERT ON {qualified} TO campus_runtime,campus_auth,campus_student_write')
        if name in {'user_mfa_factors','auth_request_budgets'}:
            await connection.execute(f'REVOKE ALL ON {qualified} FROM campus_runtime,campus_worker,campus_student_read,campus_student_write')
        if name=='users':
            await connection.execute(f'GRANT SELECT(id,institution_id,name,email,active,created_at,updated_at) ON {qualified} TO campus_student_read,campus_student_write')
        elif name not in BLOCK_READ:await connection.execute(f'GRANT SELECT ON {qualified} TO campus_student_read,campus_student_write')
        if name in WORKER_WRITE:await connection.execute(f'GRANT INSERT,UPDATE,DELETE ON {qualified} TO campus_worker')
        if name in {'export_audit_logs','audit_logs'}:await connection.execute(f'GRANT INSERT ON {qualified} TO campus_worker')
        if name=='student_change_history':await connection.execute(f'GRANT INSERT ON {qualified} TO campus_student_write')
        elif name in {'pool_drive_applications','recruitment_audit_events'}:await connection.execute(f'GRANT INSERT ON {qualified} TO campus_student_write')
        elif name in STUDENT_WRITE:await connection.execute(f'GRANT INSERT,UPDATE ON {qualified} TO campus_student_write')
        if name in {'student_skills','student_projects','student_internships','student_certifications','student_contacts','student_addresses'}:await connection.execute(f'GRANT DELETE ON {qualified} TO campus_student_write')
        if name in PUBLIC_DATA|{'students','student_offers','student_interviews'} and 'record_version'in table.c:
            columns=['record_version','updated_at']
            if name=='student_offers':columns+=['status','viewed_at']
            cols=','.join(identifier(col)for col in columns if col in table.c)
            await connection.execute(f'GRANT UPDATE({cols}) ON {qualified} TO campus_student_write')
        if name in AUTH_TABLES:await connection.execute(f'GRANT SELECT ON {qualified} TO campus_auth')
        if name in {'institutions','users','students','user_role_assignments'}:
            await connection.execute(f'GRANT SELECT,INSERT,UPDATE ON {qualified} TO campus_auth')
        if name in POOL_GATEWAY - {'form_versions','recruitment_audit_events'}:await connection.execute(f'GRANT SELECT,INSERT,UPDATE ON {qualified} TO campus_auth')
        if name == 'form_versions':await connection.execute(f'GRANT SELECT ON {qualified} TO campus_auth')
        if name == 'recruitment_audit_events':await connection.execute(f'GRANT SELECT,INSERT ON {qualified} TO campus_auth')
        if name == 'external_candidate_sessions':await connection.execute(f'GRANT DELETE ON {qualified} TO campus_auth')
        if name == 'recruitment_drives':await connection.execute(f'GRANT SELECT ON {qualified} TO campus_auth')
        if name in {'refresh_sessions','password_resets','user_mfa_factors','auth_request_budgets'}:await connection.execute(f'GRANT INSERT,UPDATE,DELETE ON {qualified} TO campus_auth')
        if name=='users':await connection.execute(f'GRANT UPDATE(password_hash,failures,locked_until,updated_at) ON {qualified} TO campus_auth')
        if name=='students':await connection.execute(f'GRANT SELECT(id,user_id,institution_id,full_name,roll_number) ON {qualified} TO campus_auth')
        if name=='document_access_logs':await connection.execute(f'GRANT INSERT ON {qualified} TO campus_auth')
        if name=='student_documents':await connection.execute(f'GRANT SELECT(id,institution_id) ON {qualified} TO campus_auth')
        if name=='placement_ai_usage':await connection.execute(f'GRANT SELECT,INSERT,UPDATE ON {qualified} TO campus_auth')
        if name=='document_types':await connection.execute(f'GRANT SELECT,INSERT ON {qualified} TO campus_auth')
        if name in {'storage_connections','storage_policies','storage_oauth_attempts','stored_files'}:
            await connection.execute(f'REVOKE ALL ON {qualified} FROM campus_runtime,campus_worker,campus_student_read,campus_student_write')
        scoped='institution_id'in table.c or name in {'institutions','user_role_assignments','refresh_sessions','password_resets'}
        if not scoped:continue
        await connection.execute(f'ALTER TABLE {qualified} ENABLE ROW LEVEL SECURITY')
        await connection.execute(f'ALTER TABLE {qualified} FORCE ROW LEVEL SECURITY')
        if name=='institutions':tenant="id=(SELECT institution_id FROM portal_security.context()) AND status='active'"
        elif 'institution_id'in table.c:tenant="institution_id=(SELECT institution_id FROM portal_security.context()) AND EXISTS(SELECT 1 FROM public.institutions i WHERE i.id=institution_id AND i.status='active')"
        else:tenant=f'EXISTS(SELECT 1 FROM public.users u WHERE u.id={quoted}.user_id)'
        predicate=f"({tenant}) AND ((SELECT actor_kind FROM portal_security.context())='staff' OR ({own_predicate(table)}))"
        if name=='student_offers':predicate+= " AND ((SELECT actor_kind FROM portal_security.context())='staff' OR (released_by IS NOT NULL AND status NOT IN ('draft','approved')))"
        for policy,roles,pred in [('portal_access','campus_runtime,campus_student_read,campus_student_write',predicate),
            ('portal_auth','campus_auth','true'),('portal_worker','campus_worker','true'),('portal_migration','campus_migration','true')]:
            await connection.execute(f'DROP POLICY IF EXISTS {identifier(policy)} ON {qualified}')
            await connection.execute(f'CREATE POLICY {identifier(policy)} ON {qualified} TO {roles} USING ({pred}) WITH CHECK ({pred})')
    # Owners retain DDL/grant rights but can revoke their own DML privileges.
    # The earlier blanket revocation must not prevent bootstrap/data migrations.
    await connection.execute('GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO campus_migration')
    await connection.execute('GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO campus_migration')
    await connection.execute('GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO campus_migration')
    # Read-only portal accounts cannot create temp objects or invoke arbitrary
    # owner functions, even through PUBLIC/inherited privileges.
    await connection.execute('ALTER ROLE campus_student_read SET default_transaction_read_only=on')
    if await connection.fetchval("SELECT to_regclass('public.alembic_version') IS NOT NULL"):
        await connection.execute('ALTER TABLE public.alembic_version OWNER TO campus_migration')
    return {'roles':list(ROLES.values()),'protected_tables':sum('institution_id'in t.c or n in {'institutions','user_role_assignments','refresh_sessions','password_resets'} for n,t in Base.metadata.tables.items())}
