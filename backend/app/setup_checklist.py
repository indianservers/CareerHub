"""Derived, tenant-owned prerequisites for placement staff operations."""
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field, model_validator
from sqlalchemy import select, exists, func
from .core import db
from .models import Institution, Department, Course, Batch, Audit

router=APIRouter(prefix='/api/v1/system',tags=['College setup checklist'])
STAFF={'students.read','companies.read','admin.write','users.write'}

def is_staff(allowed):
    return bool(STAFF.intersection(allowed)) and 'platform.manage' not in allowed

def valid_year(value):
    return isinstance(value,dict) and type(value.get('start_year')) is int and type(value.get('end_year')) is int and 2000<=value['start_year']<2100 and value['end_year']==value['start_year']+1

def clean_catalog(kind,data):
    values=dict(data)
    name=values.get('name')
    maximum=100 if kind=='batches' else 150
    if not isinstance(name,str) or not name.strip() or len(name.strip())>maximum:raise HTTPException(422,'Enter a valid catalog name')
    values['name']=name.strip()
    if kind=='departments':
        code=values.get('code')
        if not isinstance(code,str) or not code.strip() or len(code.strip())>30:raise HTTPException(422,'Enter a department code of at most 30 characters')
        values['code']=code.strip()
    elif kind=='courses':
        count=values.get('semesters',8)
        if type(count) is not int or not 1<=count<=20:raise HTTPException(422,'Course semesters must be a whole number from 1 to 20')
        values['semesters']=count
    elif kind=='batches':
        start,end=values.get('admission_year'),values.get('graduation_year')
        if type(start) is not int or type(end) is not int or not 1900<=start<end<=2200:raise HTTPException(422,'Batch admission and graduation years must be valid, increasing whole years')
    return values

async def checklist(session,institution_id):
    institution=await session.get(Institution,institution_id)
    config=institution.config or {}
    department,course,batch=(await session.execute(select(
        exists().where(Department.institution_id==institution_id,func.length(func.trim(Department.name))>0,func.length(func.trim(Department.code))>0),
        exists().where(Course.institution_id==institution_id,func.length(func.trim(Course.name))>0,Course.semesters.between(1,20)),
        exists().where(Batch.institution_id==institution_id,func.length(func.trim(Batch.name))>0,Batch.admission_year>=1900,Batch.graduation_year>Batch.admission_year,Batch.graduation_year<=2200)
    ))).one()
    branches=config.get('student_branches')
    branches_valid=isinstance(branches,list) and bool(branches) and all(isinstance(b,str) and b.strip() and len(b.strip())<=120 for b in branches) and len({b.strip().casefold() for b in branches})==len(branches)
    year=config.get('academic_year')
    items=[]
    for key,title,done,detail,tab in [
        ('identity','College identity',bool(institution.name.strip() and institution.code.strip()),'Confirm your college name and code.','institution'),
        ('departments','Departments',bool(department),'Add at least one department with a name and code.','academics'),
        ('branches','Branches',branches_valid,'Add the branches offered by your college.','academics'),
        ('courses','Courses / programmes',bool(course),'Add at least one course and its semester count.','academics'),
        ('batches','Student batches',bool(batch),'Add at least one batch with valid admission and graduation years.','academics'),
        ('academic_year','Current academic year',valid_year(year),'Select the academic year used by your placement office.','academics')]:
        items.append({'id':key,'title':title,'complete':done,'detail':detail,'settings_url':'/settings?tab='+tab})
    completed=sum(item['complete'] for item in items)
    return {'complete':completed==len(items),'completed':completed,'total':len(items),'percent':round(completed*100/len(items)), 'items':items,'academic_year':year if valid_year(year) else None,'academic_year_version':config.get('academic_year_version',0)}

def setup_path(path,method):
    # These are settings/account APIs, not business-operation bypasses.
    if path.startswith('/api/auth/') and not path.startswith(('/api/auth/messaging','/api/auth/quizzes')):return True
    if path in {'/api/me','/api/catalog','/api/institution','/api/users','/api/roles','/api/permissions','/api/v1/student-schema','/api/v1/student-field-permissions','/api/v1/document-types','/api/v1/system/readiness','/api/v1/system/setup-checklist','/api/v1/system/academic-year'}:return True
    if path.startswith(('/api/catalog/','/api/v1/master-hub/','/api/v1/storage/','/api/users/','/api/roles/')):return True
    if path in {'/api/v1/master-hub','/api/v1/data-entry/branches','/api/v1/data-entry/choices'}:return True
    return False

async def enforce(request,session,actor,allowed):
    if not is_staff(allowed) or setup_path(request.url.path,request.method):return
    state=await checklist(session,actor.institution_id)
    if not state['complete']:
        raise HTTPException(409,{'code':'setup_incomplete','message':'Complete mandatory college setup before starting placement operations.','missing':[item['id'] for item in state['items'] if not item['complete']],'setup_url':'/setup'})

# Import after helpers so security.current can safely import enforce lazily.
from .security import current, require, permissions

@router.get('/setup-checklist')
async def get_checklist(actor=Depends(current),session=Depends(db)):
    allowed=await permissions(session,actor)
    if not is_staff(allowed):raise HTTPException(403,'College setup is available to placement staff')
    return {**await checklist(session,actor.institution_id),'can_manage':'admin.write' in allowed}

class AcademicYear(BaseModel):
    model_config=ConfigDict(extra='forbid')
    start_year:int=Field(ge=2000,lt=2100,strict=True)
    end_year:int=Field(ge=2001,le=2100,strict=True)
    expected_version:int=Field(ge=0)
    @model_validator(mode='after')
    def consecutive(self):
        if self.end_year!=self.start_year+1:raise ValueError('An academic year must span consecutive years')
        return self

@router.put('/academic-year')
async def save_year(data:AcademicYear,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())
    config=dict(row.config or {})
    if config.get('academic_year_version',0)!=data.expected_version:raise HTTPException(409,'Academic year changed. Reload Settings before saving.')
    config['academic_year']={'start_year':data.start_year,'end_year':data.end_year}
    config['academic_year_version']=data.expected_version+1
    row.config=config
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='settings.academic_year',entity='institutions',entity_id=row.id,correlation_id=request.state.correlation_id,summary=config['academic_year']))
    await session.commit()
    return await checklist(session,actor.institution_id)
