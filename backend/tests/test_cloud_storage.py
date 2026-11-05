"""Cloud acceptance with disposable accounts and deterministic provider transport."""
import hashlib
import io
import time
import uuid
import pytest
import pytest_asyncio
import httpx
from pydantic import SecretStr
from pypdf import PdfWriter
from sqlalchemy import select
from sqlalchemy.ext.asyncio import async_sessionmaker
from backend.app.core import db, settings
from backend.app.main import app
from backend.app.storage import service as svc, providers
from backend.app.storage.models import Connection, Policy, StoredFile
from .conftest import ident, sign_in

@pytest_asyncio.fixture
async def cloud(client, monkeypatch, tmp_path):
    generator=app.dependency_overrides[db]()
    session=await anext(generator)
    from backend.app.storage.sessions import BusinessSession
    factory=async_sessionmaker(session.bind,class_=BusinessSession,expire_on_commit=False)
    await generator.aclose()
    monkeypatch.setattr(svc,'sessions',lambda:factory)
    async def business_db():
        async with factory() as session: yield session
    app.dependency_overrides[db]=business_db
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    monkeypatch.setattr(settings(),'storage_encryption_key',SecretStr(__import__('cryptography.fernet',fromlist=['Fernet']).Fernet.generate_key().decode()))
    for provider in providers.PROVIDERS:
        monkeypatch.setattr(settings(),provider+'_client_id','disposable-local-client')
        monkeypatch.setattr(settings(),provider+'_client_secret',SecretStr('disposable-local-secret'))
        monkeypatch.setattr(settings(),provider+'_redirect_uri',f'http://localhost:8018/api/v1/storage/providers/{provider}/callback')
    objects={}; failures=[]
    class Fake:
        def __init__(self,provider,token): self.provider=provider
        async def ensure_folder(self,parent,name): return parent+'/'+name
        async def contains(self,root,folder):
            if folder not in {root,'module-folder'}: raise providers.StorageError('outside_root','Folder outside college root',422)
        async def folder(self,folder): return {'id':folder,'name':'Disposable folder','folder':True}
        async def upload(self,parent,operation,name,mime,content):
            if failures: raise failures.pop(0)
            key=self.provider+':'+operation; objects[key]={'content':content,'deleted':False,'parent':parent}
            return {'id':key,'rev':'test-revision','path_lower':'/disposable/'+operation}
        async def download(self,key,size):
            obj=objects[key]
            if obj['deleted']: raise providers.StorageError('remote_missing','Unavailable',404)
            return obj['content']
        async def active(self,key): return not objects[key]['deleted']
        async def trash(self,key): objects[key]['deleted']=True
        async def restore(self,row): objects[row.cloud_file_id]['deleted']=False; return {'id':row.cloud_file_id}
        async def folders(self,parent,cursor): return {'items':[{'id':'module-folder','name':'Disposable module folder'}],'next_cursor':None}
        async def create_folder(self,parent,name): return {'id':'module-folder','name':name}
    monkeypatch.setattr(svc,'Adapter',Fake)
    async with factory() as s:
        await s.execute(__import__('sqlalchemy').delete(Connection))
        await s.commit()
        for provider in providers.PROVIDERS:
            s.add(Connection(id=ident('storage-'+provider),institution_id=ident('campus-a'),provider=provider,account_id='disposable-'+provider,label='Disposable '+provider,root_id='college-root',root_name='College root',client_id='disposable-local-client',encrypted_tokens=svc.seal({'access_token':'disposable-token','refresh_token':'disposable-refresh','expires_at':time.time()+3600}),connected_by=ident('officer')))
        await s.commit()
    return client,factory,objects,failures,tmp_path

@pytest.mark.asyncio
async def test_officer_settings_and_tenant_boundary(cloud):
    client,factory,objects,failures,path=cloud
    await sign_in(client,'student')
    assert (await client.get('/api/me')).json().get('can_manage_storage') is False
    for url in ['/api/v1/storage/settings','/api/v1/storage/files','/api/v1/storage/google-drive']:
        assert (await client.get(url)).status_code==403
    assert (await client.post('/api/v1/storage/providers/google_drive/connect')).status_code==403
    await sign_in(client)
    result=await client.get('/api/v1/storage/settings')
    assert result.status_code==200,result.text
    assert len(result.json()['providers'])==4
    assert 'encrypted_tokens' not in result.text and 'disposable-token' not in result.text
    await sign_in(client,'otherofficer')
    assert (await client.get('/api/v1/storage/settings')).json()['connections']==[]
    assert (await client.post('/api/v1/storage/connections/'+ident('storage-google_drive')+'/disconnect')).status_code==404

@pytest.mark.asyncio
@pytest.mark.parametrize('provider',providers.PROVIDERS)
async def test_roundtrip_routing_trash_restore_and_tenant(cloud,provider):
    client,factory,objects,failures,path=cloud
    await sign_in(client)
    result=await client.put('/api/v1/storage/routing/documents',json={'provider':provider,'connection_id':ident('storage-'+provider),'folder_id':'module-folder'})
    assert result.status_code==200,result.text
    content=b'Disposable local cloud acceptance file\x00\xff'
    key=await svc.put(content,ident('campus-a'),'DISPOSABLE-storage-test.txt','text/plain',module='documents',record_type='test_record',record_id=ident('own'),uploaded_by=ident('officer'))
    assert key.startswith('cf:')
    assert await svc.read(key,ident('campus-a'))==content
    with pytest.raises(__import__('fastapi').HTTPException) as failure:
        await svc.read(key,ident('campus-b'))
    assert failure.value.status_code==404
    async with factory() as session:
        row=await session.get(StoredFile,key[3:]); assert row.checksum==hashlib.sha256(content).hexdigest(); assert row.cloud_folder_id=='module-folder'; assert row.provider==provider
    assert (await client.post('/api/v1/storage/files/'+key[3:]+'/trash', json={'confirmed':True})).status_code==200
    with pytest.raises(__import__('fastapi').HTTPException):await svc.read(key,ident('campus-a'))
    assert (await client.post('/api/v1/storage/files/'+key[3:]+'/restore')).status_code==200
    assert await svc.read(key,ident('campus-a'))==content
    assert not list(path.rglob('*'))
    assert (await client.put('/api/v1/storage/routing/offers',json={'provider':provider,'connection_id':ident('storage-'+provider),'folder_id':'foreign-folder'})).status_code==422

@pytest.mark.asyncio
async def test_failed_upload_retries_and_no_server_fallback(cloud):
    client,factory,objects,failures,path=cloud
    failures.append(providers.StorageError('quota_exceeded','Disposable quota error',507))
    args=(b'Disposable retry content',ident('campus-a'),'DISPOSABLE-retry.txt','text/plain')
    context={'module':'documents','record_type':'student','record_id':ident('own'),'uploaded_by':ident('officer')}
    with pytest.raises(providers.StorageError) as error:await svc.put(*args,**context)
    assert error.value.status_code==507
    async with factory() as s:
        row=await s.scalar(select(StoredFile)); identifier=row.id; assert row.status=='failed' and row.error_code=='quota_exceeded'
    key=await svc.put(*args,**context)
    assert key=='cf:'+identifier
    assert await svc.read(key,ident('campus-a'))==args[0]
    assert not list(path.rglob('*'))
    async with factory() as s:
        row=await s.get(Connection,ident('storage-google_drive'));row.state='disconnected';await s.commit()
    with pytest.raises(providers.StorageError):await svc.put(*args,**context)
    assert not list(path.rglob('*'))

@pytest.mark.asyncio
async def test_resume_version_download_and_photo_exception(cloud):
    client,factory,objects,failures,path=cloud
    await sign_in(client,'student')
    pdf=io.BytesIO(); writer=PdfWriter();writer.add_blank_page(width=100,height=100);writer.write(pdf);content=pdf.getvalue()
    url='/api/v1/students/'+ident('own')+'/documents'
    response=await client.post(url,data={'document_type_code':'resume'},files={'file':('DISPOSABLE-resume.pdf',content,'application/pdf')})
    assert response.status_code==201,response.text
    identifier=response.json()['id']
    result=await client.get('/api/v1/documents/'+identifier+'/download');assert result.status_code==200,result.text;assert result.content==content
    assert not list(path.glob('*.pdf'))
    await sign_in(client,'otherofficer')
    assert (await client.get('/api/v1/documents/'+identifier+'/download')).status_code==404
    # Identity photos and legacy files stay readable without an active cloud connection.
    key=await svc.put(b'disposable-photo',ident('campus-a'),'photo.jpg','image/jpeg','photos')
    assert (path/'photos'/key).read_bytes()==b'disposable-photo'
    (path/'DISPOSABLE-legacy.txt').write_bytes(b'legacy')
    assert await svc.read('DISPOSABLE-legacy.txt',ident('campus-a'))==b'legacy'
    await svc.remove('DISPOSABLE-legacy.txt',ident('campus-a'))
    assert (path/'DISPOSABLE-legacy.txt').read_bytes()==b'legacy'

@pytest.mark.asyncio
async def test_refresh_and_oauth_attempt_binding(cloud,monkeypatch):
    client,factory,objects,failures,path=cloud
    async def refresh(provider,**kwargs):return {'access_token':'rotated-disposable-token','refresh_token':'rotated-disposable-refresh','expires_in':3600}
    monkeypatch.setattr(svc,'exchange',refresh)
    async with factory() as s:
        row=await s.get(Connection,ident('storage-box'));row.encrypted_tokens=svc.seal({'access_token':'old','refresh_token':'old','expires_at':0});await s.commit()
    await svc.adapter(ident('storage-box'),ident('campus-a'))
    async with factory() as s:
        row=await s.get(Connection,ident('storage-box'));assert svc.unseal(row.encrypted_tokens)['refresh_token']=='rotated-disposable-refresh';assert 'rotated' not in row.encrypted_tokens
    await sign_in(client)
    response=await client.post('/api/v1/storage/providers/google_drive/connect');assert response.status_code==200,response.text
    from urllib.parse import urlsplit,parse_qs
    query=parse_qs(urlsplit(response.json()['url']).query)
    assert query['scope']==[providers.SCOPES['google_drive']]
    assert query['code_challenge_method']==['S256']
    callback='/api/v1/storage/providers/google_drive/callback'
    assert (await client.get(callback,params={'state':query['state'][0],'code':'disposable-authorization-code'})).status_code==200
    assert (await client.get(callback,params={'state':query['state'][0],'code':'replayed-code'})).status_code==400
    await sign_in(client,'otherofficer')
    assert (await client.post('/api/v1/storage/providers/google_drive/complete',json={'attempt_id':response.json()['attempt_id']})).status_code==400

@pytest.mark.parametrize('status,body,code',[(401,'','reconnect_required'),(403,'','permission_denied'),(507,'','quota_exceeded'),(409,'insufficient_space','quota_exceeded'),(429,'','rate_limited'),(400,'invalid_grant','reconnect_required')])
def test_safe_provider_failures(status,body,code):
    error=providers.classify(httpx.Response(status,content=body+' SECRET-MUST-NOT-LEAK'))
    assert error.code==code
    assert 'SECRET' not in error.detail


@pytest.mark.asyncio
async def test_existing_intake_publish_workflow_on_cloud(cloud):
    from .test_intake_attachments import test_files_survive_resume_and_publish_atomically
    await test_files_survive_resume_and_publish_atomically(cloud[0])

@pytest.mark.asyncio
async def test_existing_intake_rollback_workflow_on_cloud(cloud):
    from .test_intake_attachments import test_failed_attachment_link_keeps_files_and_rolls_back_student
    await test_failed_attachment_link_keeps_files_and_rolls_back_student(cloud[0])

@pytest.mark.asyncio
async def test_generated_report_formats_register_cloud_files(cloud):
    from .test_final_reports_3 import test_custom_reports_full_filter_aggregate_exports_and_templates
    await test_custom_reports_full_filter_aggregate_exports_and_templates(cloud[0])
    async with cloud[1]() as session:
        rows=(await session.scalars(select(StoredFile))).all()
        assert len(rows)==3
        assert {r.mime_type for r in rows}=={'application/pdf','text/csv','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}
        assert all(r.module=='reports' and r.uploaded_by==ident('officer') for r in rows)

@pytest.mark.asyncio
async def test_integrity_failure_and_failed_credentials(cloud,monkeypatch):
    client,factory,objects,failures,path=cloud
    key=await svc.put(b'disposable integrity',ident('campus-a'),'DISPOSABLE-integrity.txt','text/plain')
    next(iter(objects.values()))['content']=b'different contents'
    with pytest.raises(providers.StorageError) as error:await svc.read(key,ident('campus-a'))
    assert error.value.code=='checksum_mismatch'
    async with factory() as s:
        row=await s.get(Connection,ident('storage-google_drive'));row.encrypted_tokens=svc.seal({'access_token':'old','refresh_token':'revoked','expires_at':0});await s.commit()
    async def revoked(*args,**kwargs):raise providers.StorageError('reconnect_required','Reconnect college account')
    monkeypatch.setattr(svc,'exchange',revoked)
    with pytest.raises(providers.StorageError):await svc.adapter(ident('storage-google_drive'),ident('campus-a'))
    async with factory() as s:
        row=await s.get(Connection,ident('storage-google_drive'));assert row.last_error=='reconnect_required';assert svc.unseal(row.encrypted_tokens)['refresh_token']=='revoked'

@pytest.mark.asyncio
@pytest.mark.parametrize('provider',providers.PROVIDERS)
async def test_real_provider_adapter_upload_and_download_contract(provider,monkeypatch):
    calls=[];content=b'DISPOSABLE-adapter-contract'
    async def transport(method,url,**kwargs):
        calls.append((method,url,kwargs))
        if 'upload' in url or method=='PUT':
            data={'id':'provider-stable-id','rev':'test-revision'}
            return httpx.Response(200,json={'entries':[data]} if provider=='box' else data)
        if method=='DELETE' or method=='PATCH':return httpx.Response(200,json={})
        if '/delete_v2' in url:return httpx.Response(200,json={'metadata':{'id':'provider-stable-id'}})
        return httpx.Response(200,content=content)
    monkeypatch.setattr(providers,'http',transport)
    api=providers.Adapter(provider,'disposable-access-token')
    async def missing(*args):return None
    monkeypatch.setattr(api,'find',missing)
    async def folder(*args):return {'path':'/disposable-root'}
    monkeypatch.setattr(api,'folder',folder)
    result=await api.upload('college-folder',str(uuid.uuid4()),'DISPOSABLE-test.txt','text/plain',content)
    assert result['id']=='provider-stable-id'
    assert await api.download(result['id'],len(content))==content
    await api.trash(result['id'])
    assert all(c[2]['headers']['Authorization']=='Bearer disposable-access-token' for c in calls)
    assert not any('permissions' in c[1] or 'sharing' in c[1] for c in calls)

@pytest.mark.asyncio
async def test_cross_tenant_file_association_cannot_be_changed(cloud):
    key=await svc.put(b'DISPOSABLE-association',ident('campus-a'),'DISPOSABLE-association.txt','text/plain')
    await svc.finalize([(key[3:],'offers','foreign_record',ident('foreign'),ident('otherofficer'),ident('campus-b'))])
    async with cloud[1]() as session:
        row=await session.get(StoredFile,key[3:]);assert row.module=='documents' and row.record_id is None


@pytest.mark.asyncio
@pytest.mark.parametrize('provider',providers.PROVIDERS)
async def test_oauth_completion_reconnect_and_college_roots(cloud,provider,monkeypatch):
    from backend.app.storage import router as routes
    client,factory,objects,failures,path=cloud
    roots=[]
    class OAuthAPI:
        def __init__(self,*args):pass
        async def identity(self,tokens):return 'disposable-oauth-account','Disposable OAuth account','app-root'
        async def folder(self,key):return {'id':key,'name':'College attachments','folder':True}
        async def create_folder(self,parent,name):
            assert name.startswith('PlacementOfficer-')
            identifier=str(uuid.uuid4());roots.append(identifier);return {'id':identifier}
    async def exchange(provider,**kwargs):return {'access_token':'disposable-oauth-token','refresh_token':'disposable-oauth-refresh','expires_in':3600}
    monkeypatch.setattr(routes,'Adapter',OAuthAPI);monkeypatch.setattr(routes,'exchange',exchange)
    from urllib.parse import urlsplit,parse_qs
    async def connect(college_role):
        await sign_in(client,college_role)
        started=(await client.post('/api/v1/storage/providers/'+provider+'/connect')).json()
        state=parse_qs(urlsplit(started['url']).query)['state'][0]
        callback=await client.get('/api/v1/storage/providers/'+provider+'/callback',params={'state':state,'code':'disposable-code'})
        assert callback.status_code==200,callback.text
        completed=await client.post('/api/v1/storage/providers/'+provider+'/complete',json={'attempt_id':started['attempt_id']})
        assert completed.status_code==200,completed.text
        return completed.json()['connection_id']
    first=await connect('officer');again=await connect('officer')
    assert first==again and len(roots)==1
    second=await connect('otherofficer');assert second!=first and len(set(roots))==2
    async with factory() as session:
        a=await session.get(Connection,first);b=await session.get(Connection,second)
        assert a.institution_id==ident('campus-a') and b.institution_id==ident('campus-b') and a.root_id!=b.root_id
        assert 'disposable-oauth-refresh' not in a.encrypted_tokens

@pytest.mark.asyncio
async def test_small_file_expired_token_error_is_not_size_mismatch(monkeypatch):
    original=httpx.AsyncClient
    def handler(request):return httpx.Response(401,json={'error':'invalid_token','private':'disposable-secret'})
    monkeypatch.setattr(providers.httpx,'AsyncClient',lambda **kwargs:original(transport=httpx.MockTransport(handler),**kwargs))
    with pytest.raises(providers.StorageError) as error:
        await providers.Adapter('google_drive','expired-disposable-token').download('private-file-id',1)
    assert error.value.code=='reconnect_required'
    assert 'disposable-secret' not in error.value.detail


@pytest.mark.asyncio
async def test_company_logo_and_drive_attachment_use_module_register(cloud):
    from .test_operations_1b import recruiting_setup
    from PIL import Image
    client,factory,objects,failures,path=cloud
    await sign_in(client)
    company,_,_,_,drive,_=await recruiting_setup(client)
    image=io.BytesIO();Image.new('RGB',(30,30),'blue').save(image,format='PNG')
    response=await client.post('/api/v1/operations/companies/'+company['id']+'/logo',data={'expected_version':company['record_version']},files={'file':('DISPOSABLE-logo.png',image.getvalue(),'image/png')})
    assert response.status_code==200,response.text
    logo=await client.get('/api/v1/operations/companies/'+company['id']+'/logo');assert logo.status_code==200 and logo.content.startswith(b'\xff\xd8')
    pdf=io.BytesIO();writer=PdfWriter();writer.add_blank_page(width=100,height=100);writer.write(pdf)
    response=await client.post('/api/v1/lifecycle/drives/'+drive['id']+'/attachments',data={'shared_with_students':'true'},files={'file':('DISPOSABLE-drive.pdf',pdf.getvalue(),'application/pdf')})
    assert response.status_code==201,response.text
    attached=await client.get('/api/v1/lifecycle/drive-attachments/'+response.json()['id'])
    assert attached.status_code==200 and attached.content==pdf.getvalue()
    async with factory() as session:
        files=(await session.scalars(select(StoredFile))).all()
        assert {r.module for r in files}=={'companies','drives'}
        assert all(r.record_id and r.uploaded_by==ident('officer') and r.status=='ready' for r in files)
    assert not list(path.rglob('*.pdf')) and not list(path.rglob('*.jpg'))

@pytest.mark.asyncio
async def test_explicit_legacy_migration_is_resumable_and_keeps_original(cloud,monkeypatch):
    from backend.app.models import Company
    from backend.app.storage.migrate import migrate
    from PIL import Image
    client,factory,objects,failures,path=cloud
    image=io.BytesIO();Image.new('RGB',(20,20),'blue').save(image,format='JPEG');content=image.getvalue()
    source=path/'company-logos'/'DISPOSABLE-legacy-logo.jpg';source.parent.mkdir(parents=True);source.write_bytes(content)
    company_id=str(uuid.uuid4())
    async with factory() as session:
        session.add(Company(id=company_id,institution_id=ident('campus-a'),name='Disposable legacy company',normalized_name='disposablelegacycompany',logo_reference=source.name,record_version=1));await session.commit()
    monkeypatch.setattr(settings(),'migration_database_url',factory.kw['bind'].url.render_as_string(hide_password=False))
    dry=await migrate(ident('campus-a'));assert dry['discovered']==1 and dry['copied']==0
    result=await migrate(ident('campus-a'),ident('officer'),True);assert result['copied']==1 and result['failed']==0
    repeat=await migrate(ident('campus-a'),ident('officer'),True);assert repeat['copied']==0 and repeat['already_migrated']==1
    assert source.read_bytes()==content
    async with factory() as session:
        row=await session.get(Company,company_id);assert row.logo_reference==source.name
    assert await svc.read(source.name,ident('campus-a'),'company-logos')==content


@pytest.mark.asyncio
async def test_folder_page_tokens_are_bound_to_college_connection_and_parent(cloud,monkeypatch):
    client,factory,objects,failures,path=cloud
    observed=[]
    async def pages(self,parent,cursor):
        observed.append(cursor)
        return {'items':[],'next_cursor':'DISPOSABLE-provider-cursor'}
    monkeypatch.setattr(svc.Adapter,'folders',pages)
    await sign_in(client)
    base='/api/v1/storage/connections/'+ident('storage-google_drive')+'/folders'
    first=await client.get(base);assert first.status_code==200,first.text
    cursor=first.json()['next_cursor'];assert cursor!='DISPOSABLE-provider-cursor'
    assert (await client.get(base,params={'cursor':cursor})).status_code==200
    assert observed[-1]=='DISPOSABLE-provider-cursor'
    assert (await client.get(base,params={'cursor':cursor,'parent':'module-folder'})).status_code==422
    other='/api/v1/storage/connections/'+ident('storage-box')+'/folders'
    assert (await client.get(other,params={'cursor':cursor})).status_code==422
    await sign_in(client,'otherofficer')
    assert (await client.get(base,params={'cursor':cursor})).status_code==404

@pytest.mark.asyncio
async def test_private_download_capabilities_are_not_logged(monkeypatch,caplog):
    import logging
    original=httpx.AsyncClient
    monkeypatch.setattr(providers.httpx,'AsyncClient',lambda **kwargs:original(transport=httpx.MockTransport(lambda request:httpx.Response(200,content=b'ok')),**kwargs))
    with caplog.at_level(logging.DEBUG,logger='httpx'):
        response=await providers.http('GET','https://example.test/private?cap=DISPOSABLE-capability-secret')
    assert response.content==b'ok'
    assert 'DISPOSABLE-capability-secret' not in caplog.text


@pytest.mark.asyncio
async def test_large_google_export_uses_resumable_transfer(monkeypatch):
    content=b'x'*5_000_001;calls=[]
    api=providers.Adapter('google_drive','disposable-token')
    async def missing(*args):return None
    monkeypatch.setattr(api,'find',missing)
    async def request(method,url,**kwargs):
        calls.append((method,url,kwargs))
        if method=='POST':return httpx.Response(200,headers={'Location':'https://www.googleapis.com/upload/drive/v3/files?upload_id=DISPOSABLE-session'})
        assert kwargs['content']==content
        assert kwargs['headers']['Content-Range']=='bytes 0-5000000/5000001'
        return httpx.Response(200,json={'id':'disposable-large-file'})
    monkeypatch.setattr(api,'request',request)
    result=await api.upload('college-root',str(uuid.uuid4()),'DISPOSABLE-large.csv','text/csv',content)
    assert result['id']=='disposable-large-file' and calls[0][2]['params']['uploadType']=='resumable'

@pytest.mark.asyncio
async def test_expired_cloud_export_is_trashed_without_losing_register(cloud):
    from backend.app.operations.models import ExportJob
    from backend.app.operations.exports import purge_expired_exports
    from backend.app.models import now
    from datetime import timedelta
    client,factory,objects,failures,path=cloud
    identifier=str(uuid.uuid4())
    key=await svc.put(b'DISPOSABLE-expiring-export',ident('campus-a'),'DISPOSABLE-expiring.csv','text/csv',module='exports',record_type='export_job',record_id=identifier,uploaded_by=ident('officer'))
    async with factory() as session:
        job=ExportJob(id=identifier,institution_id=ident('campus-a'),actor_id=ident('officer'),filename='DISPOSABLE-expiring.csv',storage_key=key,status='ready',request_data={'rows':[{'name':'Disposable'}]},expires_at=now()-timedelta(seconds=1))
        session.add(job);await session.commit()
        assert await purge_expired_exports(session)==1
        assert job.status=='expired' and job.request_data=={} and job.storage_key is None
        row=await session.get(StoredFile,key[3:]);assert row.deletion_state=='deleted'
    assert all(item['deleted'] for item in objects.values())
