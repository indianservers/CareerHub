"""Set SCRAM password authentication on this project's isolated PostgreSQL cluster."""
import asyncio
import secrets
from pathlib import Path
import asyncpg


async def run():
    env = Path('.env')
    text = env.read_text()
    if 'placement@127' not in text:
        print('Database credentials already configured.')
        return
    password = secrets.token_hex(24)
    connection = await asyncpg.connect(user='placement', database='postgres', host='127.0.0.1', port=55434)
    await connection.execute("ALTER ROLE placement PASSWORD '" + password + "'")
    env.write_text(text.replace('placement@127', 'placement:' + password + '@127'))
    path = Path('.runtime/pgdata/pg_hba.conf').resolve()
    expected = Path('.runtime/pgdata').resolve()
    assert path.parent == expected
    path.write_text(path.read_text().replace('trust', 'scram-sha-256'))
    await connection.execute('SELECT pg_reload_conf()')
    await connection.close()
    print('Project database now requires SCRAM authentication. Credentials are stored only in ignored .env.')


asyncio.run(run())
