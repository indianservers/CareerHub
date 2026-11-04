"""Application-side tenant filters and relationship validation.

PostgreSQL RLS and migration triggers remain the authoritative SQL boundary.
These guards also protect local ORM sessions and SQLite regression tests.
"""
from fastapi import HTTPException
from sqlalchemy import Uuid, bindparam, event, inspect, select
from sqlalchemy.orm import Session, with_loader_criteria
from .models import Scoped


@event.listens_for(Session, 'do_orm_execute')
def scope_statement(state):
    tenant_id = state.session.info.get('tenant_id')
    if tenant_id and (state.is_select or state.is_update or state.is_delete):
        tenant_param = bindparam('portal_tenant_id', tenant_id, type_=Uuid(as_uuid=False))
        state.statement = state.statement.options(with_loader_criteria(
            Scoped, lambda model: model.institution_id == tenant_param, include_aliases=True))


@event.listens_for(Session, 'before_flush')
def validate_relationships(session, flush_context, instances):
    tenant_id = session.info.get('tenant_id')
    records = set(session.new) | set(session.dirty)
    pending_records = {(item.__table__.name, getattr(item, 'id', None)): item
                       for item in session.new if hasattr(item, '__table__')}
    connection = session.connection()
    linked_tenants = {}
    for record in records:
        if not isinstance(record, Scoped):
            continue
        state = inspect(record)
        if state.persistent and state.attrs.institution_id.history.has_changes():
            raise HTTPException(422, 'Institution ownership cannot be changed')
        if tenant_id and record.institution_id != tenant_id:
            raise HTTPException(403, 'Record belongs to another college')
        for column in record.__table__.columns:
            value = getattr(record, column.key, None)
            if value is None:
                continue
            for fk in column.foreign_keys:
                target = fk.column.table
                if 'institution_id' not in target.c:
                    continue
                pending = pending_records.get((target.name, value))
                key = (target.name, value)
                if pending is not None:
                    linked_tenant = pending.institution_id
                else:
                    if key not in linked_tenants:
                        linked_tenants[key] = connection.scalar(select(target.c.institution_id).where(fk.column == value))
                    linked_tenant = linked_tenants[key]
                if linked_tenant is not None and linked_tenant != record.institution_id:
                    raise HTTPException(422, 'Related records must belong to the same college')
