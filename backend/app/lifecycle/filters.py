"""Bounded deterministic SQL predicates for persisted eligibility snapshots."""
import json
from decimal import Decimal
from fastapi import HTTPException
from sqlalchemy import and_, or_, cast, Numeric, Text
from ..operations.eligibility import validate_rule, FIELDS

def expression_filter(facts,expression):
    node=validate_rule(expression,allow_rejections=True)
    def build(node):
        if 'op'in node:return (and_ if node['op']=='and'else or_)(*[build(child)for child in node['children']])
        key,operator,value=node['field'],node['operator'],node.get('value')
        column=facts[key].as_string()
        if operator=='exists':return column.is_not(None)
        if operator=='not_exists':return column.is_(None)
        if FIELDS[key]=='number':
            column=cast(column,Numeric);value=[Decimal(str(v))for v in value]if isinstance(value,list)else Decimal(str(value))
        if FIELDS[key]=='bool':column=facts[key].as_boolean()
        if operator=='eq':return column==value
        if operator=='ne':return column!=value
        if operator=='gt':return column>value
        if operator=='gte':return column>=value
        if operator=='lt':return column<value
        if operator=='lte':return column<=value
        if operator=='between':return column.between(*value)
        if operator=='in':return column.in_(value)
        if operator=='not_in':return column.not_in(value)
        if operator=='contains':
            if FIELDS[key]=='list':return and_(*[cast(facts[key],Text).contains(json.dumps(v),autoescape=True)for v in(value if isinstance(value,list)else[value])])
            return column.contains(str(value),autoescape=True)
        raise HTTPException(422,'Unsupported filter')
    return build(node)

def parse_filter(value):
    if not value:return None
    try:return json.loads(value)
    except(ValueError,TypeError):raise HTTPException(422,'Invalid filter expression')
