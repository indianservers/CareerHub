import pytest
from pydantic import ValidationError
from backend.app.core import Settings, database_engine_options, settings


def test_small_pool_applies_to_postgres_and_preserves_sqlite_compatibility(monkeypatch):
    monkeypatch.setattr(settings(), 'database_pool_size', 1)
    monkeypatch.setattr(settings(), 'database_max_overflow', 0)
    monkeypatch.setattr(settings(), 'database_pool_timeout', 10)
    options = database_engine_options('postgresql+asyncpg://example/placement')
    assert (options['pool_size'], options['max_overflow'], options['pool_timeout']) == (1, 0, 10)
    assert 'pool_size' not in database_engine_options('sqlite+aiosqlite:///:memory:')


def test_unbounded_or_invalid_pool_values_are_rejected():
    for overrides in [{'database_pool_size': 0}, {'database_max_overflow': -1}, {'database_pool_timeout': 0}]:
        with pytest.raises(ValidationError):
            Settings(database_url='sqlite+aiosqlite:///:memory:', jwt_secret='x' * 40, **overrides)
