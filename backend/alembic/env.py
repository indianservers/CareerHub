import asyncio
from alembic import context
from sqlalchemy.ext.asyncio import create_async_engine
from backend.app.core import Base, settings
from backend.app import models


def configure(connection):
    context.configure(connection=connection, target_metadata=Base.metadata, compare_type=True)
    with context.begin_transaction():
        context.run_migrations()


async def run():
    engine = create_async_engine(settings().database_url)
    async with engine.connect() as connection:
        await connection.run_sync(configure)
    await engine.dispose()


asyncio.run(run())
