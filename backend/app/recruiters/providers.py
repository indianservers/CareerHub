"""Fixed-host professional discovery and independent email deliverability adapters.

Only normalized business facts cross this boundary. Billable calls have zero retries.
Official contracts and deployment/license gates: docs/RECRUITER_DISCOVERY.md.
"""
import asyncio, json, re
from datetime import datetime
from email.utils import parsedate_to_datetime
from urllib.request import Request, build_opener, HTTPRedirectHandler
from urllib.error import HTTPError, URLError
import httpx
from fastapi import HTTPException
from ..core import settings
from ..models import now
from .schemas import Profile, Filters, linkedin

LIVE={'company_domain','company_location','contact_location','titles','seniority','email_status','saved','linked'}

def capabilities(name):
    c=settings();demo=name=='demo'
    return {'provider':name,'label':'Local demo · fictional contacts' if demo else 'Apollo',
        'configured':c.contact_discovery_demo and c.environment!='production' if demo else bool(c.apollo_api_key and c.apollo_display_allowed),
        'retention_allowed':demo or c.apollo_retention_allowed,'export_allowed':False,
        'filters':list(Filters.model_fields) if demo else sorted(LIVE),
        'unavailable':{} if demo else {k:'Not supported by this adapter; company name is context only, use a domain.' for k in set(Filters.model_fields)-LIVE},
        'notes':'Fictional local professional profiles only. No live employer, identity or verification claims; external enrichment and verification are blocked.' if demo else 'Apollo may return obfuscated names. Domain search can include previous employers. Email status is a provider label, not an independent deliverability check. Account/plan permission is required. Saved/linked filters apply to the returned page only.'}

def validate(search):
    cap=capabilities(search.provider)
    unsupported=[k for k,v in search.filters.model_dump().items() if v not in (None,'',[]) and k not in cap['filters']]
    if unsupported:raise HTTPException(422,'Unsupported filters: '+', '.join(unsupported))
    if not cap['configured']:raise HTTPException(503,'Contact discovery is not configured. Use manual prospects/import, or an explicitly enabled local demo.')
    return cap

def normalized(record,enriched=False):
    org=record.get('organization') or {}
    name=record.get('name') if enriched else ' '.join(str(x) for x in [record.get('first_name'),record.get('last_name_obfuscated')] if x)
    name=name or 'Name unavailable'
    link=None
    try:
        link=linkedin(record.get('linkedin_url'))
        if link and '/in/' not in link:link=None
    except ValueError:pass
    company_link=None
    try:
        company_link=linkedin(org.get('linkedin_url'))
        if company_link and '/company/' not in company_link:company_link=None
    except ValueError:pass
    value={'name':name[:160],'name_obfuscated':not enriched,'title':record.get('title'),
        'company_name':org.get('name'),'company_domain':org.get('primary_domain') or org.get('website_url'),
        'city':record.get('city'),'country':record.get('country'),'linkedin_url':link,'company_linkedin_url':company_link,
        'source_url':link,'email_available':bool(record.get('has_email') or (enriched and record.get('email')))}
    # No personal_emails, phones/mobile/home addresses or extrapolated emails, even if returned.
    if enriched:
        address=record.get('email');status=record.get('email_status')
        if address and status not in {'extrapolated','guessed','unavailable'}:
            host=str(address).rsplit('@',1)[-1].lower()
            if host not in {'gmail.com','yahoo.com','hotmail.com','outlook.com','icloud.com','live.com','aol.com','proton.me','protonmail.com'}:value['work_email']=address
        value['provider_email_status']=status
    return Profile.model_validate(value).model_dump(mode='json')

def retry_after(value):
    try:return min(86400,max(1,int(value)))
    except (ValueError,TypeError):
        try:return min(86400,max(1,int((parsedate_to_datetime(value)-now()).total_seconds())))
        except (ValueError,TypeError,OverflowError):return 60

async def apollo(path,payload):
    c=settings()
    if not c.apollo_api_key or not c.apollo_display_allowed:raise HTTPException(503,'Apollo is not configured or licensed for display')
    try:
        async with httpx.AsyncClient(timeout=12,follow_redirects=False) as client:
            r=await client.post('https://api.apollo.io/api/v1/'+path,json=payload,headers={'x-api-key':c.apollo_api_key.get_secret_value(),'Accept':'application/json','Cache-Control':'no-cache'})
        if r.status_code==429:raise HTTPException(429,'Provider quota/rate limit reached',headers={'Retry-After':str(retry_after(r.headers.get('Retry-After')))})
        if r.status_code in {401,403}:raise HTTPException(503,'Provider account does not authorize this operation')
        if r.status_code!=200 or len(r.content)>2_000_000:raise HTTPException(502,'Provider could not complete this request')
        return r.json()
    except (httpx.HTTPError,ValueError):raise HTTPException(502,'Provider request failed or timed out; paid requests are not retried')

class Apollo:
    async def search(self,search):
        f=search.filters
        payload={'page':search.page,'per_page':search.size,'include_similar_titles':False}
        for key,value in [('person_titles',f.titles),('person_locations',[f.contact_location] if f.contact_location else []),('organization_locations',[f.company_location] if f.company_location else []),('q_organization_domains_list',[f.company_domain] if f.company_domain else []),('person_seniorities',[f.seniority] if f.seniority else []),('contact_email_status',[f.email_status] if f.email_status else [])]:
            if value:payload[key]=value
        raw=await apollo('mixed_people/api_search',payload)
        items=[]
        for r in raw.get('people',[])[:search.size]:
            try:
                if not re.fullmatch(r'[A-Za-z0-9_-]{1,200}',str(r.get('id',''))):continue
                items.append({'external_id':str(r['id']),'profile':normalized(r)})
            except (ValueError,TypeError,AttributeError):continue
        return {'items':items,'total':int(raw.get('total_entries',0))}
    async def enrich(self,external):
        raw=await apollo('people/match',{'id':external,'reveal_personal_emails':False,'reveal_phone_number':False,'run_waterfall_email':False,'run_waterfall_phone':False})
        person=raw.get('person') or {}
        if str(person.get('id'))!=external or raw.get('match_confidence') in {'low','none'}:raise HTTPException(502,'Provider did not return an unambiguous matching identity')
        try:return normalized(person,True)
        except (ValueError,TypeError,AttributeError):raise HTTPException(502,'Provider professional details failed validation')

class Demo:
    async def search(self,search):
        rows=[];f=search.filters
        for i,title in enumerate(['Campus Recruiter','Talent Acquisition Manager','HR Manager','Head of Recruitment','Founder','Hiring Manager']*5):
            p=Profile(name=f'Fictional Recruiter {i+1}',title=title,company_name=f.company_name or 'Demo Software',company_domain=f.company_domain or 'demo.example.test',city='Hyderabad',country='India',email_available=True).model_dump(mode='json')
            if f.titles and not any(t.lower() in title.lower() for t in f.titles):continue
            if f.contact_location and f.contact_location.lower() not in 'hyderabad, india':continue
            if f.company_location and f.company_location.lower() not in 'hyderabad, india':continue
            if f.function and f.function.lower() not in title.lower():continue
            if f.seniority and f.seniority.lower() not in title.lower():continue
            if f.email_available is False or f.email_status:continue
            rows.append({'external_id':f'fixture-{i+1}','profile':p})
        start=(search.page-1)*search.size
        return {'items':rows[start:start+search.size],'total':len(rows)}
    async def enrich(self,external):
        raise HTTPException(422,'Demo contacts cannot be sent for paid enrichment or verification')

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None

def verification_result(raw):
    data=raw.get('data') or {};status=str(data.get('status') or data.get('result') or 'unknown')[:80]
    result={'valid':'deliverable','deliverable':'deliverable','invalid':'undeliverable','undeliverable':'undeliverable','accept_all':'catch_all'}.get(status,'unknown')
    stamp=(data.get('verification') or {}).get('date')
    try:checked=datetime.fromisoformat(stamp.replace('Z','+00:00')) if stamp else None
    except (ValueError,AttributeError):checked=None
    return {'result':result,'provider_result':status,'checked_at':checked,'source':'https://hunter.io/email-verifier'}

class Hunter:
    async def verify(self,address):
        from urllib.parse import urlencode
        c=settings()
        if not c.hunter_api_key:raise HTTPException(503,'Hunter email verification is not configured')
        host=address.rsplit('@',1)[-1].lower()
        if host in {'example.com','example.org','example.net'} or host.endswith(('.test','.invalid','.example')):raise HTTPException(422,'Fixture/reserved addresses cannot be verified')
        # urllib avoids HTTP client URL logging of the email query. TLS is verified,
        # redirects prohibited, endpoint fixed, reads bounded, and no paid retry.
        def send():
            req=Request('https://api.hunter.io/v2/email-verifier?'+urlencode({'email':address}),headers={'X-API-KEY':c.hunter_api_key.get_secret_value(),'Accept':'application/json'})
            try:
                with build_opener(NoRedirect()).open(req,timeout=12) as response:
                    if response.status==202:return {'result':'pending','provider_result':'pending','checked_at':None,'source':None}
                    body=response.read(100001)
                    if len(body)>100000:raise ValueError()
                    return verification_result(json.loads(body))
            except HTTPError as e:
                if e.code==451:return {'result':'suppressed','provider_result':'opted_out','checked_at':None,'source':None}
                if e.code in {429,403}:raise HTTPException(429,'Verification quota/rate limit reached',headers={'Retry-After':str(retry_after(e.headers.get('Retry-After')))})
                raise HTTPException(502,'Verification provider rejected the request')
            except (URLError,TimeoutError,ValueError):raise HTTPException(502,'Verification request failed; outcome may be uncertain')
        return await asyncio.to_thread(send)
