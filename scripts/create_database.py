import asyncio
import asyncpg


async def run():
    connection = await asyncpg.connect(user='placement', database='postgres', host='127.0.0.1', port=55434)
    if not await connection.fetchval("SELECT 1 FROM pg_database WHERE datname='placement'"):
        await connection.execute('CREATE DATABASE placement')
    await connection.close()


asyncio.run(run())
