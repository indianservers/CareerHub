import ssl
import httpx
import pytest
from pydantic import SecretStr
from backend.app.core import settings
from backend.app.communications import providers
pytestmark=pytest.mark.asyncio

async def test_smtp_uses_verified_tls_auth_and_attachment(monkeypatch):
    config=settings()
    monkeypatch.setattr(config,'external_delivery_enabled',True)
    monkeypatch.setattr(config,'smtp_host','smtp.example.test')
    monkeypatch.setattr(config,'smtp_username','synthetic-user')
    monkeypatch.setattr(config,'smtp_password',SecretStr('synthetic-secret'))
    monkeypatch.setenv('SMTP_SENDER','placement@example.test')
    observed={}
    class SMTP:
        def __init__(self,host,port,timeout,context):
            assert context.verify_mode==ssl.CERT_REQUIRED and context.check_hostname
            assert host=='smtp.example.test';observed['tls']=True
        def __enter__(self):return self
        def __exit__(self,*args):pass
        def login(self,user,password):assert user=='synthetic-user' and password=='synthetic-secret'
        def send_message(self,message):observed['message']=message;return {}
    monkeypatch.setattr(providers.smtplib,'SMTP_SSL',SMTP)
    result=await providers.SMTPAdapter().send('student@example.test','Report','Synthetic body',delivery_id='synthetic-id',attachment=(b'csv-data','text/csv','report.csv'))
    assert result['status']=='submitted' and result['provider_id']
    assert observed['message']['To']=='student@example.test'
    assert list(observed['message'].iter_attachments())[0].get_payload(decode=True)==b'csv-data'

@pytest.mark.parametrize('status,error',[(200,None),(429,providers.ProviderRateLimited),(400,providers.ProviderRejected),(503,RuntimeError)])
async def test_whatsapp_authenticated_payload_and_failure_classification(monkeypatch,status,error):
    config=settings()
    monkeypatch.setattr(config,'external_delivery_enabled',True)
    monkeypatch.setattr(config,'whatsapp_phone_number_id','123456')
    monkeypatch.setattr(config,'whatsapp_api_version','v23.0')
    monkeypatch.setenv('WHATSAPP_ACCESS_TOKEN','synthetic-token')
    def handler(request):
        assert request.url.host=='graph.facebook.com' and request.url.path=='/v23.0/123456/messages'
        assert request.headers['authorization']=='Bearer synthetic-token'
        assert b'approved_template' in request.content and b'whatsapp' in request.content
        return httpx.Response(status,json={'messages':[{'id':'synthetic-provider-id'}]})
    client_type=httpx.AsyncClient
    monkeypatch.setattr(providers.httpx,'AsyncClient',lambda **kwargs:client_type(transport=httpx.MockTransport(handler),**kwargs))
    if error:
        with pytest.raises(error):await providers.WhatsAppCloudAdapter().send('+919999999999','Synthetic','Body',template='approved_template',parameters=['Student'])
    else:
        result=await providers.WhatsAppCloudAdapter().send('+919999999999','Synthetic','Body',template='approved_template',parameters=['Student'])
        assert result=={'status':'submitted','provider_id':'synthetic-provider-id'}
