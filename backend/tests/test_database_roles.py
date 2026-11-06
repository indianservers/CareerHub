"""Exercise real PostgreSQL service credentials, RLS and the HTTP dispatcher."""
import hashlib,json,os,secrets
from datetime import timedelta
from pathlib import Path
import asyncpg
import pytest
from sqlalchemy.engine import make_url
from backend.app.core import db,settings
from backend.app.main import app
from backend.app.models import now
from backend.app.database_roles import provision,ROLES
from backend.app.database_security import dispose_factories
from .conftest import ident,sign_in

pytestmark=pytest.mark.asyncio

async def test_actual_student_credentials_and_api_dispatch(client,monkeypatch,tmp_path):
    url=make_url(os.environ.get('TEST_DATABASE_URL','sqlite+aiosqlite:///:memory:'))
    if url.get_backend_name()!='postgresql':pytest.skip('Actual PostgreSQL privilege verification requires validate_security.py')
    admin=await asyncpg.connect(user=url.username,password=url.password,host=url.host,port=url.port,database=url.database)
    # Service-role provisioning changes cluster-wide credentials. Verify isolation
    # before touching any role, even when the database itself is disposable.
    directory=Path(await admin.fetchval('SHOW data_directory')).resolve()
    workspace=(Path(__file__).resolve().parents[2]/'.runtime').resolve()
    if not (directory.is_relative_to(workspace) and directory.parent.name.startswith(('security-validation-','release-validation-'))):
        await admin.close()
        pytest.skip('Run scripts/validate_security.py for isolated cluster-wide role verification')
    passwords={key:secrets.token_urlsafe(36)for key in ROLES}
    override=app.dependency_overrides.pop(db)
    try:
        report=await provision(admin,passwords)
        # The fixture recreates tables after Alembic. Restore this migrated
        # trigger to verify it also sees foreign parents hidden by runtime RLS.
        await admin.execute("CREATE TRIGGER tenant_relationship_integrity BEFORE INSERT OR UPDATE ON public.students FOR EACH ROW EXECUTE FUNCTION public.tenant_relationship_guard('department_id','departments')")
        # Real password authentication, not trust authentication, for service roles.
        hba=directory/'pg_hba.conf'
        original=hba.read_text(encoding='utf-8')
        hba.write_text(''.join(f'host placement_test {name} 127.0.0.1/32 scram-sha-256\n'for name in ROLES.values())+original,encoding='utf-8')
        await admin.execute('SELECT pg_reload_conf()')
        # Reload is asynchronous: wait for server-confirmed SCRAM behavior.
        import asyncio
        rejected=False
        for _ in range(20):
            try:
                trial=await asyncpg.connect(user=ROLES['student_read'],password='incorrect',host=url.host,port=url.port,database=url.database)
                await trial.close();await asyncio.sleep(.05)
            except asyncpg.InvalidPasswordError:rejected=True;break
        assert rejected
        for key,field in [('runtime','database_url'),('auth','auth_database_url'),('student_read','student_database_url'),
            ('student_write','student_write_database_url'),('worker','worker_database_url'),('migration','migration_database_url')]:
            monkeypatch.setattr(settings(),field,url.set(username=ROLES[key],password=passwords[key]).render_as_string(hide_password=False))
        from backend.app.storage import service as storage_service
        from .storage_support import real_sessions
        monkeypatch.setattr(storage_service,'sessions',real_sessions)
        from backend.app.database_security import factory
        from backend.app import core
        from backend.app.operations import exports,crm
        from backend.app.communications import worker
        worker_factory=factory(settings().worker_database_url)
        worker_engine=worker_factory.kw['bind']
        monkeypatch.setattr(core,'worker_engine',worker_engine)
        monkeypatch.setattr(exports,'engine',worker_engine)
        monkeypatch.setattr(exports,'Session',worker_factory)
        monkeypatch.setattr(crm,'Session',worker_factory)
        monkeypatch.setattr(worker,'Session',worker_factory)
        from backend.app.database_security import verify_deployment_roles
        await verify_deployment_roles()
        reader=await asyncpg.connect(user=ROLES['student_read'],password=passwords['student_read'],host=url.host,port=url.port,database=url.database)
        try:
            assert await reader.fetchval('SELECT count(*) FROM students')==0
            privileges=await reader.fetch("SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind='r' AND (has_table_privilege(current_user,c.oid,'INSERT') OR has_table_privilege(current_user,c.oid,'UPDATE') OR has_table_privilege(current_user,c.oid,'DELETE') OR has_table_privilege(current_user,c.oid,'TRUNCATE'))")
            assert not privileges
            for sql in ['UPDATE students SET full_name=full_name','DELETE FROM students','TRUNCATE students','CREATE TABLE public.forbidden(id int)',
                        'CREATE ROLE forbidden','SET ROLE campus_runtime','SELECT * FROM portal_security.request_contexts','SELECT password_hash FROM users']:
                with pytest.raises((asyncpg.InsufficientPrivilegeError,asyncpg.ReadOnlySQLTransactionError)):await reader.execute(sql)
            nonce=secrets.token_urlsafe(48)
            await admin.execute("INSERT INTO portal_security.request_contexts VALUES($1,$2,$3,$4,'student',$5)",hashlib.sha256(nonce.encode()).hexdigest(),ident('campus-a'),ident('student'),ident('own'),now()+timedelta(minutes=2))
            async with reader.transaction():
                await reader.execute("SELECT set_config('app.context_token',$1,true)",nonce)
                assert [str(row['id'])for row in await reader.fetch('SELECT id FROM students')]==[ident('own')]
                await reader.execute("SELECT set_config('app.student_id',$1,true)",ident('peer'))
                assert [str(row['id'])for row in await reader.fetch('SELECT id FROM students')]==[ident('own')]
                report['unscoped_select_returns_only_own_student']=True
            report['prohibited_database_operations']=8
        finally:await reader.close()
        from uuid import uuid4
        foreign_department=uuid4()
        await admin.execute("INSERT INTO departments(id,institution_id,name,code,created_at,updated_at) VALUES($1,$2,'Foreign Department','FOREIGN',now(),now())",foreign_department,ident('campus-b'))
        staff_nonce=secrets.token_urlsafe(48)
        await admin.execute("INSERT INTO portal_security.request_contexts VALUES($1,$2,$3,NULL,'staff',$4)",hashlib.sha256(staff_nonce.encode()).hexdigest(),ident('campus-a'),ident('officer'),now()+timedelta(minutes=2))
        runtime=await asyncpg.connect(user=ROLES['runtime'],password=passwords['runtime'],host=url.host,port=url.port,database=url.database)
        try:
            async with runtime.transaction():
                await runtime.execute("SELECT set_config('app.context_token',$1,true)",staff_nonce)
                assert not await runtime.fetch('SELECT id FROM departments WHERE id=$1',foreign_department)
                with pytest.raises(asyncpg.CheckViolationError):
                    async with runtime.transaction():
                        await runtime.execute("INSERT INTO students(id,institution_id,department_id,full_name,roll_number,registration_number,status,identity,created_at,updated_at) VALUES($1,$2,$3,'Forbidden','FOREIGN','FOREIGN','active','{}',now(),now())",uuid4(),ident('campus-a'),foreign_department)
            report['sql_relationship_guard_sees_foreign_parents_hidden_by_rls']=True
        finally:await runtime.close()
        await sign_in(client,'student')
        token=client.headers['Authorization'].split(' ',1)[1]
        for scheme in ['bearer','BEARER']:
            response=await client.get('/api/me',headers={'Authorization':scheme+' '+token})
            assert response.status_code==200,response.text
        for path in ['/api/me','/api/catalog',f'/api/v1/students/{ident("own")}/360',f'/api/v1/students/{ident("own")}/academics']:
            response=await client.get(path);assert response.status_code==200,(path,response.status_code,response.text[:200])
        assert (await client.get(f'/api/v1/students/{ident("peer")}/360')).status_code==404
        assert (await client.get(f'/api/v1/students/{ident("foreign")}/360')).status_code==404
        # Applicants are private even to a directly connected student account.
        reader=await asyncpg.connect(user=ROLES['student_read'],password=passwords['student_read'],host=url.host,port=url.port,database=url.database)
        try:
            with pytest.raises(asyncpg.InsufficientPrivilegeError):
                await reader.fetch('SELECT * FROM enrollment_requests')
            with pytest.raises(asyncpg.InsufficientPrivilegeError):
                await reader.fetch('SELECT * FROM storage_connections')
        finally:await reader.close()
        # Students may submit resumes; Ruhi itself is officer-only.
        from .test_ruhi import pdf
        response=await client.post(f'/api/v1/students/{ident("own")}/documents',
            data={'document_type_code':'resume'},files={'file':('resume.pdf',pdf(),'application/pdf')})
        assert response.status_code==201,response.text
        resume=response.json()
        from .test_placement_documents import docx,DOCX
        replacement=await client.post(f'/api/v1/students/{ident("own")}/documents/{resume["id"]}/versions',data={'expected_version':resume['record_version']},files={'file':('resume.docx',docx(),DOCX)})
        assert replacement.status_code==201,replacement.text
        preview=await client.get(f'/api/v1/documents/{resume["id"]}/download?preview=true')
        assert preview.status_code==200 and 'Private resume text' in preview.json()['text']
        certificate=await client.post(f'/api/v1/students/{ident("own")}/documents',data={'document_type_code':'certification_evidence'},files={'file':('certificate.pdf',pdf(),'application/pdf')})
        assert certificate.status_code==201,certificate.text
        assert (await client.get('/api/v1/documents/'+certificate.json()['id']+'/download')).status_code==200
        assert (await client.get('/api/v1/ruhi/resumes')).status_code==403
        import httpx
        from pydantic import SecretStr
        from backend.app import ruhi
        original_client=httpx.AsyncClient
        def provider(request):
            return httpx.Response(200,json={'choices':[{'message':{'content':json.dumps({'intent':'my_profile','query':'','reply':'Open your profile.'})}}]})
        with monkeypatch.context() as provider_patch:
            provider_patch.setattr(settings(),'ruhi_api_url','https://llm.example.com/v1/chat/completions')
            provider_patch.setattr(settings(),'ruhi_api_key',SecretStr('test-key'))
            provider_patch.setattr(settings(),'ruhi_model','test-model')
            provider_patch.setattr(ruhi.httpx,'AsyncClient',lambda **kwargs:original_client(transport=httpx.MockTransport(provider),**kwargs))
            response=await client.post('/api/v1/ruhi/chat',json={'message':'Open my profile','allow_external_processing':True})
            assert response.status_code==403,response.text
        report['ruhi_student_upload_and_officer_only_access']=True
        response=await client.post(f'/api/v1/students/{ident("own")}/skills',json={'name':'Python','proficiency':'intermediate'})
        assert response.status_code==403,response.text
        assert (await client.post(f'/api/v1/students/{ident("peer")}/skills',json={'name':'Python'})).status_code==403
        assert (await client.put('/api/institution',json={'name':'Escalation','code':'BAD'})).status_code==403
        await sign_in(client,'assistant')
        assert (await client.get('/api/students')).status_code==200
        assert (await client.put('/api/institution',json={'name':'Escalation','code':'BAD'})).status_code==403
        await sign_in(client,'officer')
        assert (await client.get(f'/api/students/{ident("foreign")}')).status_code==404
        assert len((await client.get('/api/students')).json()['items'])==2
        from .test_phase2 import test_complete_aptitude_technical_hr_offer_joining_lifecycle
        await test_complete_aptitude_technical_hr_offer_joining_lifecycle(client,tmp_path,monkeypatch)
        from sqlalchemy import select
        from backend.app.operations.models import ExportJob
        async with worker_factory() as session:
            jobs=(await session.scalars(select(ExportJob))).all()
            assert jobs and all(job.status=='ready' for job in jobs),[(job.status,job.error)for job in jobs]
        report.update(status='passed',scram_password_authentication=True,student_portal_readonly=True,student_writes='separate allowlisted service',
            api_role_matrix=['student','assistant','officer','cross-institution'],complete_recruitment_lifecycle=True,profile_readonly=True)
        # Exercise MFA through the real narrow authentication connection too.
        from cryptography.fernet import Fernet
        from pydantic import SecretStr
        from backend.app.mfa import totp
        import time
        monkeypatch.setattr(settings(),'mfa_encryption_key',SecretStr(Fernet.generate_key().decode()))
        # Exercise new college and student onboarding through actual auth/runtime
        # credentials, not the test dependency override.
        from .test_tenant_onboarding import test_college_approval_requires_platform_permission, verified, PREFIX, PASSWORD
        monkeypatch.setattr(settings(),'onboarding_enabled',True)
        monkeypatch.setattr(settings(),'student_onboarding_enabled',True)
        monkeypatch.setattr(settings(),'onboarding_outbox',str(tmp_path/'enrollment'))
        monkeypatch.setattr(settings(),'external_delivery_enabled',False)
        await test_college_approval_requires_platform_permission(client)
        # Trials start with student signup closed; explicitly opt this synthetic
        # college in before exercising the optional student enrollment flow.
        await admin.execute("UPDATE institutions SET config=jsonb_set(config::jsonb,'{public_signup}','true'::jsonb)::json WHERE code='NEW-CAMPUS'")
        row,_=await verified(client,email='service-student@example.com',code='NEW-CAMPUS')
        response=await client.post(PREFIX+f"/student-requests/{row['id']}/review",json={'decision':'approve','note':'Official roster checked using service credentials'})
        assert response.status_code==200,response.text
        response=await client.post('/api/auth/login',json={'email':'service-student@example.com','password':PASSWORD})
        assert response.status_code==200,response.text
        client.headers['Authorization']='Bearer '+response.json()['access_token']
        assert (await client.get('/api/me')).json()['institution_code']=='NEW-CAMPUS'
        assert (await client.get(f'/api/students/{ident("own")}')).status_code==404
        report['college_and_student_approval_through_service_roles']=True
        # Chat records are accessible only through membership checks in the
        # auth gateway, including when students use read-only portal credentials.
        await sign_in(client,'assistant')
        response=await client.get('/api/auth/messaging/directory')
        assert response.status_code==200,response.text
        await sign_in(client,'officer')
        response=await client.post('/api/auth/messaging/conversations',json={'title':'Service-role chat','kind':'student','user_ids':[ident('student')]})
        assert response.status_code==201,response.text
        chat=response.json()['id']
        response=await client.post(f'/api/auth/messaging/conversations/{chat}/messages',json={'body':'Service-role message','request_key':'service-role-chat'})
        assert response.status_code==201,response.text
        message=response.json()['id']
        await sign_in(client,'student')
        response=await client.get(f'/api/auth/messaging/conversations/{chat}')
        assert response.status_code==200,response.text
        assert response.json()['messages'][0]['body']=='Service-role message'
        response=await client.post(f'/api/auth/messaging/conversations/{chat}/read',json={'message_id':message})
        assert response.status_code==200,response.text
        report['chat_membership_through_auth_service']=True
        await sign_in(client,'officer')
        monkeypatch.setattr(settings(),'require_staff_mfa',True)
        assert (await client.get('/api/me')).status_code==401
        response=await client.post('/api/auth/login',json={'email':'officer@test.local','password':'TestPassword123!'})
        assert response.status_code==200,response.text
        challenge=response.json()
        response=await client.post('/api/auth/mfa/verify',json={'challenge':challenge['challenge'],'code':totp(challenge['enrollment_secret'],int(time.time())//30)})
        assert response.status_code==200,response.text
        client.headers['Authorization']='Bearer '+response.json()['access_token']
        assert (await client.get('/api/me')).status_code==200
        report['mfa_verified_through_auth_service']=True
        artifact=os.environ.get('SECURITY_ARTIFACT_DIR')
        if artifact:(Path(artifact)/'database_roles.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    finally:
        app.dependency_overrides[db]=override
        await dispose_factories()
        await admin.close()
