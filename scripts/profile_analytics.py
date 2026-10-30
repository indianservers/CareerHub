"""Inspect read-only SQL plans on the isolated synthetic benchmark institution."""
import asyncio,json,sys,time
from pathlib import Path
from uuid import uuid5,NAMESPACE_DNS
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select,event
from backend.app.core import Session,engine
from backend.app.models import User
from backend.app.lifecycle.analytics import analytics
captured=[]
def before(conn,cursor,statement,parameters,context,many):context._p3_start=time.perf_counter()
def after(conn,cursor,statement,parameters,context,many):captured.append((time.perf_counter()-context._p3_start,statement,parameters))
async def main():
 event.listen(engine.sync_engine,'before_cursor_execute',before);event.listen(engine.sync_engine,'after_cursor_execute',after)
 try:
  async with Session()as session:
   actor=await session.scalar(select(User).where(User.email=='grid-benchmark.synthetic@campus.local'))
   assert actor.institution_id==str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
   start=time.perf_counter();await analytics(date_from=None,date_to=None,department_id=None,batch_id=None,actor=actor,session=session);duration=time.perf_counter()-start
 finally:
  event.remove(engine.sync_engine,'before_cursor_execute',before);event.remove(engine.sync_engine,'after_cursor_execute',after)
 plans=[]
 async with engine.connect()as connection:
  for elapsed,statement,parameters in sorted(captured,key=lambda row:row[0],reverse=True)[:3]:
   result=await connection.exec_driver_sql('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) '+statement,parameters)
   plans.append({'seconds':elapsed,'sql':statement,'plan':result.scalar()})
 Path('.runtime/analytics-query-plans-after.json').write_text(json.dumps({'service_seconds':duration,'queries':len(captured),'plans':plans},default=str,indent=2))
 print('Read-only analytics service seconds:',round(duration,3),'; plans saved privately; no accounts activated.')
 await engine.dispose()
asyncio.run(main())
