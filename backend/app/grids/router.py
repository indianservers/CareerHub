"""Scoped grid queries, preferences and reviewed bulk operations."""
import hashlib,json,uuid
from datetime import datetime,date,timedelta,timezone
from decimal import Decimal,InvalidOperation
from fastapi import APIRouter,Depends,HTTPException,Request,Query
from pydantic import BaseModel,ConfigDict,Field
from sqlalchemy import select,func,cast,String,Numeric,DateTime,Date,Integer,Boolean,and_,or_,case
from ..core import db
from ..models import Student,User,Company,now
from ..security import current,permissions
from ..operations import service as ops
from ..operations.models import ExportJob,HR
from ..student360 import service as students
from ..student360.placement_models import Application,Attendance,Interview,Offer
from ..lifecycle import service as life
from .registry import registry
from .models import GridView,GridToken
router=APIRouter(prefix='/api/v1/grids',tags=['Enterprise grids'])
class GridQuery(BaseModel):
    model_config=ConfigDict(extra='forbid')
    q:str=Field(default='',max_length=200)
    academic_filters:dict|None=None
    filters:dict|None=None
    sorts:list[dict]=Field(default_factory=list,max_length=5)
    aggregates:list[dict]=Field(default_factory=list,max_length=8)
    page:int=Field(default=1,ge=1)
    size:int=Field(default=50,ge=1,le=100)
    group:str|None=None
    group_value:str|None=None
    student_id:uuid.UUID|None=None
    rule_version_id:uuid.UUID|None=None
    top:dict|None=None
    drive_id:uuid.UUID|None=None
    round_id:uuid.UUID|None=None
    report_filters:dict=Field(default_factory=dict)

def parse_query(value):
    try:return GridQuery.model_validate(value)
    except ValueError:raise HTTPException(422,'Invalid grid query')

def kind(column):
    t=column.type
    return 'number'if isinstance(t,(Numeric,Integer))else'boolean'if isinstance(t,Boolean)else'date'if isinstance(t,(Date,DateTime))else'text'
def fingerprint(rows):return hashlib.sha256(json.dumps(sorted(rows,key=lambda row:row['id']),sort_keys=True,default=str).encode()).hexdigest()
async def definition(session,actor,module,report_filters=None):
    if module.startswith('report_'):
        if 'reports.read'not in await permissions(session,actor):raise HTTPException(403,'Report permission required')
        from types import SimpleNamespace
        from sqlalchemy import literal
        from .registry import Definition
        from ..lifecycle.reports import dataset,REPORTS
        name=module[7:]
        if name not in REPORTS:raise HTTPException(404,'Unknown report')
        filters=dict(report_filters or {})
        if set(filters)-{'academic_year','company_id','department_id','batch_id','date_from','date_to'}:raise HTTPException(422,'Unknown report scope')
        try:
            for key in ['company_id','department_id','batch_id']:
                if filters.get(key):filters[key]=uuid.UUID(filters[key])
            for key in ['date_from','date_to']:
                if filters.get(key):filters[key]=datetime.fromisoformat(filters[key])
        except (ValueError,TypeError):raise HTTPException(422,'Invalid report scope')
        source=(await dataset(session,actor,name,**filters)).subquery()
        columns={c.key:c for c in source.c}
        row_id=cast(func.row_number().over(order_by=[cast(c,String)for c in source.c]),String).label('id')
        base=select(row_id,literal(1).label('record_version'),literal(None).label('updated_at'),*source.c).subquery()
        d=Definition(SimpleNamespace(id=base.c.id),select(*base.c),{c.key:c for c in base.c},'reports.read',title=name.replace('_',' ').title(),workflow='/workflows/reports')
        return await private_columns(session,actor,module,d,d.query,{})
    d=registry().get(module)
    if not d:raise HTTPException(404,'Grid module not found')
    allowed=await permissions(session,actor)
    if d.student is not None and await students.is_officer(session,actor):
        from ..student360.contact_summary import contact_column
        for kind in ['email','phone']:
            d.columns[kind]=contact_column(d.student,__import__('sqlalchemy').bindparam('institution_id'),kind,include_confidential=True)
        d.query=d.query.with_only_columns(*[column.label(key) for key,column in d.columns.items()])
    query=d.query.params(institution_id=actor.institution_id)
    staff=d.permission in allowed
    if not staff:
        if d.student is None or module in {'attendance','reports'}:raise HTTPException(403,'Grid access is not permitted')
        owner=await session.scalar(select(Student.id).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id))
        if not owner:raise HTTPException(403,'Linked student access required')
        query=query.where(d.student==owner)
        if module in {'offers','joining'}:query=query.where(Offer.released_by.is_not(None),Offer.status.not_in(['draft','approved']))
    editable=dict(d.editable)if 'companies.write'in allowed else {}
    if module=='students' and await students.is_officer(session,actor):editable={'status':['active','passed','discontinued']}
    if module=='offers'and not await students.is_officer(session,actor):editable={}
    if module in {'skills','certifications'}and await students.is_officer(session,actor):editable={'verification':['pending','verified','rejected']}
    return await private_columns(session,actor,module,d,query,editable)

async def private_columns(session,actor,module,d,query,editable):
    if module not in {'companies','contacts','jobs','drives','shortlists','audit','users'}and not await students.is_officer(session,actor):
        from dataclasses import replace
        role_names=await students.role_names(session,actor)
        private={rule.field for rule in await students.policies(session,actor)if rule.privacy=='confidential'or 'student'in role_names and rule.mask_for_student}
        aliases={'email':{'value','contact_type','privacy','college_email','personal_email'},'phone':{'value','contact_type','privacy','contact_number','mobile'},'name':{'first_name','middle_name','last_name','full_name'},'student':{'first_name','middle_name','last_name','full_name'},'registration_number':{'university_registration_number'},'department':{'department_id'},'batch':{'academic_batch_id'},'cgpa':{'degree_cgpa','cgpa'},'skill':{'name'},'average_package':{'annual_ctc','fixed_compensation','variable_compensation','joining_bonus'}}
        blocked={key for key in d.columns if key in private or aliases.get(key,set())&private}
        if blocked:
            columns={key:column for key,column in d.columns.items()if key not in blocked}
            d=replace(d,columns=columns);query=query.with_only_columns(*[column.label(key)for key,column in columns.items()])
            editable={key:value for key,value in editable.items()if key not in blocked}
    return d,query,editable

def filter_sql(node,columns,depth=0,counter=None):
    counter=counter or [0];counter[0]+=1
    if not isinstance(node,dict)or depth>8 or counter[0]>100:raise HTTPException(422,'Filter allows 100 nodes and 8 levels')
    if 'op'in node:
        if set(node)!={'op','children'}or node['op']not in ['and','or']or not isinstance(node['children'],list)or not 1<=len(node['children'])<=30:raise HTTPException(422,'Invalid filter group')
        return (and_ if node['op']=='and'else or_)(*(filter_sql(child,columns,depth+1,counter)for child in node['children']))
    if set(node)-{'field','operator','value'}or not isinstance(node.get('field'),str)or node['field']not in columns:raise HTTPException(422,'Unknown filter column')
    column=columns[node['field']];op=node.get('operator');value=node.get('value');data_kind=kind(column)
    if op in ['empty','not_empty']:
        predicate=or_(column.is_(None),cast(column,String)=='')
        return predicate if op=='empty'else ~predicate
    if op in ['today','yesterday','this_week','this_month']:
        if data_kind!='date':raise HTTPException(422,'Relative dates require a date column')
        start=now().replace(hour=0,minute=0,second=0,microsecond=0)
        if op=='yesterday':start-=timedelta(days=1)
        if op=='this_week':start-=timedelta(days=start.weekday())
        if op=='this_month':start=start.replace(day=1)
        end=(start.replace(day=28)+timedelta(days=4)).replace(day=1)if op=='this_month'else start+timedelta(days=7 if op=='this_week'else 1)
        return and_(column>=start,column<end)
    def parse(v,upper=False):
        if isinstance(v,(dict,list))or v is None:raise HTTPException(422,'Invalid filter value')
        try:
            if data_kind=='number':
                parsed=Decimal(str(v))
                if not parsed.is_finite():raise ValueError()
                return parsed
            if data_kind=='date':
                if not isinstance(column.type,DateTime):return date.fromisoformat(str(v))
                parsed=datetime.fromisoformat(str(v).replace('Z','+00:00'))
                if len(str(v))==10 and (upper or op=='after'):parsed+=timedelta(days=1,microseconds=-1)
                return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)
            if data_kind=='boolean':
                if not isinstance(v,bool):raise ValueError()
                return v
            if not isinstance(v,str)or len(v)>500:raise ValueError()
            if isinstance(column.type,__import__('sqlalchemy').Uuid)and op not in {'contains','starts_with','ends_with'}:return str(uuid.UUID(v))
            return v
        except (ValueError,InvalidOperation):raise HTTPException(422,'Filter value does not match the column type')
    if op in ['in','not_in','between']:
        if not isinstance(value,list)or not 0<=len(value)<=100 or op=='between'and len(value)!=2:raise HTTPException(422,'Invalid filter list')
        values=[parse(v,op=='between'and index==1)for index,v in enumerate(value)]
        if op=='between':return column.between(*values)
        return column.in_(values)if op=='in'else column.not_in(values)
    parsed=parse(value)
    if op in ['contains','starts_with','ends_with']:
        if data_kind!='text':raise HTTPException(422,'Text operator on a non-text column')
        value=parsed.replace('\\','\\\\').replace('%','\\%').replace('_','\\_')
        pattern={'contains':'%'+value+'%','starts_with':value+'%','ends_with':'%'+value}[op]
        return cast(column,String).ilike(pattern,escape='\\')
    operations={'eq':lambda:column==parsed,'ne':lambda:column!=parsed,'gt':lambda:column>parsed,'gte':lambda:column>=parsed,'lt':lambda:column<parsed,'lte':lambda:column<=parsed,'before':lambda:column<parsed,'after':lambda:column>parsed}
    if not isinstance(op,str)or op not in operations:raise HTTPException(422,'Invalid filter operator')
    return operations[op]()

async def query_rows(session,actor,module,data:GridQuery,all_rows=False,offset=None):
    d,query,editable=await definition(session,actor,module,data.report_filters)
    for field,value in [('drive_id',data.drive_id),('round_id',data.round_id)]:
        if value:
            if field not in d.columns:raise HTTPException(422,'This grid does not support that scope')
            query=query.where(d.columns[field]==str(value))
    if data.student_id:
        if d.student is None:raise HTTPException(422,'This grid has no student scope')
        query=query.where(d.student==str(data.student_id))
    if data.rule_version_id:
        if 'rule_version_id'not in d.columns:raise HTTPException(422,'This grid has no rule scope')
        query=query.where(d.columns['rule_version_id']==str(data.rule_version_id))
    if data.q:
        if module=='students'and {'name','roll_number','registration_number'}<=set(d.columns):
            search=Student.full_name+' '+Student.roll_number+' '+Student.registration_number
            query=query.where(search.ilike('%'+data.q+'%'))
        else:
            searchable=[col for key,col in d.columns.items()if kind(col)=='text'and key not in {'id','student_id','rule_version_id','drive_id'}]
            query=query.where(or_(*(cast(col,String).ilike('%'+data.q+'%')for col in searchable)))
    if data.academic_filters:
        if d.student is None:raise HTTPException(422,'Academic filters require a student grid')
        from ..student360.academic_filters import internal_columns, compile_expression
        condition=await compile_expression(session,actor,data.academic_filters,internal_columns(d.student,actor.institution_id))
        if condition is not None:query=query.where(condition)
    if data.filters:query=query.where(filter_sql(data.filters,d.columns))
    if data.top:
        field,n=data.top.get('field'),data.top.get('n')
        if not isinstance(field,str)or field not in d.columns or kind(d.columns[field])!='number'or not isinstance(n,int)or not 1<=n<=10000:raise HTTPException(422,'Top N needs a numeric column and 1–10,000 rows')
        subset=query.with_only_columns(d.model.id).order_by(d.columns[field].desc().nulls_last(),d.model.id).limit(n)
        query=query.where(d.model.id.in_(subset))
    population=await session.scalar(select(func.count()).select_from(query.subquery()))
    groups=[]
    aggregates=[]
    for item in data.aggregates:
        if set(item)!={'field','function'}or not isinstance(item['field'],str)or not isinstance(item['function'],str)or item['field']not in d.columns or item['function']not in {'count','distinct','sum','average','minimum','maximum'}:raise HTTPException(422,'Invalid approved aggregate')
        field,fn=item['field'],item['function']
        if (field,fn)in aggregates:raise HTTPException(422,'Duplicate aggregate')
        if fn not in {'count','distinct'}and kind(d.columns[field])!='number':raise HTTPException(422,'Aggregate requires a numeric column')
        if field in {'annual_ctc','fixed_compensation','variable_compensation','joining_bonus'}and data.group!='currency':raise HTTPException(422,'Group salary aggregates by currency')
        aggregates.append((field,fn))
    def aggregate_columns(source):
        functions={'count':func.count,'distinct':lambda c:func.count(func.distinct(c)),'sum':func.sum,'average':func.avg,'minimum':func.min,'maximum':func.max}
        return [functions[fn](source.c[field]).label(fn+'_'+field)for field,fn in aggregates]
    if data.group:
        if data.group not in d.columns or data.group in {'id','student_id','updated_at'}:raise HTTPException(422,'Invalid grouping column')
        grouped=query.subquery();column=grouped.c[data.group]
        grouped_query=select(column.label('value'),func.count().label('count'),*aggregate_columns(grouped)).select_from(grouped).group_by(column).order_by(column).limit(1001)
        groups=[dict(r)for r in(await session.execute(grouped_query)).mappings()]
        if len(groups)>1000:raise HTTPException(422,'Choose a grouping field with fewer than 1,000 groups')
        if data.group_value is not None:
            query=query.where(d.columns[data.group].is_(None)if data.group_value=='__null__'else cast(d.columns[data.group],String)==data.group_value)
    elif aggregates:
        from sqlalchemy import literal
        grouped=query.subquery()
        groups=[dict((await session.execute(select(literal('All records').label('value'),func.count().label('count'),*aggregate_columns(grouped)).select_from(grouped))).mappings().one())]
    ordering=[]
    for sort in data.sorts:
        if not isinstance(sort.get('field'),str)or sort['field']not in d.columns or sort.get('direction')not in ['asc','desc']:raise HTTPException(422,'Invalid server sort')
        c=d.columns[sort['field']];ordering.append(c.desc().nulls_last()if sort['direction']=='desc'else c.asc().nulls_last())
    total=population if data.group_value is None else await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.execute(query.order_by(*ordering,d.model.id).offset(0 if all_rows else offset if offset is not None else (data.page-1)*data.size).limit(50001 if all_rows else data.size))).mappings().all()
    if len(rows)>50000:raise HTTPException(422,'Refine the selection to at most 50,000 rows')
    return d,[dict(r)for r in rows],total,population,groups,editable

@router.get('/catalog')
async def catalog(actor=Depends(current),session=Depends(db)):
    items=[]
    for module,d in registry().items():
        try:await definition(session,actor,module)
        except HTTPException:continue
        items.append({'id':module,'title':d.title,'workflow':d.workflow})
    return {'items':items}

@router.post('/{module}/query')
async def rows(module:str,data:GridQuery,actor=Depends(current),session=Depends(db)):
    d,rows,total,population,groups,editable=await query_rows(session,actor,module,data)
    columns=[{'field':key,'title':('Mobile' if key=='phone' else key.replace('_',' ').title()),'type':'enum'if key in {'status','verification','result','proficiency','employment_type'}else kind(column),'editable':key in editable,'options':editable.get(key),'group':'Identity'if key in {'name','roll_number','registration_number','department','batch'}else'Placement'if key in {'status','company','drive','job_role'}else'Record','hidden':key in {'id','student_id','record_version','updated_at','drive_id','interview_id','rule_version_id'}or key.endswith('_id')}for key,column in d.columns.items()]
    return ops.jsonable({'items':rows,'total':total,'population_total':population,'groups':groups,'columns':columns,'page':data.page,'title':d.title,'workflow':'/workflows/eligibility/'+str(data.rule_version_id)if module=='eligible'and data.rule_version_id else d.workflow,'export_allowed':'reports.read'in await permissions(session,actor),'snapshot':fingerprint(rows)})

@router.get('/{module}/views')
async def views(module:str,actor=Depends(current),session=Depends(db)):
    if module!='navigation':await definition(session,actor,module)
    rows=(await session.scalars(select(GridView).where(GridView.institution_id==actor.institution_id,GridView.module==module,or_(GridView.user_id==actor.id,GridView.shared==True)).order_by(GridView.name))).all()
    return {'items':[ops.raw(r)for r in rows]}

@router.post('/{module}/views')
async def save_view(module:str,data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    if module!='navigation':await definition(session,actor,module)
    if set(data)-{'name','layout','shared','expected_version'}or not isinstance(data.get('name'),str)or not 1<=len(data['name'])<=100 or not isinstance(data.get('layout'),dict)or len(json.dumps(data))>40000:raise HTTPException(422,'Invalid saved view')
    if data.get('shared')and not await students.is_officer(session,actor):raise HTTPException(403,'Only officers publish shared views')
    layout=data['layout']
    if module!='navigation':
        d=(await definition(session,actor,module))[0]
        if set(layout)-{'columns','widths','hidden','pins','density','query','recent_searches','groups'}:raise HTTPException(422,'Unknown layout preference')
        for field in list(layout.get('columns',[]))+list(layout.get('hidden',[]))+list(layout.get('widths',{}))+list(layout.get('pins',{})):
            if field not in d.columns:raise HTTPException(422,'Unknown layout column')
        if any(not isinstance(width,(int,float))or not 60<=width<=800 for width in layout.get('widths',{}).values()):raise HTTPException(422,'Column widths must be 60–800')
        if any(pin not in ['none','left','right']for pin in layout.get('pins',{}).values()):raise HTTPException(422,'Invalid column pin')
        if layout.get('density','compact')not in ['compact','comfortable','spacious']:raise HTTPException(422,'Invalid row density')
        if 'query'in layout:await query_rows(session,actor,module,parse_query(layout['query']))
    row=await session.scalar(select(GridView).where(GridView.module==module,GridView.name==data['name'],GridView.user_id==actor.id).with_for_update())
    if row:
        await ops.version(session,row,data.get('expected_version',0))
        if row.shared and not await students.is_officer(session,actor):raise HTTPException(403,'Shared view is protected')
        row.layout=layout;row.shared=bool(data.get('shared',False))
    else:
        row=GridView(institution_id=actor.institution_id,user_id=actor.id,module=module,name=data['name'],shared=bool(data.get('shared',False)),layout=layout);session.add(row);await session.flush()
    ops.audit(session,request,actor,'grid.view.save',row);await session.commit();return ops.raw(row)

@router.post('/{module}/selection')
async def selection(module:str,data:dict,actor=Depends(current),session=Depends(db)):
    query=parse_query(data.get('query',{}));d,rows,*_=await query_rows(session,actor,module,query,True)
    ids=data.get('ids')
    if ids is not None:
        if not isinstance(ids,list)or len(ids)>50000 or any(not isinstance(id,str)for id in ids):raise HTTPException(422,'Invalid selected rows')
        found={r['id']for r in rows}
        if set(ids)-found:raise HTTPException(409,'Selected rows no longer match the authorized result set')
        rows=[r for r in rows if r['id']in set(ids)]
    row=GridToken(institution_id=actor.institution_id,user_id=actor.id,module=module,kind='selection',payload={'query':query.model_dump(mode='json'),'ids':[r['id']for r in rows],'all_matching':ids is None},fingerprint=fingerprint(rows),expires_at=now()+timedelta(minutes=10))
    session.add(row);await session.commit();return {'token':row.id,'count':len(rows),'expires_at':row.expires_at,'fingerprint':row.fingerprint}

async def token(session,actor,id,module,kind,lock=False):
    row=await ops.get(session,GridToken,id,actor,lock)
    if row.user_id!=actor.id or row.module!=module or row.kind!=kind:raise HTTPException(404,'Review token not found')
    if row.expires_at.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Review expired; refresh the selection')
    return row

@router.post('/{module}/export',status_code=202)
async def export(module:str,data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    from fastapi import BackgroundTasks
    if 'reports.read'not in await permissions(session,actor):raise HTTPException(403,'Export permission required')
    selection=await token(session,actor,data.get('token'),module,'selection')
    d,rows,*_=await query_rows(session,actor,module,parse_query(selection.payload['query']),True)
    ids=set(selection.payload['ids'])
    if not selection.payload.get('all_matching'):rows=[r for r in rows if r['id']in ids]
    if fingerprint(rows)!=selection.fingerprint:raise HTTPException(409,'Selection changed; select and review the current records')
    rows=exclude_rows(rows,data.get('exclude_ids',[]))
    if module=='contacts':
        contacts=(await session.scalars(select(HR).where(HR.institution_id==actor.institution_id,HR.id.in_([r['id'] for r in rows])))).all()
        if any((r.data or {}).get('discovery_provider')=='apollo' for r in contacts):raise HTTPException(403,'Apollo-sourced contact export is disabled under the configured license policy')
    columns=data.get('columns');fmt=data.get('format','xlsx')
    if not isinstance(columns,list)or not columns or len(columns)>40 or any(not isinstance(c,str)or c not in d.columns or c in {'id','student_id','record_version','updated_at'}for c in columns)or fmt not in ['csv','xlsx']:raise HTTPException(422,'Invalid export columns or format')
    row=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,filename=module+'-'+now().strftime('%Y%m%d-%H%M%S')+'.'+fmt,status='queued',row_count=len(rows),progress_count=0,expires_at=now()+timedelta(hours=24),request_data={'grid_module':module,'fields':columns,'format':fmt,'rows':ops.jsonable([{c:r[c]for c in columns}for r in rows])})
    session.add(row);await session.flush();ops.audit(session,request,actor,'grid.export.queue',row,{'rows':len(rows),'columns':columns});await session.commit()
    import asyncio
    from ..core import worker_engine as engine
    from ..operations.exports import run_export
    # Existing startup recovery picks up queued grid jobs as well.
    task=asyncio.create_task(run_export(row.id,engine));_tasks.add(task);task.add_done_callback(_tasks.discard)
    return {'id':row.id,'count':len(rows),'filename':row.filename}
_tasks=set()

async def apply_edits(session,actor,module,edits,request):
    d,visible_query,editable=await definition(session,actor,module)
    if not isinstance(edits,list)or not 1<=len(edits)<=500:raise HTTPException(422,'Review 1–500 rows at a time')
    if any(not isinstance(edit,dict)or set(edit)-{'id','expected_version','values'}for edit in edits):raise HTTPException(422,'Invalid row edit')
    ids=[edit.get('id')for edit in edits]
    if any(not isinstance(id,str)for id in ids):raise HTTPException(422,'Record IDs are required')
    visible_ids=set((await session.scalars(visible_query.with_only_columns(d.model.id).where(d.model.id.in_(ids)))).all())
    if set(ids)-visible_ids:raise HTTPException(404,'Some records are no longer visible')
    if len(set(ids))!=len(ids):raise HTTPException(422,'Combine edits to the same row before reviewing')
    changes=[]
    for edit in sorted(edits,key=lambda e:e['id']):
        values=edit.get('values')
        if not isinstance(values,dict)or not values or set(values)-set(editable):raise HTTPException(403,'One or more fields are protected')
        row=await ops.get(session,d.model,edit['id'],actor,True)
        version=edit.get('expected_version')
        if not isinstance(version,int)or version<1:raise HTTPException(422,'Expected record version required')
        before={key:getattr(row,key)for key in values}
        for key,value in values.items():
            options=editable[key]
            if options is not None and value not in options:raise HTTPException(422,'Unsupported field value')
            if options is None and (not isinstance(value,str)or len(value)>120):raise HTTPException(422,'Enter text with at most 120 characters')
        if module=='students':await students.master_patch(session,actor,row,{'student_status':values['status']},version,request)
        elif module=='applications':await life.application_state(session,actor,row,values['status'],request,version)
        elif module=='attendance':
            interview=await ops.get(session,Interview,row.interview_id,actor)
            await life.mark_attendance(session,actor,interview,values['status'],version,'Reviewed grid attendance',request)
        elif module=='offers':await life.offer_state(session,actor,row,values['status'],version,'Reviewed grid change',request)
        elif module in ['skills','certifications']:
            await ops.version(session,row,version);row.verification=values['verification'];row.verified_by=actor.id;row.verified_at=now()
            students.history(session,request,actor,row.student_id,module,row,'grid.verify',before=before,after=values)
        else:
            await ops.version(session,row,version)
            for key,value in values.items():setattr(row,key,value)
            ops.audit(session,request,actor,'grid.edit',row,{'before':before,'after':values})
        changes.append({'id':row.id,'before':before,'after':values})
    await session.flush();return ops.jsonable(changes)

@router.post('/{module}/edits/preview')
async def preview_edits(module:str,data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    edits=data.get('edits');savepoint=await session.begin_nested()
    try:changes=await apply_edits(session,actor,module,edits,request)
    finally:await savepoint.rollback()
    proposal=GridToken(institution_id=actor.institution_id,user_id=actor.id,module=module,kind='edit',payload={'edits':edits,'changes':changes},fingerprint=hashlib.sha256(json.dumps(edits,sort_keys=True).encode()).hexdigest(),expires_at=now()+timedelta(minutes=5))
    session.add(proposal);await session.commit();return {'token':proposal.id,'changes':changes,'expires_at':proposal.expires_at}

@router.post('/{module}/edits/{id}/confirm')
async def confirm_edits(module:str,id:str,request:Request,actor=Depends(current),session=Depends(db)):
    proposal=await token(session,actor,id,module,'edit',True)
    if proposal.used:return {'changes':proposal.payload['changes'],'already_committed':True}
    changes=await apply_edits(session,actor,module,proposal.payload['edits'],request)
    proposal.used=True;ops.audit(session,request,actor,'grid.batch.confirm',proposal,{'count':len(changes)});await session.commit();return {'changes':changes}

@router.get('/students/{id}/preview')
async def student_preview(id:str,actor=Depends(current),session=Depends(db)):
    owner=await students.student(session,id,actor)
    d,rows,*_=await query_rows(session,actor,'students',GridQuery(student_id=owner.id))
    result=rows[0]if rows else {'name':'Student'}
    # The directory derives academics from normalized records. Its quick preview
    # must not depend on whether someone previously opened the full profile to
    # populate the computed read model. Preserve the projection's field policy.
    if any(field in d.columns for field in ['cgpa','active_backlogs']):
        from ..operations.eligibility import bulk_facts
        facts=(await bulk_facts(session,actor.institution_id,[owner.id])).get(owner.id,{})
        for target,source in [('cgpa','degree_cgpa'),('active_backlogs','active_backlogs')]:
            if target in d.columns:result[target]=facts.get(source)
    for module in ['skills','certifications','applications','interviews','offers']:
        _,items,total,*_=await query_rows(session,actor,module,GridQuery(student_id=owner.id,size=5))
        result[module]={'items':ops.jsonable(items),'total':total}
    _,eligibility,total,*_=await query_rows(session,actor,'eligible',GridQuery(student_id=owner.id,size=5))
    result['eligibility']={'items':ops.jsonable(eligibility),'total':total}
    result['verification']=owner.profile_verification_status;result['has_photo']=bool(owner.profile_photo_reference)
    return ops.jsonable(result)

@router.get('/search/global')
async def search(q:str=Query('',max_length=200),page:int=Query(1,ge=1,le=10000),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    if len(q.strip())<2:return {'items':[],'total':0,'page':page,'size':size}
    modules=['students','companies','contacts','jobs','drives','follow-ups','applications','interviews','offers']
    result=[];total=0;offset=(page-1)*size
    for module in modules:
        try:
            _,_,count,_,_,_=await query_rows(session,actor,module,GridQuery(q=q,size=1))
        except HTTPException as error:
            if error.status_code in {403,404}:continue
            raise
        total+=count
        if offset>=count:offset-=count;continue
        if len(result)>=size:continue
        _,rows,_,_,_,_=await query_rows(session,actor,module,GridQuery(q=q,size=size-len(result)),offset=offset)
        for row in rows:
            id=str(row['id'])
            paths={'students':'/students/'+id,'companies':'/companies?selected='+id,'contacts':'/contacts?selected='+id,'drives':'/drives/'+id}
            path=paths.get(module,'/grids/'+module+'?record='+id)
            result.append({'module':module,'id':id,'label':row.get('name')or row.get('title')or id,'secondary':row.get('roll_number')or row.get('company')or'','student_id':row.get('student_id') if module=='students' else None,'path':path})
        offset=0
    return {'items':result,'total':total,'page':page,'size':size}

def exclude_rows(rows,excluded):
    if not isinstance(excluded,list)or len(excluded)>50000 or any(not isinstance(value,str)for value in excluded):raise HTTPException(422,'Invalid selection exclusions')
    excluded=set(excluded)
    if excluded-{row['id']for row in rows}:raise HTTPException(409,'Excluded rows no longer belong to this selection')
    return [row for row in rows if row['id']not in excluded]

async def selected_rows(session,actor,module,id,excluded=None):
    saved=await token(session,actor,id,module,'selection')
    d,rows,*_=await query_rows(session,actor,module,parse_query(saved.payload['query']),True)
    if not saved.payload.get('all_matching'):
        ids=set(saved.payload['ids']);rows=[r for r in rows if r['id']in ids]
    if fingerprint(rows)!=saved.fingerprint:raise HTTPException(409,'Selection changed; select the current records again')
    return exclude_rows(rows,excluded or [])

@router.post('/{module}/bulk-status/preview')
async def bulk_status(module:str,data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    rows=await selected_rows(session,actor,module,data.get('token'),data.get('exclude_ids'))
    return await preview_edits(module,{'edits':[{'id':row['id'],'expected_version':row['record_version'],'values':{'status':data.get('status')}}for row in rows]},request,actor,session)

@router.post('/eligible/shortlist',status_code=201)
async def shortlist(data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    if 'companies.write'not in await permissions(session,actor):raise HTTPException(403,'Shortlist permission required')
    rows=await selected_rows(session,actor,'eligible',data.get('token'),data.get('exclude_ids'))
    if not rows or len({row['rule_version_id']for row in rows})!=1 or any(row['status']!='eligible'for row in rows):raise HTTPException(422,'Choose eligible students from exactly one rule version')
    from ..operations.models import EligibilityRule
    from ..operations.schemas import ShortlistInput
    from ..operations.router import create_shortlist
    rule=await ops.get(session,EligibilityRule,rows[0]['rule_version_id'],actor)
    return await create_shortlist(ShortlistInput(name=data.get('name',''),job_role_id=rule.job_role_id,rule_version_id=rule.id,student_ids=[row['student_id']for row in rows]),request,actor,session)

@router.post('/{module}/communication',status_code=201)
async def communication(module:str,data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    if 'companies.write'not in await permissions(session,actor):raise HTTPException(403,'Communication permission required')
    rows=await selected_rows(session,actor,module,data.get('token'),data.get('exclude_ids'))
    drives={row.get('drive_id')for row in rows};ids=list({row.get('student_id')for row in rows})
    if len(drives)!=1 or None in drives or None in ids or not 1<=len(ids)<=2000:raise HTTPException(422,'Choose at most 2,000 students from one drive')
    if not isinstance(data.get('subject'),str)or not 1<=len(data['subject'])<=200 or not isinstance(data.get('body'),str)or not 1<=len(data['body'])<=20000:raise HTTPException(422,'Subject and message are required')
    from ..lifecycle.models import CommunicationDraft
    row=CommunicationDraft(institution_id=actor.institution_id,drive_id=next(iter(drives)),subject=data['subject'],body=data['body'],channel='email',student_ids=ids,status='draft',created_by=actor.id)
    session.add(row);await session.flush();ops.audit(session,request,actor,'grid.communication.prepare',row,{'recipient_count':len(ids)});await session.commit()
    return {'id':row.id,'recipient_count':len(ids),'delivered':False}


@router.post('/{module}/facets/{field}')
async def facets(module:str,field:str,data:dict,actor=Depends(current),session=Depends(db)):
    definition_row,query,_=await definition(session,actor,module)
    if field not in definition_row.columns:raise HTTPException(422,'Unknown facet column')
    scope=parse_query(data.get('query',{}))
    if scope.filters:query=query.where(filter_sql(scope.filters,definition_row.columns))
    if scope.student_id:
        if definition_row.student is None:raise HTTPException(422,'Invalid student scope')
        query=query.where(definition_row.student==str(scope.student_id))
    if scope.rule_version_id:query=query.where(definition_row.columns['rule_version_id']==str(scope.rule_version_id))
    base=query.subquery();column=base.c[field]
    values=(await session.execute(select(column.label('value'),func.count().label('count')).group_by(column).order_by(column).limit(200))).mappings().all()
    return ops.jsonable({'items':[dict(row)for row in values]})
