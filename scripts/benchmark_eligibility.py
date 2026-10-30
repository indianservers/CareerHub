"""Create an isolated, clearly synthetic 20k-student dataset and measure actual eligibility work."""
import asyncio
import gc
import json
import sys
import time
from pathlib import Path
from uuid import uuid5,NAMESPACE_DNS
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sqlalchemy import text,event
from backend.app.core import engine,Session
from backend.app.operations.eligibility import bulk_facts,evaluate,validate_rule

INSTITUTION=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
DEPARTMENT=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.department'))
SCHEME=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.scheme'))
COUNT=20000


async def run(seed_only=False):
    async with engine.begin()as connection:
        params={'institution':INSTITUTION,'department':DEPARTMENT,'scheme':SCHEME,'count':COUNT}
        await connection.execute(text("INSERT INTO institutions (id,name,code,config,editable_fields,created_at,updated_at) VALUES (:institution,'SYNTHETIC BENCHMARK Institute — 20000 test students','SYNTH-BENCH-20K','{}','[]',now(),now()) ON CONFLICT DO NOTHING"),params)
        await connection.execute(text("INSERT INTO departments (id,institution_id,name,code,created_at,updated_at) VALUES (:department,:institution,'SYNTHETIC Computer Science','CSE',now(),now()) ON CONFLICT DO NOTHING"),params)
        await connection.execute(text("INSERT INTO grading_schemes (id,institution_id,name,scale,attempt_policy,created_at,updated_at) VALUES (:scheme,:institution,'SYNTHETIC benchmark scale 10',10,'latest',now(),now()) ON CONFLICT DO NOTHING"),params)
        statements=[
        ("students",'''INSERT INTO students (id,institution_id,full_name,first_name,roll_number,registration_number,status,identity,student_code,department_id,expected_graduation_year,record_version,profile_verification_status,created_at,updated_at)
          SELECT md5('bench-student-'||i)::uuid,:institution,'SYNTHETIC Benchmark Student '||i,'SYNTHETIC','BENCH-'||i,'BENCH-REG-'||i,'active','{}','SYNTH-BENCH-'||i,:department,2026,1,'verified',now(),now() FROM generate_series(1,:count)i ON CONFLICT DO NOTHING'''),
        ("qualifications",'''INSERT INTO student_qualifications (id,institution_id,student_id,data,verification,record_version,qualification_type,institution_name,percentage,passing_year,education_gap_months,created_at,updated_at)
          SELECT md5('bench-qual-'||i||'-'||level)::uuid,:institution,md5('bench-student-'||i)::uuid,'{}','verified',1,level,'SYNTHETIC School',60+(i%41),CASE WHEN level='class10' THEN 2019 ELSE 2021 END,0,now(),now() FROM generate_series(1,:count)i CROSS JOIN (VALUES ('class10'),('class12'))q(level) ON CONFLICT DO NOTHING'''),
        ("degree enrollments",'''INSERT INTO student_degree_enrollments (id,institution_id,student_id,university,grading_scheme_id,start_year,expected_end_year,semester_count,entry_semester,status,verification,record_version,created_at,updated_at)
          SELECT md5('bench-degree-'||i)::uuid,:institution,md5('bench-student-'||i)::uuid,'SYNTHETIC University',:scheme,2022,2026,8,1,'enrolled','verified',1,now(),now() FROM generate_series(1,:count)i ON CONFLICT DO NOTHING'''),
        ("160000 semesters",'''INSERT INTO student_semesters (id,institution_id,student_id,degree_enrollment_id,number,sgpa,cgpa,total_credits,earned_credits,academic_year,verification,record_version,created_at,updated_at)
          SELECT md5('bench-sem-'||i||'-'||s)::uuid,:institution,md5('bench-student-'||i)::uuid,md5('bench-degree-'||i)::uuid,s,6+(i%31)/10.0,6+(i%31)/10.0,4,CASE WHEN i%7=0 AND s=8 THEN 0 ELSE 4 END,'SYNTHETIC-2026','verified',1,now(),now() FROM generate_series(1,:count)i CROSS JOIN generate_series(1,8)s ON CONFLICT DO NOTHING'''),
        ("160000 subjects",'''INSERT INTO student_subjects (id,institution_id,student_id,semester_id,subject_code,subject_name,category,credits,maximum_internal_marks,maximum_external_marks,record_version,created_at,updated_at)
          SELECT md5('bench-sub-'||i||'-'||s)::uuid,:institution,md5('bench-student-'||i)::uuid,md5('bench-sem-'||i||'-'||s)::uuid,'SYN'||s,'SYNTHETIC Subject '||s,'core',4,30,70,1,now(),now() FROM generate_series(1,:count)i CROSS JOIN generate_series(1,8)s ON CONFLICT DO NOTHING'''),
        ("160000 exam attempts",'''INSERT INTO student_subject_attempts (id,institution_id,student_id,subject_id,attempt_number,exam_type,exam_date,internal_marks,external_marks,grade,grade_points,result_status,verification,record_version,created_at,updated_at)
          SELECT md5('bench-attempt-'||i||'-'||s)::uuid,:institution,md5('bench-student-'||i)::uuid,md5('bench-sub-'||i||'-'||s)::uuid,1,'regular','2026-06-01',25,CASE WHEN i%7=0 AND s=8 THEN 10 ELSE 60 END,CASE WHEN i%7=0 AND s=8 THEN 'F' ELSE 'A' END,CASE WHEN i%7=0 AND s=8 THEN 0 ELSE 6+(i%31)/10.0 END,CASE WHEN i%7=0 AND s=8 THEN 'failed' ELSE 'passed' END,'verified',1,now(),now() FROM generate_series(1,:count)i CROSS JOIN generate_series(1,8)s ON CONFLICT DO NOTHING'''),
        ("skills",'''INSERT INTO student_skills (id,institution_id,student_id,data,verification,record_version,name,category,proficiency,created_at,updated_at)
          SELECT md5('bench-skill-'||i)::uuid,:institution,md5('bench-student-'||i)::uuid,'{}','pending',1,'Python','Programming','intermediate',now(),now() FROM generate_series(1,:count)i ON CONFLICT DO NOTHING'''),
        ]
        for label,statement in statements:
            await connection.execute(text(statement),params);print('Prepared synthetic '+label,flush=True)
        for table in ['students','student_qualifications','student_degree_enrollments','student_semesters','student_subjects','student_subject_attempts','student_skills']:
            await connection.execute(text('ANALYZE '+table))
    if seed_only:
        return
    expression=validate_rule({'op':'and','children':[{'field':'department','operator':'in','value':['CSE','IT']},{'field':'class10_percentage','operator':'gte','value':70},{'field':'class12_percentage','operator':'gte','value':70},{'field':'degree_cgpa','operator':'gte','value':'7'},{'field':'active_backlogs','operator':'eq','value':0},{'field':'graduation_year','operator':'eq','value':2026}]})
    runs=[]
    for run in range(2):
        counter=[0]
        def count(*args):counter[0]+=1
        event.listen(engine.sync_engine,'before_cursor_execute',count)
        started=time.perf_counter()
        try:
            async with Session()as session:
                facts=await bulk_facts(session,INSTITUTION)
                counts={'eligible':0,'ineligible':0,'pending':0}
                for record in facts.values():
                    result,_=evaluate(expression,record);counts['eligible'if result is True else'ineligible'if result is False else'pending']+=1
                assert len(facts)==COUNT
        finally:event.remove(engine.sync_engine,'before_cursor_execute',count)
        elapsed=time.perf_counter()-started
        runs.append({'students':len(facts),'seconds':round(elapsed,3),'queries':counter[0],'counts':counts,'scope':'Full fact retrieval plus six-condition deterministic evaluation; excludes persisted evaluation/export writes'})
        print(json.dumps(runs[-1]),flush=True);del facts;gc.collect()
    Path('.runtime/eligibility-benchmark.json').write_text(json.dumps({'synthetic_institution_id':INSTITUTION,'dataset':{'students':COUNT,'semesters':160000,'subjects':160000,'attempts':160000,'qualifications':40000},'runs':runs},indent=2))
    await engine.dispose()


if __name__=='__main__':
    asyncio.run(run())
