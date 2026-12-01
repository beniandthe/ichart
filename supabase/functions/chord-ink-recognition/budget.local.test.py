"""Local-only SQL assertions; never reads Supabase URL/credentials.
Start a disposable PostgreSQL on 127.0.0.1:55491, install migration, then run.
The test intentionally changes ONLY its localhost fixture policy/counters.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import json, subprocess, uuid

PSQL = ['/opt/homebrew/bin/psql', '-h', '127.0.0.1', '-p', '55491', '-U', 'cloudtest', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-qAt']
checks=[]
def sql(query, succeeds=True):
    r=subprocess.run(PSQL+['-c',query],capture_output=True,text=True)
    assert (r.returncode==0)==succeeds, r.stderr
    return r.stdout.strip()
def check(name, expected, query):
    got=sql(query)
    assert got==expected, (name,expected,got)
    checks.append(name)
def reset(minute=120,day=2000,total=10000):
    sql(f"truncate private.cloud_chord_recognition_daily_counts, private.cloud_chord_recognition_minute_counts; update private.cloud_chord_recognition_budget_policy set enabled=true,owner_minute_limit={minute},owner_day_limit={day},global_day_limit={total}")
def reserve(owner=None):
    return sql(f"set role service_role; select public.reserve_cloud_chord_recognition('{owner or OWNER}','{uuid.uuid4()}')")
OWNER=str(uuid.uuid4())
check('production defaults use conservative 10000 global daily cap','120|2000|10000',"select owner_minute_limit,owner_day_limit,global_day_limit from private.cloud_chord_recognition_budget_policy")
check('anonymous has no RPC execution','f',"select has_function_privilege('anon','public.reserve_cloud_chord_recognition(uuid,uuid)','execute')")
check('authenticated has no RPC execution','f',"select has_function_privilege('authenticated','public.reserve_cloud_chord_recognition(uuid,uuid)','execute')")
check('service role has RPC execution','t',"select has_function_privilege('service_role','public.reserve_cloud_chord_recognition(uuid,uuid)','execute')")
check('service private schema still inaccessible','f',"select has_schema_privilege('service_role','private','usage')")
check('all three tables use RLS','3',"select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='private' and c.relname like 'cloud_chord_recognition_%' and c.relrowsecurity")
check('service role has no direct table access','f',"select has_table_privilege('service_role','private.cloud_chord_recognition_budget_policy','select')")
for role in ['anon','authenticated']:
    sql(f"set role {role}; select public.reserve_cloud_chord_recognition('{OWNER}','{uuid.uuid4()}')",False)
    checks.append(f'{role} RPC invocation rejected')
sql(f"select public.reserve_cloud_chord_recognition('{OWNER}','{uuid.uuid4()}')",False)
checks.append('owner invocation cannot bypass explicit service guard')
reset(minute=2)
assert [reserve(),reserve(),reserve()]==['t','t','f'];checks.append('owner minute limit enforced')
check('denied call did not increment global','2',"select requests from private.cloud_chord_recognition_daily_counts where owner_id='00000000-0000-0000-0000-000000000000'")
reset(day=2)
assert [reserve(),reserve(),reserve()]==['t','t','f'];checks.append('owner daily limit enforced')
reset(total=2)
assert [reserve(str(uuid.uuid4())),reserve(str(uuid.uuid4())),reserve(str(uuid.uuid4()))]==['t','t','f'];checks.append('global day cap enforced across owners')
reset()
sql('update private.cloud_chord_recognition_budget_policy set enabled=false')
assert reserve()=='f';checks.append('operator kill switch fails closed')
reset()
sql('delete from private.cloud_chord_recognition_budget_policy')
assert reserve()=='f';checks.append('missing policy fails closed')
sql('insert into private.cloud_chord_recognition_budget_policy(singleton) values(true)')
reset()
check('null owner denied','f',f"set role service_role; select public.reserve_cloud_chord_recognition(null,'{uuid.uuid4()}')")
check('null request denied','f',f"set role service_role; select public.reserve_cloud_chord_recognition('{OWNER}',null)")
reset(minute=600,day=20000,total=10)
with ThreadPoolExecutor(max_workers=16) as pool:
    results=list(pool.map(lambda _: reserve(str(uuid.uuid4())),range(40)))
assert results.count('t')==10 and results.count('f')==30;checks.append('40 concurrent workers respect global cap exactly')
check('concurrent global counter exact','10',"select requests from private.cloud_chord_recognition_daily_counts where owner_id='00000000-0000-0000-0000-000000000000'")
reset(minute=7,day=20000,total=100000)
with ThreadPoolExecutor(max_workers=16) as pool:
    results=list(pool.map(lambda _: reserve(),range(40)))
assert results.count('t')==7 and results.count('f')==33;checks.append('40 concurrent workers respect per-owner minute cap exactly')
reset()
assert reserve()=='t'
sql("update private.cloud_chord_recognition_minute_counts set bucket_start=bucket_start-interval '1 minute',requests=120")
assert reserve()=='t';checks.append('minute window resets without extending prior window')
reset()
assert reserve()=='t'
sql("update private.cloud_chord_recognition_daily_counts set budget_day=budget_day-1,requests=2000")
assert reserve()=='t';checks.append('UTC day window resets')
reset()
print(json.dumps({'passed':len(checks),'failed':0,'host':'127.0.0.1:55491','productionAccessed':False,'checks':checks},indent=2))
