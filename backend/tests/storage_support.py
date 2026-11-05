"""Explicit disposable cloud backend for API regression fixtures only."""
import time
from cryptography.fernet import Fernet
from pydantic import SecretStr
from backend.app.core import settings
from backend.app.storage.models import Connection
from backend.app.storage import service

# Retained for the real-credential/RLS test, which must use the auth database.
real_sessions=service.sessions

class MemoryCloud:
    def __init__(self):self.objects={}
    def adapter(self,provider,token):
        owner=self
        class API:
            async def ensure_folder(self,parent,name):return parent+'/'+name
            async def contains(self,root,folder):return {'id':folder}
            async def folder(self,key):return {'id':key,'name':'Disposable college folder','folder':True}
            async def upload(self,folder,operation,name,mime,content):
                owner.objects[operation]={'content':content,'deleted':False};return {'id':operation}
            async def download(self,key,size):return owner.objects[key]['content']
            async def active(self,key):return not owner.objects[key]['deleted']
            async def trash(self,key):owner.objects[key]['deleted']=True
            async def restore(self,row):owner.objects[row.cloud_file_id]['deleted']=False;return {'id':row.cloud_file_id}
        return API()

def configure(monkeypatch,factory):
    c=settings();memory=MemoryCloud()
    monkeypatch.setattr(c,'storage_encryption_key',SecretStr(Fernet.generate_key().decode()))
    monkeypatch.setattr(c,'google_drive_client_id','disposable-api-test-client')
    monkeypatch.setattr(c,'google_drive_client_secret',SecretStr('disposable-test-secret'))
    monkeypatch.setattr(c,'google_drive_redirect_uri','http://localhost:8018/api/v1/storage/providers/google_drive/callback')
    monkeypatch.setattr(service,'sessions',lambda:factory)
    monkeypatch.setattr(service,'Adapter',memory.adapter)
    return memory

async def seed(factory,ident):
    async with factory() as session:
        for college,officer in [('campus-a','officer'),('campus-b','otherofficer')]:
            session.add(Connection(institution_id=ident(college),provider='google_drive',account_id='disposable-'+college,label='Disposable regression account',root_id='disposable-'+college,root_name='College root',client_id=settings().google_drive_client_id,encrypted_tokens=service.seal({'access_token':'disposable-test-token','refresh_token':'disposable-test-refresh','expires_at':time.time()+3600}),connected_by=ident(officer)))
        await session.commit()
