import re
from datetime import datetime, timedelta, timezone
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from sqlalchemy import select, func, or_, update, delete, insert
from ..core import db
from ..models import Company, User, Student, Institution, now
from ..models import FilterPreset
from ..security import current, require, permissions
from ..student360 import service as students
from ..student360.placement_models import JobRole, Drive, Application, ApplicationStatusEvent
from .models import *
from .schemas import CompanyInput, HRInput, JobInput, DriveInput,RuleSetInput,RuleVersionInput,EvaluationInput,ShortlistInput,DriveStatusInput
from . import service as svc
from .eligibility import FIELDS, OPERATORS,bulk_facts,evaluate,validate_rule
router=APIRouter(prefix='/api/v1/operations',tags=['Placement office operations'])

@router.post('/eligibility-preview')

async def preview_criteria(data:dict,actor=Depends(require('companies.write')),session=Depends(db)):
    company=await svc.get(session,Company,data.get('company_id'),actor)
    institution=await session.get(Institution,actor.institution_id)
    custom=validate_rule(data['expression'],institution.config.get('allow_previous_rejection_filter',False))if data.get('expression')else None
    facts=await bulk_facts(session,actor.institution_id,company_id=company.id)
    from types import SimpleNamespace
    from ..lifecycle.models import PlacementPolicy,PolicyException
    from ..lifecycle.service import snapshot_policy_reasons
    policy=await session.scalar(select(PlacementPolicy).where(PlacementPolicy.institution_id==actor.institution_id).order_by(PlacementPolicy.version.desc()).limit(1))
    exceptions=(await session.scalars(select(PolicyException).where(PolicyException.policy_id==policy.id,PolicyException.student_id.in_(facts),PolicyException.expires_at>now()))).all()if policy else []
    batches=data.get('eligible_batch_ids',[])
    if not isinstance(batches,list)or len(batches)>100:raise HTTPException(422,'Choose valid academic batches')
    for batch in batches:await svc.get(session,__import__('backend.app.models',fromlist=['Batch']).Batch,batch,actor)
    results=[]
    for job_id in data.get('job_opening_ids',[]):
        opening=await svc.get(session,JobOpening,job_id,actor)
        if opening.company_id!=company.id:raise HTTPException(422,'Opening belongs to a different company')
        expression=svc.opening_rule(opening)
        if custom:expression={'op':'and','children':[expression,custom]}
        counts={'eligible':0,'ineligible':0,'pending':0}
        for record in facts.values():
            result,_=evaluate(expression,record)
            if batches and record.get('academic_batch_id')not in batches:result=False if record.get('academic_batch_id')or result is False else None
            if policy and snapshot_policy_reasons(policy,SimpleNamespace(id=None,annual_ctc=opening.fixed_compensation+opening.variable_compensation),SimpleNamespace(company_id=company.id),record,exceptions):result=False
            counts['eligible'if result is True else'ineligible'if result is False else'pending']+=1
        results.append({'job_opening_id':opening.id,'job_title':opening.job_title,'counts':counts})
    return {'items':results,'student_count':len(facts),'evaluated_at':now()}

@router.get('/eligibility-views')

async def eligibility_views(rule_version_id:str,actor=Depends(require('students.read')),session=Depends(db)):
    await svc.get(session,EligibilityRule,rule_version_id,actor)
    rows=(await session.scalars(select(FilterPreset).where(FilterPreset.institution_id==actor.institution_id,FilterPreset.user_id==actor.id,FilterPreset.filters['context'].as_string()=='eligibility',FilterPreset.filters['rule_version_id'].as_string()==rule_version_id))).all()
    return {'items':[svc.raw(row)for row in rows]}

@router.post('/eligibility-views')

async def save_eligibility_view(data:dict,actor=Depends(require('students.read')),session=Depends(db)):
    await svc.get(session,EligibilityRule,data.get('rule_version_id'),actor)
    filters=data.get('filters',{})
    if not data.get('name')or not isinstance(filters,dict)or set(filters)-{'q','department','batch','outcome','sort','expression','columns'}or any(not isinstance(value,str)or len(value)>500 for key,value in filters.items()if key not in {'expression','columns'}):raise HTTPException(422,'Invalid eligibility view')
    if filters.get('expression'):filters['expression']=validate_rule(filters['expression'],True)
    if filters.get('columns')and(not isinstance(filters['columns'],list)or set(filters['columns'])-set(FIELDS)):raise HTTPException(422,'Invalid visible columns')
    row=FilterPreset(institution_id=actor.institution_id,user_id=actor.id,name=str(data['name'])[:100],filters={**filters,'context':'eligibility','rule_version_id':data['rule_version_id']})
    session.add(row);await session.commit();return svc.raw(row)

@router.get('/catalog')

async def catalog(actor=Depends(require('companies.write')),session=Depends(db)):
    from ..models import Role,UserRole,Batch
    staff=select(UserRole.user_id).join(Role,Role.id==UserRole.role_id).where(Role.name.in_(['officer','assistant']))
    return {'eligibility_fields':FIELDS,'operators':sorted(OPERATORS),'companies':[svc.raw(r) for r in (await session.scalars(select(Company).where(Company.institution_id==actor.institution_id,Company.status!='archived').order_by(Company.name))).all()],
        'users':[{'id':r.id,'name':r.name} for r in (await session.scalars(select(User).where(User.institution_id==actor.institution_id,User.active==True,User.id.in_(staff)))).all()],
        'batches':[svc.raw(row)for row in(await session.scalars(select(Batch).where(Batch.institution_id==actor.institution_id))).all()],
        'resources':[svc.raw(r) for r in (await session.scalars(select(CalendarResource).where(CalendarResource.institution_id==actor.institution_id))).all()],
        'contacts':[svc.raw(r) for r in (await session.scalars(select(HR).where(HR.institution_id==actor.institution_id,HR.archived_at.is_(None),HR.contact_status=='active'))).all()]}

@router.get('/companies')

async def companies(q:str='',status:str='',sector:str='',location:str='',hiring_history:bool=False,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(Company).where(Company.institution_id==actor.institution_id)
    if q:
        contact=select(HR.id).where(HR.company_id==Company.id,or_(HR.full_name.ilike('%'+q+'%'),HR.official_email.ilike('%'+q+'%'))).exists()
        query=query.where(or_(Company.name.ilike('%'+q+'%'),Company.industry.ilike('%'+q+'%'),Company.headquarters.ilike('%'+q+'%'),contact))
    for key,value in [('status',status),('sector',sector)]:
        if value: query=query.where(getattr(Company,key)==value)
    if location:
        model=__import__('backend.app.models',fromlist=['COMPANY_MODELS']).COMPANY_MODELS['locations']
        query=query.where(or_(Company.headquarters.ilike('%'+location+'%'),select(model.id).where(model.company_id==Company.id,model.data['city'].as_string().ilike('%'+location+'%')).exists()))
    if hiring_history: query=query.where(select(Drive.id).where(Drive.company_id==Company.id,Drive.status=='completed').exists())
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(Company.name).offset((page-1)*size).limit(size))).all()
    ids=[row.id for row in rows]
    contacts=(await session.scalars(select(HR).where(HR.institution_id==actor.institution_id,HR.company_id.in_(ids),HR.archived_at.is_(None)).order_by(HR.is_primary.desc().nulls_last(),HR.updated_at.desc(),HR.id))).all() if ids else []
    primary={}
    for contact in contacts:primary.setdefault(contact.company_id,contact)
    return {'items':[{**svc.raw(row),'primary_hr':primary[row.id].full_name if row.id in primary else None,
        'email':primary[row.id].official_email if row.id in primary else None,
        'phone':primary[row.id].business_phone if row.id in primary else None} for row in rows],'total':total,'page':page}

async def save_company(session,actor,request,data,row=None,expected=None):
    from ..security import permissions
    can_admin='admin.write' in await permissions(session,actor)
    if data.status=='archived' and not can_admin:raise HTTPException(403,'Only officers can archive companies')
    if (row is None or 'relationship_owner_id' in data.model_fields_set) and str(data.relationship_owner_id or '')!=str(getattr(row,'relationship_owner_id',None) or '') and not can_admin:
        if str(data.relationship_owner_id or actor.id)!=actor.id:raise HTTPException(403,'Only officers can assign a different owner')
    if data.website:
        from urllib.parse import urlsplit
        supplied = data.website.strip()
        if supplied.startswith('//'): supplied = 'https:' + supplied
        if '://' not in supplied: supplied = 'https://' + supplied
        parsed = urlsplit(supplied)
        if parsed.scheme.lower() not in {'http','https'} or not parsed.hostname or '.' not in parsed.hostname or parsed.username or parsed.password or any(c.isspace() for c in supplied):
            raise HTTPException(422,'Enter a valid HTTP(S) company website')
        data=data.model_copy(update={'website':supplied})
    values=svc.values(data.model_dump(exclude_unset=row is not None))
    await svc.links(session,actor,values)
    normalized=re.sub(r'[^a-z0-9]','',data.name.casefold())
    website=(data.website if row is None or 'website' in data.model_fields_set else row.website).casefold().removeprefix('https://').removeprefix('http://').removeprefix('www.').rstrip('/')
    query=select(Company.id).where(Company.institution_id==actor.institution_id,or_(Company.normalized_name==normalized,Company.website==website) if website else Company.normalized_name==normalized)
    if row: query=query.where(Company.id!=row.id)
    if await session.scalar(query): raise HTTPException(409,'Matching company name or website already exists')
    if not normalized: raise HTTPException(422,'Company name needs letters or numbers')
    if row: await svc.version(session,row,expected)
    else:
        row=Company(institution_id=actor.institution_id,record_version=1,normalized_name=normalized)
        session.add(row)
    for key,value in values.items(): setattr(row,key,value)
    row.website=website; row.normalized_name=normalized
    if row.status=='archived': row.archived_at=now()
    await session.flush()
    session.add(RelationshipEvent(institution_id=actor.institution_id,company_id=row.id,actor_id=actor.id,event_type='company_saved',notes='Company profile saved'))
    svc.audit(session,request,actor,'company.save',row,{'fields':list(values)})
    return row

@router.post('/companies',status_code=201)

async def create_company(data:CompanyInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_company(session,actor,request,data); await session.commit(); return svc.raw(row)

@router.patch('/companies/{id}')

async def edit_company(id:UUID,data:CompanyInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_company(session,actor,request,data,await svc.get(session,Company,str(id),actor),expected_version)
    await session.commit();return svc.raw(row)

@router.get('/companies/{id}')

async def company_profile(id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,Company,str(id),actor)
    result=svc.raw(row)
    result['contacts']=[svc.raw(r) for r in (await session.scalars(select(HR).where(HR.company_id==row.id,HR.institution_id==actor.institution_id,HR.archived_at.is_(None)))).all()]
    result['jobs']=[svc.raw(r) for r in (await session.scalars(select(JobOpening).where(JobOpening.company_id==row.id,JobOpening.institution_id==actor.institution_id))).all()]
    result['drives']=[svc.raw(r) for r in (await session.scalars(select(Drive).where(Drive.company_id==row.id,Drive.institution_id==actor.institution_id))).all()]
    result['activity']=[svc.raw(r) for r in (await session.scalars(select(RelationshipEvent).where(RelationshipEvent.company_id==row.id,RelationshipEvent.institution_id==actor.institution_id).order_by(RelationshipEvent.created_at.desc()).limit(100))).all()]
    from ..student360.placement_models import Interview,Attendance,Offer
    apps=select(Application.id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.institution_id==actor.institution_id,Drive.company_id==row.id)
    result['hiring_summary']={
        'applications':await session.scalar(select(func.count()).select_from(apps.subquery())),
        'interviews_scheduled':await session.scalar(select(func.count()).select_from(Interview).where(Interview.institution_id==actor.institution_id,Interview.application_id.in_(apps),Interview.status!='cancelled')),
        'students_attended':await session.scalar(select(func.count(func.distinct(Interview.student_id))).join(Attendance,Attendance.interview_id==Interview.id).where(Interview.institution_id==actor.institution_id,Interview.application_id.in_(apps),Attendance.status.in_(['present','late']))),
        'released_offers':await session.scalar(select(func.count()).select_from(Offer).where(Offer.institution_id==actor.institution_id,Offer.application_id.in_(apps),Offer.status.in_(['released','viewed','accepted','joined']))),
        'students_joined':await session.scalar(select(func.count(func.distinct(Offer.student_id))).where(Offer.institution_id==actor.institution_id,Offer.application_id.in_(apps),Offer.status=='joined')),
    }
    return result

@router.get('/contacts')

async def contacts(q:str='',company_id:str|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(HR).where(HR.institution_id==actor.institution_id,HR.archived_at.is_(None))
    if company_id: query=query.where(HR.company_id==students.valid_id(company_id))
    if q: query=query.where(or_(HR.full_name.ilike('%'+q+'%'),HR.official_email.ilike('%'+q+'%'),HR.business_phone.ilike('%'+q+'%')))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    return {'items':[svc.raw(r) for r in (await session.scalars(query.order_by(HR.full_name).offset((page-1)*size).limit(size))).all()],'total':total}

@router.post('/companies/{id}/contacts',status_code=201)

async def add_contact(id:UUID,data:HRInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if data.assigned_owner_id and str(data.assigned_owner_id)!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers can assign another owner')
    await svc.get(session,Company,str(id),actor,True)
    if data.official_email and '@' not in data.official_email: raise HTTPException(422,'Invalid business email')
    if data.is_primary: await session.execute(update(HR).where(HR.company_id==str(id),HR.institution_id==actor.institution_id).values(is_primary=False))
    if data.assigned_owner_id:await svc.links(session,actor,{'relationship_owner_id':str(data.assigned_owner_id)})
    row=HR(institution_id=actor.institution_id,company_id=str(id),record_version=1,**svc.values(data.model_dump()))
    session.add(row);await session.flush()
    session.add(RelationshipEvent(institution_id=actor.institution_id,company_id=str(id),contact_id=row.id,actor_id=actor.id,event_type='contact_created',notes='HR contact created'))
    svc.audit(session,request,actor,'contact.create',row);await session.commit();return svc.raw(row)

@router.patch('/companies/{id}/contacts/{contact_id}')

async def edit_contact(id:UUID,contact_id:UUID,data:HRInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.get(session,Company,str(id),actor,True);row=await svc.get(session,HR,str(contact_id),actor,True)
    if row.company_id!=str(id):raise HTTPException(404,'Contact not found')
    from .crm import ContactSave,save_contact
    row=await save_contact(session,actor,request,ContactSave.model_validate({**data.model_dump(exclude_unset=True),'company_id':id,'expected_version':expected_version}),row)
    await session.commit();return svc.raw(row)

@router.post('/companies/{id}/activity',status_code=201)

async def company_activity(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.get(session,Company,str(id),actor)
    if not data.get('notes') or len(str(data['notes']))>10000:raise HTTPException(422,'Activity notes are required and limited to 10000 characters')
    if data.get('contact_id'):
        contact=await svc.get(session,HR,data['contact_id'],actor)
        if contact.company_id!=str(id):raise HTTPException(422,'Contact belongs to another company')
    row=RelationshipEvent(institution_id=actor.institution_id,company_id=str(id),contact_id=data.get('contact_id'),actor_id=actor.id,event_type=str(data.get('event_type','note'))[:40],notes=data['notes'])
    session.add(row);await session.flush();svc.audit(session,request,actor,'company.activity',row);await session.commit();return svc.raw(row)

@router.get('/company-saved-filters')

async def saved_filters(actor=Depends(require('companies.read')),session=Depends(db)):
    return {'items':[svc.raw(r)for r in(await session.scalars(select(CompanySavedFilter).where(CompanySavedFilter.institution_id==actor.institution_id,CompanySavedFilter.user_id==actor.id))).all()]}

@router.post('/company-saved-filters')

async def save_filters(data:dict,actor=Depends(require('companies.read')),session=Depends(db)):
    if not data.get('name')or not isinstance(data.get('filters'),dict)or set(data['filters'])-{'q','status','sector','location','hiring_history'}:raise HTTPException(422,'Invalid saved filter')
    row=CompanySavedFilter(institution_id=actor.institution_id,user_id=actor.id,name=str(data['name'])[:160],filters=data['filters']);session.add(row);await session.commit();return svc.raw(row)

@router.get('/jobs')

async def jobs(company_id:str|None=None,q:str='',page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(JobOpening).where(JobOpening.institution_id==actor.institution_id)
    if company_id:query=query.where(JobOpening.company_id==students.valid_id(company_id))
    if q:query=query.where(or_(JobOpening.job_title.ilike('%'+q+'%'),JobOpening.job_code.ilike('%'+q+'%')))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    return {'items':[svc.raw(row)for row in(await session.scalars(query.order_by(JobOpening.created_at.desc()).offset((page-1)*size).limit(size))).all()],'total':total}

async def save_job(session,actor,data,request,row=None,expected=None):
    values=svc.values(data.model_dump());company=await svc.get(session,Company,values['company_id'],actor)
    if company.status=='archived':raise HTTPException(409,'Archived companies cannot recruit')
    for contact_id in values['hr_contact_ids']:
        from .crm import check_company_contact
        await check_company_contact(session,actor,company.id,contact_id)
    for course_id in values['eligible_degree_programs']:await students.get(session,__import__('backend.app.models',fromlist=['Course']).Course,course_id,actor)
    from ..student360.documents import DOCUMENT_TYPES
    if set(values['required_documents'])-set(DOCUMENT_TYPES):raise HTTPException(422,'Unknown required document type')
    if row:
        linked=await session.scalar(select(JobRole.id).where(JobRole.job_opening_id==row.id).limit(1))
        if linked:raise HTTPException(409,'Linked job requirements are immutable; clone the opening and publish a new criteria version')
        await svc.version(session,row,expected)
        await session.execute(delete(JobLocation).where(JobLocation.job_opening_id==row.id));await session.execute(delete(JobSkill).where(JobSkill.job_opening_id==row.id))
    else:
        row=JobOpening(institution_id=actor.institution_id);session.add(row)
    locations=values.pop('locations');required=values.pop('required_skills');preferred=values.pop('preferred_skills')
    base_fields={'company_id','job_title','job_code','description','employment_type','work_arrangement','fixed_compensation','variable_compensation','currency','service_agreement','vacancies','application_deadline','recruitment_process','required_documents','status'}
    row.requirements=svc.jsonable({key:value for key,value in values.items()if key not in base_fields}|{'required_skills':required,'preferred_skills':preferred})
    for key in base_fields:setattr(row,key,values[key])
    await session.flush()
    session.add_all([JobLocation(institution_id=actor.institution_id,job_opening_id=row.id,city=city)for city in locations])
    session.add_all([JobSkill(institution_id=actor.institution_id,job_opening_id=row.id,name=name,required=is_required)for names,is_required in [(required,True),(preferred,False)]for name in names])
    svc.audit(session,request,actor,'job.save',row);return row

@router.post('/jobs',status_code=201)

async def create_job(data:JobInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_job(session,actor,data,request);await session.commit();return svc.raw(row)

@router.patch('/jobs/{id}')

async def edit_job(id:UUID,data:JobInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_job(session,actor,data,request,await svc.get(session,JobOpening,str(id),actor),expected_version);await session.commit();return svc.raw(row)

@router.get('/drives')

async def drives(status:str='',company_id:str|None=None,q:str=Query('',max_length=200),page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(Drive).where(Drive.institution_id==actor.institution_id)
    if status:query=query.where(Drive.status==status)
    if company_id:query=query.where(Drive.company_id==students.valid_id(company_id))
    if q:
        term='%'+q.replace('\\','\\\\').replace('%','\\%').replace('_','\\_')+'%'
        query=query.where(or_(Drive.title.ilike(term,escape='\\'),select(Company.id).where(Company.id==Drive.company_id,Company.institution_id==actor.institution_id,Company.name.ilike(term,escape='\\')).exists()))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    return {'items':[svc.raw(row)for row in(await session.scalars(query.order_by(Drive.scheduled_at.desc()).offset((page-1)*size).limit(size))).all()],'total':total}

@router.post('/drives',status_code=201)

async def create_drive(data:DriveInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    values=svc.values(data.model_dump());await svc.links(session,actor,values,values['company_id'])
    company=await svc.get(session,Company,values['company_id'],actor)
    if company.status=='archived':raise HTTPException(409,'Archived companies cannot recruit')
    row=Drive(institution_id=actor.institution_id,created_by=actor.id,updated_by=actor.id,record_version=1,**values)
    session.add(row);await session.flush();svc.audit(session,request,actor,'drive.create',row);await session.commit();return svc.raw(row)

@router.post('/drives/wizard',status_code=201)

async def drive_wizard(data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if data.get('publish')and not await students.is_officer(session,actor):raise HTTPException(403,'Only officers approve and publish drives; assistants may save drafts')
    from pydantic import ValidationError
    try: parsed=DriveInput.model_validate(data.get('drive'))
    except ValidationError:raise HTTPException(422,'Check all company, contact and schedule fields')
    values=svc.values(parsed.model_dump());await svc.links(session,actor,values,values['company_id'])
    company=await svc.get(session,Company,values['company_id'],actor)
    if company.status=='archived':raise HTTPException(409,'Archived companies cannot recruit')
    if not data.get('job_opening_ids'):raise HTTPException(422,'Choose at least one job opening')
    if data.get('publish')and not values.get('hr_contact_id'):raise HTTPException(422,'Choose an HR contact before publication')
    if data.get('publish')and values['application_end']<=now():raise HTTPException(422,'Application deadline already passed')
    row=Drive(institution_id=actor.institution_id,created_by=actor.id,updated_by=actor.id,record_version=1,**values)
    session.add(row);await session.flush()
    for job_id in dict.fromkeys(data['job_opening_ids']):
        opening=await svc.get(session,JobOpening,job_id,actor)
        if opening.company_id!=company.id:raise HTTPException(422,'A selected opening belongs to another company')
        if data.get('publish'):
            if opening.application_deadline.replace(tzinfo=timezone.utc)<=now()or opening.status in {'closed','archived'}:
                raise HTTPException(422,'A selected job opening is closed or its deadline has passed')
            opening.status='open'
        role=JobRole(institution_id=actor.institution_id,drive_id=row.id,job_opening_id=opening.id,title=opening.job_title,annual_ctc=opening.fixed_compensation+opening.variable_compensation)
        session.add(role);await session.flush()
        rule_set=RuleSet(institution_id=actor.institution_id,name=opening.job_title+' criteria',company_id=company.id,job_role_id=role.id,created_by=actor.id)
        session.add(rule_set);await session.flush()
        expression=svc.opening_rule(opening)
        if data.get('expression'):expression={'op':'and','children':[expression,data['expression']]}
        await svc.save_rule(session,actor,rule_set,expression)
    if data.get('publish'):
        row.status='published';row.published_by=actor.id;row.published_at=now();row.approved_by=actor.id;row.approved_at=row.published_at
        for previous,target in [('draft','approved'),('approved','published')]:session.add(DriveStatusEvent(institution_id=actor.institution_id,drive_id=row.id,previous_status=previous,status=target,actor_id=actor.id))
    svc.audit(session,request,actor,'drive.wizard',row,{'published':bool(data.get('publish'))});await session.commit();return svc.raw(row)

@router.patch('/drives/{id}')

async def edit_drive(id:UUID,data:DriveInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Drive,str(id),actor)
    if row.status not in {'draft','scheduled','postponed'}:raise HTTPException(409,'Approved or published drive details are locked; use calendar rescheduling')
    values=svc.values(data.model_dump());await svc.links(session,actor,values,values['company_id'])
    if values['company_id']!=row.company_id:raise HTTPException(422,'Create a separate drive for a different company')
    await svc.version(session,row,expected_version)
    for key,value in values.items():setattr(row,key,value)
    row.updated_by=actor.id;svc.audit(session,request,actor,'drive.update',row);await session.commit();return svc.raw(row)

@router.post('/drives/{id}/roles',status_code=201)

async def attach_role(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    drive=await svc.get(session,Drive,str(id),actor,True)
    if drive.status not in {'draft','scheduled'}:raise HTTPException(409,'Job roles cannot change after publication')
    opening=await svc.get(session,JobOpening,data.get('job_opening_id'),actor)
    if opening.company_id!=drive.company_id:raise HTTPException(422,'Job opening belongs to a different company')
    if await session.scalar(select(JobRole.id).where(JobRole.drive_id==drive.id,JobRole.job_opening_id==opening.id)):raise HTTPException(409,'This job opening is already attached')
    row=JobRole(institution_id=actor.institution_id,drive_id=drive.id,job_opening_id=opening.id,title=opening.job_title,annual_ctc=opening.fixed_compensation+opening.variable_compensation)
    session.add(row);await session.flush()
    rule_set=RuleSet(institution_id=actor.institution_id,name=opening.job_title+' criteria',company_id=drive.company_id,job_role_id=row.id,created_by=actor.id)
    session.add(rule_set);await session.flush();await svc.save_rule(session,actor,rule_set,svc.opening_rule(opening))
    svc.audit(session,request,actor,'drive.role.add',row);await session.commit();return svc.raw(row)

TRANSITIONS={'draft':{'scheduled','approved','cancelled'},'scheduled':{'approved','published','cancelled'},'approved':{'published','cancelled'},'published':{'applications_open','cancelled'},'applications_open':{'applications_closed','cancelled'},'applications_closed':{'in_progress','cancelled'},'in_progress':{'completed','cancelled'},'completed':{'archived'},'cancelled':{'archived'},'archived':set()}
for _state in ['scheduled','approved','published','applications_open','applications_closed']:
    TRANSITIONS[_state].add('postponed')
TRANSITIONS['postponed']={'scheduled','cancelled'}

@router.post('/drives/{id}/status')

async def drive_status(id:UUID,data:DriveStatusInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    data=data.model_dump(mode='json')
    row=await svc.get(session,Drive,str(id),actor,True);target=data.get('status')
    if target in {'approved','published','cancelled','postponed'}and not await students.is_officer(session,actor):raise HTTPException(403,'Drive approval, publication, postponement and cancellation require a Placement Officer')
    if (target=='postponed' or row.status=='postponed') and not str(data.get('reason') or '').strip():raise HTTPException(422,'Record postponement or reconfirmation reason')
    if target not in TRANSITIONS.get(row.status,set()):raise HTTPException(409,'Invalid drive status transition')
    await svc.version(session,row,data.get('expected_version'))
    roles=(await session.scalars(select(JobRole).where(JobRole.drive_id==row.id))).all()
    if target in {'approved','published','applications_open'}:
        if not roles:raise HTTPException(422,'Add at least one job role before publication')
        if row.application_end.replace(tzinfo=timezone.utc)<=now():raise HTTPException(422,'Application deadline has already passed')
        if not row.hr_contact_id:raise HTTPException(422,'Select an HR contact before publication')
        for role in roles:
            await svc.latest_rule(session,actor,role.id)
            opening=await svc.get(session,JobOpening,role.job_opening_id,actor)
            if not opening.recruitment_process.strip():raise HTTPException(422,'Define the recruitment process before approval/publication')
            if opening.application_deadline.replace(tzinfo=timezone.utc)<=now()or opening.status in {'closed','archived'}:raise HTTPException(422,'A job opening is closed or expired')
            opening.status='open'
    if target=='cancelled'and not str(data.get('reason') or '').strip():raise HTTPException(422,'Cancellation reason required')
    if row.status=='postponed' and target=='scheduled':
        if row.scheduled_at.replace(tzinfo=timezone.utc)<=now() or row.application_end.replace(tzinfo=timezone.utc)<=now():raise HTTPException(422,'Update the postponed drive schedule and registration deadline before reopening')
        await svc.links(session,actor,svc.raw(row),row.company_id)
    previous=row.status;row.status=target;row.updated_by=actor.id
    if target=='approved':row.approved_by=actor.id;row.approved_at=now()
    if target=='published':row.published_by=actor.id;row.published_at=now();row.approved_by=actor.id;row.approved_at=row.published_at
    if target=='cancelled':row.cancelled_by=actor.id;row.cancel_reason=str(data['reason'])[:2000]
    if target in {'cancelled','postponed'}:
        await svc.lock_calendar(session,actor)
        await session.execute(update(CalendarEvent).where(CalendarEvent.drive_id==row.id,CalendarEvent.institution_id==actor.institution_id).values(status='cancelled'))
        from ..student360.placement_models import Interview
        application_ids=select(Application.id).join(JobRole,JobRole.id==Application.job_role_id).where(JobRole.drive_id==row.id,Application.institution_id==actor.institution_id)
        await session.execute(update(Interview).where(Interview.application_id.in_(application_ids),Interview.institution_id==actor.institution_id,Interview.status=='scheduled').values(status='cancelled',record_version=Interview.record_version+1))
        if target=='postponed':row.approved_by=None;row.approved_at=None
    session.add(DriveStatusEvent(institution_id=actor.institution_id,drive_id=row.id,previous_status=previous,status=target,actor_id=actor.id))
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=row.id,actor_id=actor.id,event_type='status_changed',detail={'previous':previous,'status':target,'reason':data.get('reason')}))
    if target in {'published','applications_open','applications_closed','cancelled','postponed'}:
        from ..lifecycle.service import notify
        notify(session,actor,'drive.'+target,row,{'drive_id':row.id,'audience':'eligible'if target in {'published','applications_open'}else'applicants','reason':data.get('reason')})
    svc.audit(session,request,actor,'drive.status',row,{'from':previous,'to':target});await session.commit();return svc.raw(row)

@router.get('/drives/{id}')

async def drive_detail(id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,Drive,str(id),actor);result=svc.raw(row)
    result['company']=svc.raw(await svc.get(session,Company,row.company_id,actor));result['roles']=[]
    for role in(await session.scalars(select(JobRole).where(JobRole.drive_id==row.id))).all():
        item=svc.raw(role);item['opening']=svc.raw(await svc.get(session,JobOpening,role.job_opening_id,actor))
        rule=await session.scalar(select(EligibilityRule).where(EligibilityRule.job_role_id==role.id).order_by(EligibilityRule.version.desc()).limit(1))
        item['rule']=svc.raw(rule)if rule else None;result['roles'].append(item)
    result['status_history']=[svc.raw(event)for event in(await session.scalars(select(DriveStatusEvent).where(DriveStatusEvent.drive_id==row.id).order_by(DriveStatusEvent.created_at))).all()]
    handoff=await session.scalar(select(DriveEvent).where(DriveEvent.institution_id==actor.institution_id,DriveEvent.drive_id==row.id,DriveEvent.event_type=='outreach.handoff').order_by(DriveEvent.created_at).limit(1))
    result['outreach_context']=handoff.detail if handoff else None
    result['allowed_transitions']=sorted(TRANSITIONS.get(row.status,set()))
    from .crm import present
    return await present(session,actor,result)

@router.get('/rule-sets')

async def rule_sets(actor=Depends(require('companies.write')),session=Depends(db)):
    return {'items':[svc.raw(row)for row in(await session.scalars(select(RuleSet).where(RuleSet.institution_id==actor.institution_id).order_by(RuleSet.created_at.desc()))).all()]}

@router.post('/rule-sets',status_code=201)

async def create_rule_set(data:RuleSetInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    data=data.model_dump(mode='json')
    if not data.get('name')or len(str(data['name']))>160:raise HTTPException(422,'Criteria name required')
    company_id=data.get('company_id');role_id=data.get('job_role_id')
    if company_id:await svc.get(session,Company,company_id,actor)
    if role_id:
        role=await svc.get(session,JobRole,role_id,actor)
        drive=await svc.get(session,Drive,role.drive_id,actor)
        if company_id and drive.company_id!=company_id:raise HTTPException(422,'Job role belongs to a different company')
        company_id=drive.company_id
    row=RuleSet(institution_id=actor.institution_id,name=data['name'],company_id=company_id,job_role_id=role_id,is_template=data.get('is_template',False),created_by=actor.id)
    session.add(row);await session.flush()
    rule=await svc.save_rule(session,actor,row,data.get('expression'),data.get('draft',False));svc.audit(session,request,actor,'rules.create',rule);await session.commit();return {'rule_set':svc.raw(row),'version':svc.raw(rule)}

@router.get('/rule-sets/{id}/versions')

async def versions(id:UUID,actor=Depends(require('companies.write')),session=Depends(db)):
    ruleset=await svc.get(session,RuleSet,str(id),actor)
    rows=(await session.scalars(select(EligibilityRule).where(EligibilityRule.rule_set_id==str(id)).order_by(EligibilityRule.version.desc()))).all()
    authors=dict((await session.execute(select(User.id,User.name).where(User.id.in_([row.created_by for row in rows]),User.institution_id==actor.institution_id))).all())
    return {'rule_set':svc.raw(ruleset),'items':[{**svc.raw(row),'author_name':authors.get(row.created_by,'Legacy record')}for row in rows]}

@router.post('/rule-sets/{id}/versions',status_code=201)

async def new_rule_version(id:UUID,data:RuleVersionInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    data=data.model_dump(mode='json')
    rule_set=await svc.get(session,RuleSet,str(id),actor,True)
    expression=data.get('expression');restored=None
    if data.get('restore_version_id'):
        old=await svc.get(session,EligibilityRule,data['restore_version_id'],actor)
        if old.rule_set_id!=rule_set.id:raise HTTPException(422,'Restore source belongs to another rule set')
        expression=old.expression;restored=old.id
    rule=await svc.save_rule(session,actor,rule_set,expression,data.get('draft',False),restored)
    if not rule.draft and rule_set.job_role_id:await svc.run_evaluation(session,actor,rule)
    svc.audit(session,request,actor,'rules.version',rule,{'version':rule.version,'restored_from':restored});await session.commit();return svc.raw(rule)

@router.post('/rule-versions/{id}/evaluate')

async def evaluate_students(id:UUID,data:EvaluationInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    data=data.model_dump(mode='json')
    rule=await svc.get(session,EligibilityRule,str(id),actor)
    ids=[students.valid_id(value)for value in data['student_ids']]if data.get('student_ids')else None
    rows=await svc.run_evaluation(session,actor,rule,ids,persist=not data.get('preview_only',False))
    svc.audit(session,request,actor,'eligibility.evaluate',rule,{'count':len(rows),'preview':data.get('preview_only',False)})
    await session.commit()
    counts={key:sum(row['outcome']==key for row in rows)for key in ['eligible','ineligible','pending']}
    return {'counts':counts,'rule_version_id':rule.id,'rule_version':rule.version,'evaluated_at':now(),'total':len(rows)}

@router.get('/rule-versions/{id}/students')

async def evaluated_students(id:UUID,outcome:str='',q:str='',department:str='',batch:str='',sort:str='name',filter:str='',page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('students.read')),session=Depends(db)):
    rule=await svc.get(session,EligibilityRule,str(id),actor)
    ranked=select(Evaluation.id.label('id'),func.row_number().over(partition_by=Evaluation.student_id,order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.rule_id==rule.id,Evaluation.institution_id==actor.institution_id).subquery()
    query=select(Evaluation).join(ranked,Evaluation.id==ranked.c.id).where(ranked.c.rank==1)
    population=(await session.execute(select(Evaluation.outcome,func.count()).join(ranked,Evaluation.id==ranked.c.id).where(ranked.c.rank==1).group_by(Evaluation.outcome))).all()
    if outcome:query=query.where(Evaluation.outcome==outcome)
    if q:query=query.where(or_(Evaluation.facts['name'].as_string().ilike('%'+q+'%'),Evaluation.facts['roll_number'].as_string().ilike('%'+q+'%')))
    if department:query=query.where(Evaluation.facts['department'].as_string()==department)
    if batch:query=query.where(Evaluation.facts['graduation_year'].as_string()==batch)
    from ..lifecycle.filters import expression_filter,parse_filter
    from sqlalchemy import cast,Numeric
    expression=parse_filter(filter)
    if expression:query=query.where(expression_filter(Evaluation.facts,expression))
    sort_keys=sort.split(',')
    if len(sort_keys)>5 or any(key.lstrip('-')not in {'name','roll_number','degree_cgpa','department','class10_percentage','class12_percentage','active_backlogs'}for key in sort_keys):raise HTTPException(422,'Invalid sort column')
    ordering=[]
    for key in sort_keys:
        column=Evaluation.facts[key.lstrip('-')].as_string()
        if key.lstrip('-')in {'degree_cgpa','class10_percentage','class12_percentage','active_backlogs'}:column=cast(column,Numeric)
        ordering.append(column.desc().nulls_last()if key.startswith('-')else column.asc().nulls_last())
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(*ordering,Evaluation.student_id).offset((page-1)*size).limit(size))).all()
    return {'items':[svc.raw(row)for row in rows],'total':total,'page':page,'rule_version_id':rule.id,'population_counts':dict(population)}

@router.post('/rule-versions/{id}/compare')

async def compare_students(id:UUID,data:EvaluationInput,actor=Depends(require('students.read')),session=Depends(db)):
    await svc.get(session,EligibilityRule,str(id),actor)
    ids=[str(value)for value in data.student_ids or []]
    if not 2<=len(set(ids))<=6:raise HTTPException(422,'Select 2–6 students for comparison')
    ranked=select(Evaluation.id.label('id'),func.row_number().over(partition_by=Evaluation.student_id,order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.rule_id==str(id),Evaluation.institution_id==actor.institution_id,Evaluation.student_id.in_(ids)).subquery()
    rows=(await session.scalars(select(Evaluation).join(ranked,Evaluation.id==ranked.c.id).where(ranked.c.rank==1))).all()
    if len(rows)!=len(set(ids)):raise HTTPException(404,'Some selected evaluations were not found')
    return {'items':[svc.raw(row)for row in rows]}

@router.get('/shortlists')

async def shortlists(page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.write')),session=Depends(db)):
    query=select(Shortlist).where(Shortlist.institution_id==actor.institution_id)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    return {'items':[svc.raw(row)for row in(await session.scalars(query.order_by(Shortlist.created_at.desc()).offset((page-1)*size).limit(size))).all()],'total':total,'page':page}

@router.post('/shortlists',status_code=201)

async def create_shortlist(data:ShortlistInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    data=data.model_dump(mode='json')
    role=await svc.get(session,JobRole,data.get('job_role_id'),actor);rule=await svc.get(session,EligibilityRule,data.get('rule_version_id'),actor)
    if rule.job_role_id!=role.id:raise HTTPException(422,'Rule version does not belong to this job role')
    if not data.get('name'):raise HTTPException(422,'Shortlist name required')
    row=Shortlist(record_version=1,institution_id=actor.institution_id,name=str(data['name'])[:160],job_role_id=role.id,rule_version_id=rule.id,created_by=actor.id,finalized=data.get('finalized',False))
    session.add(row);await session.flush()
    ids=[students.valid_id(value)for value in data['student_ids']]if data.get('student_ids')else None
    evaluated=await svc.run_evaluation(session,actor,rule,ids)
    eligible=[item for item in evaluated if item['outcome']=='eligible']
    filters=data.get('filters',{})
    if set(filters)-{'q','department','batch','expression'}:raise HTTPException(422,'Unknown shortlist filter')
    if filters.get('expression'):
        expression=validate_rule(filters['expression'],True)
        eligible=[item for item in eligible if evaluate(expression,item['facts'])[0]is True]
    if filters.get('q'):eligible=[item for item in eligible if filters['q'].casefold()in item['facts']['name'].casefold()or filters['q'].casefold()in item['facts']['roll_number'].casefold()]
    if filters.get('department'):eligible=[item for item in eligible if item['facts']['department']==filters['department']]
    if filters.get('batch'):eligible=[item for item in eligible if str(item['facts']['graduation_year'])==str(filters['batch'])]
    if ids and len(eligible)!=len(set(ids)):raise HTTPException(422,'Some selected students are missing, unverified or ineligible')
    members=[{'institution_id':actor.institution_id,'shortlist_id':row.id,'student_id':item['student_id'],'evaluation_id':item['id']}for item in eligible]
    for offset in range(0,len(members),1000):await session.execute(insert(ShortlistMember),members[offset:offset+1000])
    session.add(ShortlistEvent(institution_id=actor.institution_id,shortlist_id=row.id,actor_id=actor.id,action='create',detail={'members':len(eligible),'finalized':row.finalized}))
    svc.audit(session,request,actor,'shortlist.create',row,{'members':len(eligible),'rule_version':rule.version});await session.commit();return {**svc.raw(row),'member_count':len(eligible)}

@router.get('/shortlists/{id}')

async def shortlist_detail(id:UUID,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Shortlist,str(id),actor)
    if row.match_run_id:
        from ..matching.service import access
        await access(session,actor)
    query=select(ShortlistMember,Evaluation).join(Evaluation,Evaluation.id==ShortlistMember.evaluation_id).where(ShortlistMember.shortlist_id==row.id,ShortlistMember.institution_id==actor.institution_id,Evaluation.institution_id==actor.institution_id)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    members=(await session.execute(query.order_by(ShortlistMember.created_at,ShortlistMember.id).offset((page-1)*size).limit(size))).all()
    from ..student360.contact_summary import summaries
    contacts=await summaries(session,actor,[member.student_id for member,_ in members])
    return {**svc.raw(row),'members':[{**svc.raw(member),'evaluation':{**svc.raw(evaluation),'facts':{**evaluation.facts,**contacts.get(member.student_id,{})}}}for member,evaluation in members],'member_total':total,'page':page}

@router.post('/shortlists/{id}/members/{student_id}/remove')

async def remove_member(id:UUID,student_id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Shortlist,str(id),actor,True)
    if row.match_run_id:raise HTTPException(409,'Use the requirement matching workspace to preserve snapshot/version and selection history')
    if row.finalized:raise HTTPException(409,'Finalized shortlist is immutable; create a new shortlist version')
    member=await session.scalar(select(ShortlistMember).where(ShortlistMember.shortlist_id==row.id,ShortlistMember.student_id==str(student_id)))
    if not member:raise HTTPException(404,'Member not found')
    if not data.get('reason'):raise HTTPException(422,'Removal reason required')
    row.record_version=(row.record_version or 1)+1
    session.add(ShortlistEvent(institution_id=actor.institution_id,shortlist_id=row.id,actor_id=actor.id,action='remove',detail={'student_id':str(student_id),'reason':str(data['reason'])[:500]}))
    member.removed=True;member.removal_reason=str(data['reason'])[:500];svc.audit(session,request,actor,'shortlist.remove',member);await session.commit();return {'ok':True}

@router.get('/opportunities')
async def opportunities(page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),q:str=Query('',max_length=200),view:str=Query('all',pattern='^(all|eligible|applied|incomplete|active|upcoming|closed|drafts)$'),company_id:str=Query('',max_length=36),location:str=Query('',max_length=120),mode:str=Query('',pattern='^(|on_campus|off_campus|hybrid|virtual|online)$'),status:str=Query('',pattern='^(|active|upcoming|closed)$'),actor=Depends(current),session=Depends(db)):
    from collections import defaultdict
    from ..lifecycle.models import PlacementPolicy,PolicyException
    owner=await session.scalar(select(Student).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id))
    if not owner:raise HTTPException(403,'A linked student account is required')
    if owner.status!='active':raise HTTPException(403,'Only active students may access recruitment opportunities')
    query=select(JobRole,Drive,JobOpening,Company).join(Drive,Drive.id==JobRole.drive_id).join(JobOpening,JobOpening.id==JobRole.job_opening_id).join(Company,Company.id==Drive.company_id).where(Drive.institution_id==actor.institution_id,JobRole.institution_id==actor.institution_id,Company.institution_id==actor.institution_id,JobOpening.institution_id==actor.institution_id,Drive.status.in_(['published','applications_open','applications_closed','in_progress','completed']))
    rows=(await session.execute(query.order_by(Drive.scheduled_at.desc(),JobRole.id))).all()
    if not rows:return {'items':[],'total':0,'page':page,'counts':dict.fromkeys(['all','eligible','applied','incomplete','active','upcoming','closed','drafts'],0),'summary':dict.fromkeys(['total','active','applications','shortlisted','offers'],0),'filter_options':{'companies':[],'locations':[],'modes':[]}}
    ids=[row[0].id for row in rows]
    rules=(await session.scalars(select(EligibilityRule).where(EligibilityRule.job_role_id.in_(ids),EligibilityRule.institution_id==actor.institution_id,EligibilityRule.draft==False).order_by(EligibilityRule.version.desc()))).all()
    latest={}
    for rule in rules:latest.setdefault(rule.job_role_id,rule)
    locations=defaultdict(list)
    for job_location in(await session.scalars(select(JobLocation).where(JobLocation.job_opening_id.in_([row[2].id for row in rows]),JobLocation.institution_id==actor.institution_id))).all():locations[job_location.job_opening_id].append(job_location.city)
    apps=(await session.execute(select(Application,Drive.company_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.student_id==owner.id,Application.institution_id==actor.institution_id).order_by(Application.applied_at))).all()
    application_by_role={app.job_role_id:app for app,_ in apps};history=defaultdict(list)
    for app,app_company_id in apps:history[app_company_id].append(app)
    facts=await bulk_facts(session,actor.institution_id,[owner.id])
    policy=await session.scalar(select(PlacementPolicy).where(PlacementPolicy.institution_id==actor.institution_id).order_by(PlacementPolicy.version.desc()).limit(1))
    exceptions=(await session.scalars(select(PolicyException).where(PolicyException.policy_id==policy.id,PolicyException.student_id==owner.id,PolicyException.institution_id==actor.institution_id,PolicyException.expires_at>now()))).all()if policy else []
    result=[];counts=dict.fromkeys(['all','eligible','applied','incomplete','active','upcoming','closed','drafts'],0)
    companies={};available_locations=set();available_modes=set();instant=now()
    for role,drive,opening,company in rows:
        rule=latest.get(role.id)
        if not rule:continue
        previous=history[company.id];record={**facts[owner.id],'previous_participation':len(previous),'previous_rejections':sum(app.status=='rejected'for app in previous),'application_status':previous[-1].status if previous else'not_applied','previous_application_at':previous[-1].applied_at.isoformat()if previous else None}
        evaluated=(await svc.run_evaluation(session,actor,rule,persist=False,facts_override={owner.id:record},context=(role,drive,policy,exceptions)))[0]
        application=application_by_role.get(role.id)
        counts['all']+=1;counts['eligible']+=int(evaluated['outcome']=='eligible');counts['incomplete']+=int(evaluated['outcome']=='pending');counts['applied']+=int(application is not None)
        starts=drive.application_start if drive.application_start.tzinfo else drive.application_start.replace(tzinfo=timezone.utc)
        ends=drive.application_end if drive.application_end.tzinfo else drive.application_end.replace(tzinfo=timezone.utc)
        window='active' if drive.status in {'published','applications_open'} and starts<=instant<ends else 'upcoming' if drive.status in {'published','applications_open'} and instant<starts else 'closed'
        counts[window]+=1;companies[company.id]=company.name;available_locations.update(locations[opening.id]);available_modes.add(drive.mode)
        if view in {'active','upcoming','closed','drafts'} and view!=window:continue
        if view=='eligible'and evaluated['outcome']!='eligible'or view=='applied'and not application or view=='incomplete'and evaluated['outcome']!='pending':continue
        if status and status!=window or company_id and company.id!=company_id or mode and drive.mode!=mode or location and location not in locations[opening.id]:continue
        if q and q.casefold() not in ' '.join([company.name,role.title,opening.description or '',*locations[opening.id],str(opening.requirements or {})]).casefold():continue
        result.append({'opportunity_status':window,'application_status':application.status if application else None,'job_role':svc.raw(role),'drive':{key:value for key,value in svc.raw(drive).items()if key in {'id','company_id','title','description','academic_year','mode','venue','meeting_url','application_start','application_end','scheduled_at','status'}},'opening':svc.raw(opening),'company':{key:getattr(company,key)for key in ['id','name','website','industry','headquarters','company_size']},'locations':locations[opening.id],'eligibility':evaluated,'criteria':rule.expression,'rule_version_id':rule.id})
    result.sort(key=lambda item:{'active':0,'upcoming':1,'closed':2}[item['opportunity_status']])
    from ..student360.placement_models import Offer
    own_apps=[app.id for app,_ in apps if app.job_role_id in ids]
    offers=await session.scalar(select(func.count()).select_from(Offer).where(Offer.institution_id==actor.institution_id,Offer.student_id==owner.id,Offer.application_id.in_(own_apps),Offer.status.in_(['released','viewed','accepted','joined']))) if own_apps else 0
    return {'items':result[(page-1)*size:page*size],'total':len(result),'page':page,'counts':counts,
        'summary':{'total':counts['all'],'active':counts['active'],'applications':len(own_apps),'shortlisted':sum(app.status=='shortlisted' for app,_ in apps if app.job_role_id in ids),'offers':offers},
        'filter_options':{'companies':[{'id':key,'name':value}for key,value in sorted(companies.items(),key=lambda item:item[1])],'locations':sorted(available_locations),'modes':sorted(available_modes)}}

@router.post('/job-roles/{id}/apply',status_code=201)

async def apply(id:UUID,request:Request,data:dict|None=None,actor=Depends(current),session=Depends(db)):
    owner=await session.scalar(select(Student).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id).with_for_update())
    if not owner:raise HTTPException(403,'A linked student account is required')
    if owner.status!='active':raise HTTPException(403,'Only active students can apply')
    key=(data or {}).get('idempotency_key')
    if key is not None:
        if not isinstance(key,str)or not 8<=len(key)<=128:raise HTTPException(422,'Idempotency key must contain 8–128 characters')
        prior=await session.scalar(select(Application).where(Application.student_id==owner.id,Application.submission_key==key))
        if prior:
            if prior.job_role_id!=str(id):raise HTTPException(409,'Idempotency key was already used for another role')
            return svc.raw(prior)
    role=await svc.get(session,JobRole,str(id),actor);drive=await svc.get(session,Drive,role.drive_id,actor,True);opening=await svc.get(session,JobOpening,role.job_opening_id,actor)
    if drive.eligible_batch_ids and owner.batch_id not in drive.eligible_batch_ids:raise HTTPException(422,'This drive does not recruit your academic batch')
    from ..lifecycle.service import enforce_policy
    await enforce_policy(session,actor,owner.id,role)
    if drive.status not in {'published','applications_open'}or not drive.application_start.replace(tzinfo=timezone.utc)<=now()<=min(drive.application_end.replace(tzinfo=timezone.utc),opening.application_deadline.replace(tzinfo=timezone.utc)):
        raise HTTPException(409,'Applications are not open or the deadline has passed')
    if await session.scalar(select(Application.id).where(Application.student_id==owner.id,Application.job_role_id==role.id)):
        raise HTTPException(409,'You already applied for this drive role')
    rule=await svc.latest_rule(session,actor,role.id);evaluation=(await svc.run_evaluation(session,actor,rule,[owner.id]))[0]
    if evaluation['outcome']!='eligible':raise HTTPException(422,{'message':'Application requires verified eligibility','status':evaluation['outcome'],'reasons':evaluation['reasons']})
    if now()>min(drive.application_end.replace(tzinfo=timezone.utc),opening.application_deadline.replace(tzinfo=timezone.utc)):raise HTTPException(409,'Application deadline passed during validation')
    row=Application(submission_key=key,institution_id=actor.institution_id,student_id=owner.id,job_role_id=role.id,status='submitted',applied_at=now(),eligibility_evaluation_id=evaluation['id'])
    session.add(row);await session.flush();session.add(ApplicationStatusEvent(institution_id=actor.institution_id,application_id=row.id,status='submitted',actor_id=actor.id))
    from ..lifecycle.service import notify
    notify(session,actor,'application.submitted',row,{'student_id':owner.id})
    svc.audit(session,request,actor,'application.submit',row,{'rule_version':rule.version});await session.commit();return svc.raw(row)

@router.get('/applications')

async def applications(actor=Depends(current),session=Depends(db)):
    allowed=await __import__('backend.app.security',fromlist=['permissions']).permissions(session,actor)
    query=select(Application).where(Application.institution_id==actor.institution_id)
    if 'companies.write'not in allowed:
        owner=await session.scalar(select(Student).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id))
        if not owner:raise HTTPException(403,'Linked student required')
        query=query.where(Application.student_id==owner.id)
    rows=(await session.scalars(query.order_by(Application.applied_at.desc()).limit(500))).all()
    ids=[row.job_role_id for row in rows]
    roles=(await session.execute(select(JobRole.id,JobRole.title,Company.name).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(JobRole.id.in_(ids),JobRole.institution_id==actor.institution_id))).all()
    names={id:(title,company)for id,title,company in roles}
    return {'items':[{**svc.raw(row),'job_title':names.get(row.job_role_id,('',''))[0],'company_name':names.get(row.job_role_id,('',''))[1]}for row in rows]}

@router.post('/applications/{id}/status')

async def application_status(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Application,str(id),actor,True)
    from ..lifecycle.service import application_state
    await application_state(session,actor,row,data.get('status'),request,data.get('expected_version'))
    await session.commit();return svc.raw(row)
