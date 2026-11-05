from ..storage.service import generated as storage_generated
"""Custom reports reuse the authorized grid projections, never accept SQL."""
import asyncio,csv,io,json,statistics
from decimal import Decimal
from html import escape
from typing import Literal
from fastapi import APIRouter,Depends,HTTPException,Request
from fastapi.responses import Response
from pydantic import BaseModel,ConfigDict,Field
from sqlalchemy import select
from openpyxl import Workbook
from ..core import db
from ..security import require
from ..operations import service as ops
from .router import GridQuery,query_rows,definition,kind
from .models import GridView
router=APIRouter(prefix='/api/v1/custom-reports',tags=['Validated custom report builder'])
DATASETS={'students','companies','contacts','follow-ups','communications','drives','applications','interviews','offers'}
class ReportInput(BaseModel):
    model_config=ConfigDict(extra='forbid')
    dataset:Literal['students','companies','contacts','follow-ups','communications','drives','applications','interviews','offers']
    columns:list[str]=Field(min_length=1,max_length=20)
    query:GridQuery=Field(default_factory=GridQuery)
    group_by:list[str]=Field(default_factory=list,max_length=3)
    aggregates:list[dict]=Field(default_factory=list,max_length=10)
    format:Literal['preview','csv','xlsx','pdf']='preview'

async def materialize(session,actor,data):
    d,rows,total,_,_,_=await query_rows(session,actor,data.dataset,data.query,all_rows=True)
    if len(set(data.columns))!=len(data.columns)or set(data.columns)-set(d.columns):raise HTTPException(422,'Choose distinct authorized columns')
    if set(data.group_by)-set(d.columns):raise HTTPException(422,'Unknown group column')
    for aggregate in data.aggregates:
        if set(aggregate)!={'field','function'}or not isinstance(aggregate['field'],str)or not isinstance(aggregate['function'],str)or aggregate['field']not in d.columns or aggregate['function']not in {'count','distinct','sum','average','minimum','maximum','median'}:raise HTTPException(422,'Unknown approved aggregate')
        if aggregate['function']not in {'count','distinct'}and kind(d.columns[aggregate['field']])!='number':raise HTTPException(422,'Numeric aggregate needs a numeric field')
    if len({(a['field'],a['function'])for a in data.aggregates})!=len(data.aggregates):raise HTTPException(422,'Duplicate aggregate')
    if data.aggregates or data.group_by:
        groups={}
        for row in rows:groups.setdefault(tuple(row.get(k)for k in data.group_by),[]).append(row)
        if not groups and not data.group_by:groups[()]=[]
        if len(groups)>1000:raise HTTPException(422,'Refine grouping to at most 1000 groups')
        output=[]
        for group,members in groups.items():
            record=dict(zip(data.group_by,group));record['record_count']=len(members)
            for agg in data.aggregates:
                field,fn=agg['field'],agg['function'];values=[r[field]for r in members if r.get(field)is not None]
                if field in {'annual_ctc','fixed_compensation','variable_compensation','joining_bonus'}and len({r.get('currency')for r in members})>1:raise HTTPException(422,'Group monetary aggregates by currency')
                if fn=='count':value=len(values)
                elif fn=='distinct':value=len({str(v)for v in values})
                elif not values:value=None
                elif fn=='sum':value=sum(values)
                elif fn=='average':value=sum(values)/len(values)
                elif fn=='median':value=statistics.median(values)
                elif fn=='minimum':value=min(values)
                else:value=max(values)
                record[fn+'_'+field]=value
            output.append(record)
        columns=data.group_by+['record_count']+[a['function']+'_'+a['field']for a in data.aggregates]
        return columns,output,total
    return data.columns,[{c:r.get(c)for c in data.columns}for r in rows],total

def make_file(columns,rows,fmt):
    def safe(value):
        text=''if value is None else str(value)
        return "'"+text if text.startswith(('=','+','-','@','\t','\r'))else text
    if fmt=='csv':
        stream=io.StringIO();writer=csv.writer(stream);writer.writerow(columns);writer.writerows([[safe(row.get(c))for c in columns]for row in rows]);return stream.getvalue().encode('utf-8-sig'),'text/csv'
    if fmt=='xlsx':
        book=Workbook(write_only=True);sheet=book.create_sheet('Report');sheet.append(columns)
        for row in rows:sheet.append([safe(row.get(c))for c in columns])
        stream=io.BytesIO();book.save(stream);return stream.getvalue(),'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    from reportlab.platypus import SimpleDocTemplate,Paragraph,Table,TableStyle,Spacer
    from reportlab.lib import colors
    from reportlab.lib.pagesizes import A4,landscape
    from reportlab.lib.styles import getSampleStyleSheet
    from reportlab.lib.enums import TA_LEFT
    stream=io.BytesIO();styles=getSampleStyleSheet();styles['BodyText'].fontSize=7;styles['BodyText'].leading=10
    width=landscape(A4)[0]-64
    cells=[[Paragraph(escape(c.replace('_',' ').title()),styles['BodyText'])for c in columns]]
    cells.extend([[Paragraph(escape(''if row.get(c)is None else str(row[c]))[:1500],styles['BodyText'])for c in columns]for row in rows])
    table=Table(cells,colWidths=[width/len(columns)]*len(columns),repeatRows=1,hAlign='LEFT')
    table.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#e8edff')),('VALIGN',(0,0),(-1,-1),'TOP'),('LINEBELOW',(0,0),(-1,0),.5,colors.HexColor('#245be8')),('ROWBACKGROUNDS',(0,1),(-1,-1),[colors.white,colors.HexColor('#f6f7fb')]),('LEFTPADDING',(0,0),(-1,-1),6),('RIGHTPADDING',(0,0),(-1,-1),6)]))
    def footer(canvas,doc):
        canvas.setFont('Helvetica',8);canvas.drawString(32,18,'CampusHub · Authorized placement report');canvas.drawRightString(landscape(A4)[0]-32,18,f'Page {doc.page}')
    SimpleDocTemplate(stream,pagesize=landscape(A4),rightMargin=32,leftMargin=32,topMargin=32,bottomMargin=32).build([Paragraph('Placement report',styles['Title']),Paragraph('Generated from the authorized filtered dataset. Missing values are left blank.',styles['BodyText']),Spacer(1,14),table],onFirstPage=footer,onLaterPages=footer)
    return stream.getvalue(),'application/pdf'

@router.get('/catalog')
async def catalog(actor=Depends(require('reports.read')),session=Depends(db)):
    items=[]
    for dataset in sorted(DATASETS):
        d,_,_=await definition(session,actor,dataset)
        items.append({'id':dataset,'columns':[{'field':k,'type':kind(v)}for k,v in d.columns.items()]})
    return {'items':items,'aggregates':['count','distinct','sum','average','minimum','maximum','median'],'limits':{'rows':50000,'pdf_rows':1000,'pdf_columns':10}}

@router.post('/run')
async def run(data:ReportInput,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    columns,rows,total=await materialize(session,actor,data)
    if data.format=='preview':return {'columns':columns,'items':ops.jsonable(rows[:100]),'rows':len(rows),'source_rows':total,'preview_limit':100}
    if data.format=='pdf'and(len(rows)>1000 or len(columns)>10):raise HTTPException(422,'PDF requires at most 1000 rows and 10 columns; refine filters or choose CSV/XLSX')
    content,mime=await asyncio.to_thread(make_file,columns,rows,data.format)
    # Audit metadata only; no student values or message content.
    from ..models import Audit
    import uuid
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='custom_report.export',entity='reports',entity_id=str(uuid.uuid4()),correlation_id=request.state.correlation_id,summary={'dataset':data.dataset,'rows':len(rows),'format':data.format}));await session.commit()
    return await storage_generated(Response(content,media_type=mime,headers={'Content-Disposition':f'attachment; filename="placement-report.{data.format}"'}), actor, 'reports')

@router.get('/templates')
async def templates(actor=Depends(require('reports.read')),session=Depends(db)):
    rows=(await session.scalars(select(GridView).where(GridView.institution_id==actor.institution_id,GridView.user_id==actor.id,GridView.module=='custom_reports'))).all()
    return {'items':[ops.raw(row)for row in rows]}

@router.post('/templates')
async def save_template(data:dict,actor=Depends(require('reports.read')),session=Depends(db)):
    if set(data)!={'name','report'}or not isinstance(data['name'],str)or not 1<=len(data['name'])<=100:raise HTTPException(422,'Report name and validated definition required')
    try:report=ReportInput.model_validate(data['report'])
    except ValueError:raise HTTPException(422,'Invalid report definition')
    await materialize(session,actor,report)
    row=await session.scalar(select(GridView).where(GridView.user_id==actor.id,GridView.module=='custom_reports',GridView.name==data['name']).with_for_update())
    if row:raise HTTPException(409,'Report name already exists; use a new version name')
    row=GridView(institution_id=actor.institution_id,user_id=actor.id,module='custom_reports',name=data['name'],layout=report.model_dump(mode='json'),shared=False,record_version=1);session.add(row);await session.commit();return ops.raw(row)
