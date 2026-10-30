"""Replaceable company provider boundary; endpoint/schema references in docs/COMPANY_DISCOVERY.md."""
import asyncio,re
from typing import Protocol
from contextlib import asynccontextmanager
network_slots=asyncio.Semaphore(2)
@asynccontextmanager
async def network_guard(budget):
    async with network_slots:
        if hasattr(budget,'guard'):
            async with budget.guard():yield
        else:yield

from uuid import UUID
from datetime import date
import httpx
from fastapi import HTTPException
from ..core import settings
from .schemas import Profile,Filters,safe_url

EMPLOYEES={'c_00001_00010':'1–10','c_00011_00050':'11–50','c_00051_00100':'51–100','c_00101_00250':'101–250','c_00251_00500':'251–500','c_00501_01000':'501–1000','c_01001_05000':'1001–5000','c_05001_10000':'5001–10000','c_10001_max':'10001+'}
LIVE_FILTERS={'keyword','country','region','city','industry','employee_range','founded_min','founded_max','funding_min','funding_max','funding_stage','funding_from','funding_to','operating_status','saved','in_companies'}
ALL_FILTERS=set(Filters.model_fields)
FIELDS=['identifier','short_description','website_url','linkedin','categories','location_identifiers','num_employees_enum','founded_on','funding_total','last_funding_type','last_funding_at','operating_status','image_url']
class Provider(Protocol):
    def capabilities(self)->dict:...
    async def search(self,filters:Filters,sort:str,size:int,cursor:str|None,budget)->dict:...
    async def details(self,id:str,budget)->dict:...

def capabilities(provider):
    demo=provider=='demo'
    return {'provider':provider,'label':'Local demo · synthetic fixtures' if demo else 'Crunchbase',
        'configured':settings().company_discovery_demo if demo else bool(settings().crunchbase_api_key and settings().crunchbase_display_allowed),
        'filters':sorted(ALL_FILTERS if demo else LIVE_FILTERS),'sorts':['relevance','name','-name'] if demo else ['relevance','rank'],
        'employee_ranges':EMPLOYEES,'reference_filters':[] if demo else ['country','region','city','industry'],
        'unavailable':{k:'Not implemented for the licensed provider schema; unavailable criteria are rejected.' for k in ALL_FILTERS-(ALL_FILTERS if demo else LIVE_FILTERS)},
        'retention_allowed':demo or settings().crunchbase_retention_allowed,'export_allowed':False,
        'notes':'Name search uses the documented identifier contains predicate. Location/industry require a selected provider identifier. Funding stage means latest round type, amount means total funding in USD, and date means latest round date. Licensed-package access is required. Saved/directory filters apply to the current provider page only.' if not demo else 'Fictional companies on example.test domains. Never live provider data.'}

def validate(filters,provider,sort):
    cap=capabilities(provider)
    active={k:v for k,v in filters.model_dump(mode='json').items() if v is not None and v!=''}
    unavailable=set(active)-set(cap['filters'])
    if unavailable:raise HTTPException(422,'Unsupported filters: '+', '.join(sorted(unavailable)))
    if sort not in cap['sorts']:raise HTTPException(422,'Sorting is unavailable for this provider')
    if provider=='demo' and filters.employee_range and filters.employee_range not in EMPLOYEES.values():raise HTTPException(422,'Select an available employee bucket; exact arbitrary intervals are not supported')
    if provider=='crunchbase':
        if filters.employee_range and filters.employee_range not in EMPLOYEES:raise HTTPException(422,'Select a documented employee range')
        for key in ['country','region','city','industry']:
            if getattr(filters,key):
                try:UUID(getattr(filters,key))
                except ValueError:raise HTTPException(422,'Select a provider identifier for '+key)
    return cap

def url(value):
    if isinstance(value,dict):value=value.get('value')
    if not isinstance(value,str):return None
    try:return safe_url(value) if value else None
    except ValueError:return None

def normalize(record):
    if not isinstance(record,dict):raise HTTPException(502,'Malformed organization record')
    p=record.get('properties',record)
    if not isinstance(p,dict):raise HTTPException(502,'Malformed organization properties')
    ident=p.get('identifier') or record.get('identifier') or {}
    if not isinstance(ident,dict):ident={}
    external=str(record.get('uuid') or ident.get('uuid') or '')
    try:UUID(external)
    except ValueError:raise HTTPException(502,'Provider returned an invalid organization identifier')
    name=ident.get('value') or p.get('name')
    if not isinstance(name,str) or not name.strip():raise HTTPException(502,'Provider returned an organization without a name')
    profile={'name':name[:200],'description':p.get('short_description'),'website':url(p.get('website_url')),'linkedin_url':url(p.get('linkedin')),'logo_url':url(p.get('image_url')),'company_type':'unknown'}
    permalink=ident.get('permalink')
    if isinstance(permalink,str) and re.fullmatch(r'[a-zA-Z0-9-]+',permalink):profile['source_url']='https://www.crunchbase.com/organization/'+permalink
    locations=p.get('location_identifiers') or []
    for item in locations if isinstance(locations,list) else []:
        if not isinstance(item,dict):continue
        key={'country':'country','region':'region','city':'city'}.get(item.get('location_type'))
        if key:profile[key]=item.get('value')
    categories=p.get('categories') or []
    if isinstance(categories,list) and categories:profile['industry']=', '.join(x['value'] for x in categories if isinstance(x,dict) and isinstance(x.get('value'),str))[:150]
    if p.get('num_employees_enum') in EMPLOYEES:profile['employee_range']=EMPLOYEES[p['num_employees_enum']]
    founded=p.get('founded_on');founded=founded.get('value') if isinstance(founded,dict) else founded
    if founded and re.match(r'^\d{4}',str(founded)):
        year=int(str(founded)[:4])
        if 1600<=year<=date.today().year:profile['founded_year']=year
    funding=p.get('funding_total')
    if isinstance(funding,dict):
        usd=funding.get('value_usd');amount=usd if type(usd) in {int,float} else funding.get('value')
        currency='USD' if type(usd) in {int,float} else funding.get('currency')
        if type(amount) in {int,float} and amount>=0:
            profile.update(funding_amount=amount,funding_currency=currency.upper() if isinstance(currency,str) and len(currency)==3 else None)
    if isinstance(p.get('last_funding_type'),str):profile['funding_stage']=p['last_funding_type']
    last=p.get('last_funding_at')
    if isinstance(last,str):
        try:profile['funding_date']=date.fromisoformat(last[:10]).isoformat()
        except ValueError:pass
    if isinstance(p.get('operating_status'),str):profile['operating_status']=p['operating_status']
    return {'external_id':external,'profile':Profile.model_validate(profile).model_dump(mode='json')}

class Crunchbase:
    base='https://api.crunchbase.com/v4/data/'
    def capabilities(self):return capabilities('crunchbase')
    async def request(self,method,path,budget,**kwargs):
        if not self.capabilities()['configured']:raise HTTPException(503,'Provider not configured. An administrator must supply the API key and confirm display rights.')
        # No arbitrary URLs, redirects, raw response logging or implicit detail/enrichment calls.
        for attempt in range(3):
            await budget()
            try:
                async with network_guard(budget):
                    async with httpx.AsyncClient(timeout=httpx.Timeout(12,connect=4),follow_redirects=False) as client:
                        response=await client.request(method,self.base+path,headers={'X-cb-user-key':settings().crunchbase_api_key.get_secret_value(),'Accept':'application/json'},**kwargs)
            except httpx.TimeoutException:
                if attempt<2:await asyncio.sleep(.25*(attempt+1));continue
                raise HTTPException(504,'Company provider timed out. Retry deliberately; no demo fallback was used.')
            except httpx.RequestError:raise HTTPException(502,'Company provider is unavailable')
            if response.status_code==429:
                retry=response.headers.get('Retry-After','60')
                # Return rather than retry before the provider's requested time, including HTTP-date values.
                raise HTTPException(429,'Provider rate limit reached. Try later.',headers={'Retry-After':retry if len(retry)<100 else '60'})
            if response.status_code in {500,502,503,504} and attempt<2:await asyncio.sleep(.25*(attempt+1));continue
            if response.status_code in {401,403}:raise HTTPException(503,'Provider credentials or package access need administrator review')
            if response.status_code>=300:raise HTTPException(502,'Provider rejected the request; review supported filters and package access')
            if len(response.content)>2_000_000:raise HTTPException(502,'Provider response exceeded the safe size limit')
            try:return response.json()
            except ValueError:raise HTTPException(502,'Provider returned invalid JSON')
    async def search(self,filters,sort,size,cursor,budget):
        validate(filters,'crunchbase',sort)
        predicates=[]
        if filters.keyword:predicates.append({'type':'predicate','field_id':'identifier','operator_id':'contains','values':[filters.keyword]})
        for key,field in [('country','location_identifiers'),('region','location_identifiers'),('city','location_identifiers'),('industry','categories'),('employee_range','num_employees_enum'),('funding_stage','last_funding_type')]:
            if getattr(filters,key):predicates.append({'type':'predicate','field_id':field,'operator_id':'includes','values':[getattr(filters,key)]})
        if filters.operating_status:
            if filters.operating_status not in {'active','closed'}:raise HTTPException(422,'Choose Active or Closed operating status')
            predicates.append({'type':'predicate','field_id':'operating_status','operator_id':'eq','values':[filters.operating_status]})
        for key,field,op in [('founded_min','founded_on','gte'),('founded_max','founded_on','lte'),('funding_from','last_funding_at','gte'),('funding_to','last_funding_at','lte'),('funding_min','funding_total','gte'),('funding_max','funding_total','lte')]:
            value=getattr(filters,key)
            if value is not None:
                if key.startswith('founded_'):value=str(value)+('-01-01' if key.endswith('min') else '-12-31')
                elif key in {'funding_min','funding_max'}:value={'value':value,'currency':'usd'}
                else:value=value.isoformat()
                predicates.append({'type':'predicate','field_id':field,'operator_id':op,'values':[value]})
        body={'field_ids':FIELDS,'query':predicates,'limit':size}
        if sort=='rank':body['order']=[{'field_id':'rank_org_company','sort':'asc'}]
        if cursor:body['after_id']=str(UUID(cursor))
        data=await self.request('POST','searches/organizations',budget,json=body)
        entities=data.get('entities')
        if not isinstance(entities,list):raise HTTPException(502,'Provider response did not contain a result list')
        if len(entities)>size:raise HTTPException(502,'Provider returned more records than the requested page limit')
        normalized=[];gaps=0
        for entity in entities[:size]:
            try:normalized.append(normalize(entity))
            except (ValueError,HTTPException):gaps+=1
        last=entities[-1].get('uuid') if entities and isinstance(entities[-1],dict) else None
        if entities:
            try:last=str(UUID(last))
            except (ValueError,TypeError):raise HTTPException(502,'Provider returned an invalid pagination cursor')
        return {'items':normalized,'next':last if len(entities)>=size else None,'total':None,'partial':gaps>0,'warnings':[str(gaps)+' malformed provider records omitted'] if gaps else []}
    async def details(self,id,budget):
        data=await self.request('GET','entities/organizations/'+str(UUID(id)),budget,params={'field_ids':','.join(FIELDS)})
        if str(data.get('uuid'))!=str(id):raise HTTPException(502,'Provider returned a different company')
        return normalize(data)
    async def references(self,kind,q,budget):
        collection={'country':'location.countries','region':'location.regions','city':'location.cities','industry':'categories'}[kind]
        data=await self.request('GET','autocompletes',budget,params={'query':q,'collection_ids':collection,'limit':10})
        result=[]
        for item in data.get('entities',[]):
            ident=item.get('identifier',{})
            try:uid=str(UUID(ident.get('uuid')))
            except (ValueError,TypeError):continue
            result.append({'id':uid,'name':ident.get('value'),'description':item.get('short_description')})
        return result

class Demo:
    def capabilities(self):return capabilities('demo')
    def records(self):
        return [{'external_id':'demo-'+str(i),'profile':Profile(name=f'Demo {name} {i:02d}',website=f'https://company-{i}.example.test',source_url=f'https://company-{i}.example.test/about',description='Fictional company for local Phase 1 review. No real funding or hiring claim.',industry=['Software','Biotechnology','Manufacturing'][i%3],country='India',region=['Telangana','Karnataka'][i%2],city=['Hyderabad','Bengaluru'][i%2],company_type=['startup','sme','enterprise'][i%3],employee_range=list(EMPLOYEES.values())[i%4],founded_year=2019+i%7,operating_status='active').model_dump(mode='json')} for i,name in enumerate(['Orbit','River','Mosaic','Cedar','Atlas','Bloom']*6,1)]
    async def search(self,filters,sort,size,cursor,budget):
        if not settings().company_discovery_demo:raise HTTPException(503,'Local demo is not enabled')
        validate(filters,'demo',sort);await budget()
        rows=self.records()
        for key,value in filters.model_dump(mode='json').items():
            if value is None or value=='' or key in {'saved','in_companies'}:continue
            field={'keyword':'name','founded_min':'founded_year','founded_max':'founded_year','funding_from':'funding_date','funding_to':'funding_date','funding_min':'funding_amount','funding_max':'funding_amount','has_website':'website'}.get(key,key)
            def matches(row):
                actual=row['profile'].get(field)
                if key=='has_website':return bool(actual)==value
                if actual is None:return False
                if key.endswith(('_min','_from')):return actual>=value
                if key.endswith(('_max','_to')):return actual<=value
                return str(value).casefold() in str(actual).casefold()
            rows=[r for r in rows if matches(r)]
        if sort in {'name','-name'}:rows.sort(key=lambda r:r['profile']['name'],reverse=sort=='-name')
        offset=int(cursor or 0)
        return {'items':rows[offset:offset+size],'next':str(offset+size) if offset+size<len(rows) else None,'total':len(rows),'partial':False,'warnings':['Synthetic fixture data · not live company data']}
    async def details(self,id,budget):
        if not settings().company_discovery_demo:raise HTTPException(503,'Local demo is not enabled')
        await budget()
        row=next((r for r in self.records() if r['external_id']==id),None)
        if not row:raise HTTPException(404,'Demo company unavailable')
        return row

def provider(name):return Demo() if name=='demo' else Crunchbase()
