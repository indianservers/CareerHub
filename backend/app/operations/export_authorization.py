"""Recheck current field permissions at queue, execution and private download."""
from fastapi import HTTPException
from ..security import permissions
from ..student360 import service as students

async def authorize(session,actor,fields,module=None,institution_id=None):
    if not actor or not actor.active or institution_id and actor.institution_id!=institution_id or 'reports.read'not in await permissions(session,actor):raise HTTPException(403,'Export authorization is no longer available')
    if await students.is_officer(session,actor):return
    if module:
        from ..grids.router import definition
        d,_,_=await definition(session,actor,module)
        if set(fields)-set(d.columns):raise HTTPException(403,'Export field permissions changed; create a new authorized export')
        return
    if set(fields)&{'college_email','contact_number'}:raise HTTPException(403,'Contact export requires officer authorization')
    private={rule.field for rule in await students.policies(session,actor)if rule.privacy=='confidential'}
    aliases={'name':{'first_name','middle_name','last_name','full_name'},'degree_cgpa':{'cgpa','degree_cgpa'},'class10_percentage':{'percentage'},'class12_percentage':{'percentage'},'diploma_percentage':{'percentage'},'department':{'department_id'},'graduation_year':{'expected_graduation_year'},'skills':{'name','proficiency'}}
    if any(field in private or aliases.get(field,set())&private for field in fields):raise HTTPException(403,'Export contains fields restricted by the current confidentiality policy')
