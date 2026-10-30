"""Bounded checks run by the established CRM reminder scheduler."""
from datetime import timedelta,timezone
from fastapi import HTTPException
from sqlalchemy import select
from ..models import User,Company,now
from ..core import settings
from ..security import permissions
from ..discovery.models import Prospect,Source,SavedSearch
from ..discovery.router import get,scope,search
from ..discovery.schemas import Search
from ..operations.models import HR,CRMFollowUp
from ..matching.models import Requirement
from ..matching.service import latest
from .models import Watchlist
from . import service as svc

async def snapshot(session,actor,kind,id):
    if kind=='saved_search':
        row=await get(session,SavedSearch,id,actor)
        if row.deleted or row.user_id!=actor.id:raise HTTPException(404,'Choose your active saved search')
        data=Search.model_validate(row.query)
        if data.provider!='demo' and not settings().crunchbase_retention_allowed:raise HTTPException(403,'Scheduled discovery evidence requires confirmed provider retention rights')
        result=await search(data,actor,session)
        items=[{'identity':r['provider']+':'+r['external_id'],'name':r['profile']['name'],'source_url':r['profile'].get('source_url')} for r in result['items']]
        return row.name,{'items':items,'source':'First bounded page of '+data.provider+' saved search; not an exhaustive provider scan','demo':data.provider=='demo'}
    model={'company':Company,'prospect':Prospect,'requirement':Requirement,'contact':HR}[kind]
    row=await get(session,model,id,actor)
    if kind=='company':return row.name,{'name':row.name,'industry':row.industry,'website':row.website,'hiring_status':row.hiring_status,'status':row.status,'source':'Stored company record','source_url':row.website,'record_version':row.record_version}
    if kind=='prospect':
        if not settings().crunchbase_retention_allowed and await session.scalar(select(Source.id).where(scope(Source,actor),Source.prospect_id==row.id,Source.provider=='crunchbase')):raise HTTPException(403,'Provider retention rights are not configured')
        p={**row.profile,**row.overrides};return row.name,{k:p.get(k) for k in ['name','industry','funding_stage','latest_funding_date','latest_funding_amount','source_url']}|{'source':'Stored licensed prospect facts; funding is not confirmed hiring','record_version':row.record_version}
    if kind=='requirement':
        v=await latest(session,actor,row);return row.title,{'title':row.title,'status':row.status,'version':v.number,'source_url':v.data.get('source_url'),'source':'Officer requirement version; draft criteria are not hiring confirmation'}
    return row.full_name,{'name':row.full_name,'company_id':row.company_id,'status':row.contact_status,'stale':row.updated_at.replace(tzinfo=timezone.utc)<now()-timedelta(days=90),'record_version':row.record_version,'source':'Stored contact age/status; no mailbox or employment verification is inferred'}

async def tick(session,limit=10):
    # A lease is persisted before provider IO. The existing reminder tick supplies
    # cadence, and the existing provider budget supplies key/user limits/backoff.
    for _ in range(limit):
        row=await session.scalar(select(Watchlist).where(Watchlist.paused.is_(False),Watchlist.next_check_at<=now()).order_by(Watchlist.next_check_at).limit(1).with_for_update(skip_locked=True))
        if not row:break
        id=row.id;actor=await session.get(User,row.user_id);baseline=row.baseline;row.next_check_at=now()+timedelta(hours=row.frequency_hours);await session.commit()
        try:
            session.info.clear()
            if not actor or not actor.active or 'companies.read' not in await permissions(session,actor):raise HTTPException(403,'Watch owner is no longer authorized')
            label,current=await snapshot(session,actor,row.kind,row.target_id)
            changes=[]
            if row.kind=='saved_search':
                old={x['identity'] for x in baseline.get('items',[])}
                changes=[x for x in current['items'] if x['identity'] not in old]
            else:changes=[key for key,value in current.items() if key!='source' and baseline.get(key)!=value]
            if changes:
                await svc.notify(session,actor,('DEMO ' if current.get('demo') else '')+'Watch update: '+label,{'what_changed':changes,'source':current.get('source'),'source_url':current.get('source_url'),'observed_at':now().isoformat(),'last_checked_at':row.checked_at.isoformat() if row.checked_at else None,'kind':row.kind,'target_id':row.target_id,'suggested_action':'Review the source evidence before updating CRM/hiring assumptions. Funding never confirms hiring.','snapshot':current,'digest_preference':row.digest,'digest_notice':'Digest preference prepares an internal review item; no automatic external email is sent.'},[row.id,current],row.id,row.in_app)
            row.label=label;row.baseline=current;row.checked_at=now();row.failures=0;row.error=None;await session.commit()
        except Exception as error:
            await session.rollback();row=await session.get(Watchlist,id)
            if not row:continue
            row.failures+=1;row.error=error.detail if isinstance(error,HTTPException) and isinstance(error.detail,str) else 'Check failed safely; review source configuration'
            seconds=max(3600,2**row.failures*60)
            if isinstance(error,HTTPException) and error.headers:
                try:seconds=max(seconds,int(error.headers.get('Retry-After','0')))
                except ValueError:pass
            row.next_check_at=now()+timedelta(seconds=min(86400,seconds));row.paused=row.failures>=3;row.checked_at=now();await session.commit()
    # Follow-up notifications use the same existing in-app delivery ledger.
    followups=(await session.scalars(select(CRMFollowUp).where(CRMFollowUp.status=='pending',CRMFollowUp.due_at<=now(),CRMFollowUp.reminder_state=='available_in_app').order_by(CRMFollowUp.due_at).limit(200))).all()
    for follow in followups:
        actor=await session.get(User,follow.assigned_to or follow.created_by)
        if actor and actor.active and actor.institution_id==follow.institution_id and 'companies.read' in await permissions(session,actor):await svc.notify(session,actor,'Follow-up due: '+follow.title,{'source':'CRM follow-up','observed_at':now().isoformat(),'last_checked_at':now().isoformat(),'opportunity_id':follow.opportunity_id,'follow_up_id':follow.id,'company_id':follow.company_id,'suggested_action':'Review recent communication, then complete, snooze or reschedule the internal task.'},['follow-up',follow.id,follow.due_at,actor.id])
    await session.commit()
