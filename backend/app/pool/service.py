import math
import re
from datetime import date, time, datetime
from fastapi import HTTPException
from .schemas import FormField


def evaluate(rules, facts):
    reasons = []
    for rule, key in [('degrees', 'degree'), ('branches', 'branch'), ('graduation_years', 'graduation_year')]:
        if rules.get(rule) and facts.get(key) not in rules[rule]:
            reasons.append(f'{key}: does not match permitted values')
    for rule, key in [('minimum_tenth', 'tenth'), ('minimum_twelfth', 'twelfth'), ('minimum_cgpa', 'cgpa')]:
        if rules.get(rule) is not None and (facts.get(key) is None or facts[key] < rules[rule]):
            reasons.append(f'{key}: missing or below minimum')
    for rule, key in [('maximum_active_backlogs', 'active_backlogs'), ('maximum_historical_backlogs', 'historical_backlogs')]:
        if rules.get(rule) is not None and (facts.get(key) is None or facts[key] > rules[rule]):
            reasons.append(f'{key}: missing or exceeds limit')
    for key in ['skills', 'certifications']:
        missing = {x.casefold() for x in rules.get(key, [])} - {x.casefold() for x in facts.get(key, [])}
        if missing:
            reasons.append(f'{key}: missing {", ".join(sorted(missing))}')
    return {'outcome': 'ineligible' if reasons else 'eligible', 'reasons': reasons, 'rules': rules, 'facts': facts}


def ensure(condition):
    if not condition:
        raise ValueError('Invalid value')


def validate_values(fields, values):
    if set(values) - {f['id'] for f in fields}:
        raise HTTPException(422, 'Unknown response fields')
    clean = {}
    errors = {}
    for definition in fields:
        field = FormField.model_validate(definition)
        if field.visible_when and clean.get(field.visible_when.field) != field.visible_when.equals:
            continue
        if field.type in {'heading', 'description'}:
            continue
        value = values.get(field.id)
        if value is None or value == '' or value == [] or (field.type == 'consent' and value is False):
            if field.required:
                errors[field.id] = 'Required'
            continue
        try:
            if field.type == 'consent':
                ensure(value is True)
            elif field.type in {'number', 'rating', 'linear_scale'}:
                ensure(type(value) in {int, float} and math.isfinite(value))
                ensure(field.minimum is None or value >= field.minimum)
                ensure(field.maximum is None or value <= field.maximum)
            elif field.type in {'checkboxes', 'multi_select'}:
                ensure(isinstance(value, list) and len(value) <= len(field.options) and all(isinstance(v, str) and v in field.options for v in value))
                ensure(len(value) == len(set(value)))
            else:
                ensure(isinstance(value, str) and len(value) <= field.max_length)
                if field.type == 'email':
                    ensure(re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', value))
                if field.type in {'dropdown', 'radio'}:
                    ensure(value in field.options)
                if field.type == 'date':
                    date.fromisoformat(value)
                if field.type == 'time':
                    time.fromisoformat(value)
            clean[field.id] = value
        except (ValueError, TypeError):
            errors[field.id] = 'Invalid value'
    if errors:
        raise HTTPException(422, errors)
    return clean


def transition(current, target, stages, eligibility):
    if current in {'joined', 'ineligible', 'rejected', 'withdrawn', 'no_show'}:
        raise HTTPException(409, 'This application is closed')
    if target in {'rejected', 'withdrawn', 'no_show'}:
        return
    if current in {'registered', 'verification_pending'}:
        expected = eligibility['outcome']
    elif current in stages and stages.index(current) + 1 < len(stages):
        expected = stages[stages.index(current) + 1]
    else:
        expected = None
    if target != expected:
        raise HTTPException(409, f'Next permitted stage: {expected or "none"}')


def safe_cell(value):
    text = '' if value is None else str(value)
    return "'" + text if text.lstrip().startswith(('=', '+', '-', '@', '\t', '\r', '\n')) else text
