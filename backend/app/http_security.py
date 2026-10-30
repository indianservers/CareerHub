"""Transport limits and safe failures, including chunked request bodies."""
import asyncio
import logging
from collections import OrderedDict, deque
from time import monotonic
from starlette.responses import JSONResponse
from fastapi import HTTPException,Request
from starlette.datastructures import UploadFile
from .core import settings

class RequestTooLarge(HTTPException):
    def __init__(self):super().__init__(413,'Request body is too large')

async def reject_protected_input(request:Request):
    if request.method in {'GET','HEAD','OPTIONS'}:return
    content_type=request.headers.get('content-type','').split(';')[0]
    if content_type=='application/json' and '/webhooks/'not in request.url.path:
        try:data=await request.json()
        except ValueError:return
        if isinstance(data,dict) and {'institution_id','created_by','updated_by','storage_key','profile_photo_reference'}.intersection(data):
            raise HTTPException(422,'Ownership, audit and storage fields are assigned by the server')
    elif content_type=='multipart/form-data':
        form=await request.form()
        if sum(isinstance(value,UploadFile)for _,value in form.multi_items())>1:
            raise HTTPException(422,'Upload one file per request')

class SecurityLimitsMiddleware:
    def __init__(self, app):
        self.app=app
        self.attempts=OrderedDict()

    async def __call__(self, scope, receive, send):
        if scope['type']!='http':return await self.app(scope,receive,send)
        headers=dict(scope.get('headers',[]))
        limit=settings().max_request_bytes
        async def reject(status,message):
            await JSONResponse({'detail':message},status_code=status,
                headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})(scope,receive,send)
        try:
            declared=int(headers.get(b'content-length',b'0'))
            if declared<0:raise ValueError()
        except ValueError:return await reject(400,'Invalid content length')
        if declared>limit:return await reject(413,'Request body is too large')
        if scope['path'] in {'/api/auth/reset-request','/api/auth/reset-password'}:
            # Bounded per-process network bucket; shared deployment limits are
            # still required at the reverse proxy for multiple replicas.
            key=(scope['path'],(scope.get('client') or ('unknown',0))[0])
            queue=self.attempts.setdefault(key,deque());self.attempts.move_to_end(key)
            while queue and queue[0]<monotonic()-60:queue.popleft()
            if len(queue)>=10:return await reject(429,'Too many recovery attempts. Try again later.')
            queue.append(monotonic())
            while len(self.attempts)>10000:self.attempts.popitem(last=False)
        consumed=0;started=False
        async def bounded_receive():
            nonlocal consumed
            message=await receive()
            if message['type']=='http.request':
                consumed+=len(message.get('body',b''))
                if consumed>limit:raise RequestTooLarge()
            return message
        async def observed_send(message):
            nonlocal started
            if message['type']=='http.response.start':started=True
            await send(message)
        try:
            await asyncio.wait_for(self.app(scope,bounded_receive,observed_send),settings().request_timeout_seconds)
        except RequestTooLarge:
            if not started:await reject(413,'Request body is too large')
        except TimeoutError:
            if not started:await reject(504,'The request timed out. Try again.')
        except Exception as error:
            # Never emit SQL bind values, credentials or upload contents.
            logging.getLogger('placement.security').error('request_failed type=%s',type(error).__name__)
            original=getattr(error,'orig',None)
            if getattr(original,'sqlstate',None)=='42501':
                logging.getLogger('placement.security').error('database_permission_denied %s',str(original).splitlines()[0][:180])
            if not started:await reject(500,'The request could not be completed.')
