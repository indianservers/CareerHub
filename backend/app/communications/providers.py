"""TLS SMTP and official WhatsApp transports, disabled until explicitly configured.

Transport acceptance is distinct from delivery. The worker durably records
submission intent before invoking these adapters and reconciles uncertain sends.
"""
import os,re,asyncio,ssl,smtplib
import httpx
from email.utils import make_msgid
from email.message import EmailMessage
from typing import Protocol
from ..core import settings

def provider_secret(name):
    value=os.environ.get(name)
    if value:return value
    configured=getattr(settings(),name.lower(),None)
    return configured.get_secret_value()if configured else''

class Provider(Protocol):
    async def send(self,recipient:str,subject:str,body:str,**kwargs)->dict:...

def external_guard():
    if not settings().external_delivery_enabled:raise RuntimeError('External delivery is disabled')

class SMTPAdapter:
    async def send(self,recipient,subject,body,**kwargs):
        external_guard()
        config=settings()
        if not config.smtp_host:raise RuntimeError('SMTP is not configured')
        message=self.prepare(recipient,subject,body)
        if kwargs.get('html_body'):message.add_alternative(kwargs['html_body'],subtype='html')
        for content,mime,filename in kwargs.get('attachments',[]):
            main,sub=mime.split('/',1);message.add_attachment(content,maintype=main,subtype=sub,filename=filename)
        if kwargs.get('attachment'):
            content,mime,filename=kwargs['attachment']
            main,sub=mime.split('/',1);message.add_attachment(content,maintype=main,subtype=sub,filename=filename)
        message['Message-ID']=make_msgid(idstring=kwargs.get('delivery_id','placement'))
        def deliver():
            context=ssl.create_default_context()
            transport=smtplib.SMTP_SSL(config.smtp_host,config.smtp_port,timeout=20,context=context) if config.smtp_tls=='ssl' else smtplib.SMTP(config.smtp_host,config.smtp_port,timeout=20)
            with transport as smtp:
                if config.smtp_tls=='starttls':smtp.ehlo();smtp.starttls(context=context);smtp.ehlo()
                if config.smtp_username:smtp.login(config.smtp_username,provider_secret('SMTP_PASSWORD'))
                refused=smtp.send_message(message)
                if refused:raise ValueError('SMTP rejected recipient')
        await asyncio.to_thread(deliver)
        return {'status':'submitted','provider_id':message['Message-ID']}

    def prepare(self,recipient,subject,body):
        if not re.fullmatch(r'[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+',recipient)or any(c in subject for c in '\r\n'):raise ValueError('Invalid email destination or subject')
        sender=os.environ.get('SMTP_SENDER')or settings().smtp_sender
        if not sender:raise ValueError('SMTP_SENDER is not configured')
        message=EmailMessage();message['From']=sender;message['To']=recipient;message['Subject']=subject;message.set_content(body)
        return message

class WhatsAppCloudAdapter:
    async def send(self,recipient,subject,body,**kwargs):
        external_guard()
        config=settings()
        if not re.fullmatch(r'v[0-9]+\.[0-9]+',config.whatsapp_api_version) or not config.whatsapp_phone_number_id.isdigit() or not provider_secret('WHATSAPP_ACCESS_TOKEN'):
            raise RuntimeError('WhatsApp credentials are not configured')
        payload=self.prepare(recipient,kwargs['template'],kwargs.get('language','en'),kwargs.get('parameters'))
        async with httpx.AsyncClient(timeout=20,follow_redirects=False) as client:
            response=await client.post(f'https://graph.facebook.com/{config.whatsapp_api_version}/{config.whatsapp_phone_number_id}/messages',json=payload,headers={'Authorization':'Bearer '+provider_secret('WHATSAPP_ACCESS_TOKEN')})
        if response.status_code==429:raise ProviderRateLimited()
        if response.status_code>=500:raise RuntimeError('Provider outcome needs reconciliation')
        if response.status_code>=400:raise ProviderRejected()
        id=response.json()['messages'][0]['id']
        return {'status':'submitted','provider_id':id}

    def prepare(self,recipient,template,language='en',parameters=None):
        if not re.fullmatch(r'\+?[1-9][0-9]{7,14}',recipient):raise ValueError('Use a verified international phone number')
        if not re.fullmatch(r'[a-z0-9_]{1,160}',template):raise ValueError('Approved provider template required')
        return {'messaging_product':'whatsapp','to':recipient.lstrip('+'),'type':'template','template':{'name':template,'language':{'code':language},'components':[{'type':'body','parameters':[{'type':'text','text':str(value)}for value in parameters or []]}]}}

class ProviderRateLimited(Exception):pass
class ProviderRejected(Exception):pass
