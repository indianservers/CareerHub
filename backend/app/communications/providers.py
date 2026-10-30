"""Provider preparation. Network delivery remains disabled in this local phase.

Adapters are injectable for transport tests; the local worker never selects them.
"""
import os,re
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
    # Deliberately no env flag can silently enable external sends in a local-only build.
    raise RuntimeError('External delivery is disabled for this local-only project phase')

class SMTPAdapter:
    async def send(self,recipient,subject,body,**kwargs):
        external_guard()

    def prepare(self,recipient,subject,body):
        if not re.fullmatch(r'[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+',recipient)or any(c in subject for c in '\r\n'):raise ValueError('Invalid email destination or subject')
        sender=os.environ.get('SMTP_SENDER')or settings().smtp_sender
        if not sender:raise ValueError('SMTP_SENDER is not configured')
        message=EmailMessage();message['From']=sender;message['To']=recipient;message['Subject']=subject;message.set_content(body)
        return message

class WhatsAppCloudAdapter:
    async def send(self,recipient,subject,body,**kwargs):
        external_guard()

    def prepare(self,recipient,template,language='en',parameters=None):
        if not re.fullmatch(r'\+?[1-9][0-9]{7,14}',recipient):raise ValueError('Use a verified international phone number')
        if not re.fullmatch(r'[a-z0-9_]{1,160}',template):raise ValueError('Approved provider template required')
        return {'messaging_product':'whatsapp','to':recipient.lstrip('+'),'type':'template','template':{'name':template,'language':{'code':language},'components':[{'type':'body','parameters':[{'type':'text','text':str(value)}for value in parameters or []]}]}}
