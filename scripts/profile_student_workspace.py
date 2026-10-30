"""Read-only SQL plan inspection for the existing synthetic directory cohort."""
import asyncio,json,sys
from pathlib import Path
from uuid import uuid5,NAMESPACE_DNS
from sqlalchemy import event,select,text
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from backend.app.main import app
from backend.app.core import engine,Session
from backend.app.models import User
from backend.app.student360.directory import DirectoryQuery,directory

class Captured(Exception):pass

async def main():
    captured={}
    def capture(connection,cursor,statement,parameters,context,executemany):
        if 'directory_matches' in statement and len(statement)>10000:
            captured.update(sql=statement,parameters=parameters);raise Captured()
    async with Session() as session:
        actor=await session.scalar(select(User).where(User.email=='grid-benchmark.synthetic@campus.local'))
        assert actor
        event.listen(engine.sync_engine,'before_cursor_execute',capture)
        data=DirectoryQuery(view='grid',size=50,filters={'op':'and','children':[{'field':'cgpa','operator':'gte','value':7},{'op':'or','children':[{'field':'active_backlogs','operator':'eq','value':0},{'field':'active_backlogs','operator':'empty'}]}]}) if '--nested' in sys.argv else DirectoryQuery(view='grid',size=50)
        try:await directory(data,actor,session)
        except Captured:pass
        finally:event.remove(engine.sync_engine,'before_cursor_execute',capture)
        assert captured
        await session.execute(text('SET LOCAL plan_cache_mode=force_custom_plan'))
        await session.execute(text("SET LOCAL statement_timeout='90s'"))
        await session.execute(text("SET LOCAL application_name='careerhub_workspace_profile'"))
        connection=await session.connection();raw=await connection.get_raw_connection()
        options='ANALYZE, BUFFERS, FORMAT JSON' if '--analyze' in sys.argv else 'FORMAT JSON'
        plan=await raw.driver_connection.fetchval('EXPLAIN ('+options+') '+captured['sql'],*captured['parameters'])
        plan=json.loads(plan) if isinstance(plan,str) else plan
        target=Path(__file__).resolve().parents[1]/'.runtime/student-workspace-plan.json'
        target.write_text(json.dumps(plan,indent=2),encoding='utf-8')
        nodes=[]
        def visit(node):
            nodes.append({key:node.get(key) for key in ['Node Type','Relation Name','Index Name','Plan Rows','Total Cost','Subplan Name','Actual Total Time','Actual Loops','Sort Method','Sort Space Used']})
            for child in node.get('Plans',[]):visit(child)
        visit(plan[0]['Plan'])
        print(json.dumps(sorted(nodes,key=lambda n:(n.get('Actual Total Time') or n['Total Cost'])*(n.get('Actual Loops') or 1),reverse=True)[:18],indent=2))

if __name__=='__main__':asyncio.run(main())
