"""Apply deployment roles to an already migrated PostgreSQL database.

Supply DATABASE_ADMIN_URL privately through the process environment and a
protected JSON file containing the six password keys in database_roles.ROLES.
No credentials are printed or accepted as command-line arguments.
"""
import argparse,asyncio,json,os,ssl,sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.database_roles import provision

async def run():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--password-file',type=Path,required=True)
    args=parser.parse_args()
    password_file=args.password_file.resolve(strict=True)
    workspace=Path(__file__).resolve().parents[1]
    if password_file.is_relative_to(workspace):raise ValueError('Store service passwords outside the repository with restricted file permissions')
    passwords=json.loads(password_file.read_text(encoding='utf-8'))
    url=make_url(os.environ['DATABASE_ADMIN_URL'])
    if url.get_backend_name()!='postgresql':raise ValueError('PostgreSQL is required')
    tls=ssl.create_default_context() if os.environ.get('ENVIRONMENT')=='production' else None
    connection=await asyncpg.connect(host=url.host,port=url.port or 5432,user=url.username,password=url.password,database=url.database,ssl=tls)
    try:
        async with connection.transaction():report=await provision(connection,passwords)
        print(json.dumps(report,indent=2))
    finally:await connection.close()

if __name__=='__main__':
    try:asyncio.run(run())
    except Exception as error:
        # Drivers can embed connection values in errors; keep CLI output inert.
        print('Database provisioning failed ('+type(error).__name__+'). No credentials were printed.',file=sys.stderr)
        raise SystemExit(1)
