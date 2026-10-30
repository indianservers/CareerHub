"""200 executable officer commands, backed by the existing scoped grid API."""
import re
from fastapi import HTTPException
from .grids.router import GridQuery, rows

# module, label, group column, facet column/values, completeness field, sort field
DATASETS = [
    ('students', 'students', 'department', 'status', 'active', 'passed', 'department', 'cgpa'),
    ('academics', 'academic records', 'department', 'verification', 'verified', 'pending', 'sgpa', 'sgpa'),
    ('backlogs', 'backlog attempts', 'department', 'result', 'failed', 'absent', 'exam_date', 'attempt'),
    ('skills', 'student skills', 'skill', 'verification', 'verified', 'pending', 'proficiency', 'skill'),
    ('certifications', 'certifications', 'issuer', 'verification', 'verified', 'pending', 'expiry_date', 'expiry_date'),
    ('companies', 'companies', 'industry', 'status', 'active', 'prospect', 'website', 'name'),
    ('contacts', 'HR contacts', 'company', 'status', 'active', 'inactive', 'designation', 'name'),
    ('follow-ups', 'company follow-ups', 'priority', 'status', 'pending', 'completed', 'due_at', 'due_at'),
    ('communications', 'communication deliveries', 'channel', 'status', 'sent', 'failed', 'read_at', 'attempts'),
    ('jobs', 'job openings', 'company', 'status', 'open', 'closed', 'deadline', 'deadline'),
    ('drives', 'recruitment drives', 'academic_year', 'status', 'published', 'draft', 'scheduled_at', 'scheduled_at'),
    ('applications', 'applications', 'company', 'status', 'shortlisted', 'rejected', 'job_role', 'applied_at'),
    ('interviews', 'interviews', 'company', 'status', 'scheduled', 'completed', 'venue', 'scheduled_at'),
    ('attendance', 'interview attendance records', 'company', 'status', 'present', 'absent', 'scheduled_at', 'scheduled_at'),
    ('results', 'assessment results', 'title', 'result', 'cleared', 'rejected', 'score', 'score'),
    ('offers', 'offers', 'currency', 'status', 'released', 'accepted', 'deadline', 'offered_at'),
    ('joining', 'joining records', 'company', 'status', 'joined', 'accepted', 'joining_date', 'joining_date'),
    ('reports', 'placement records', 'company', 'status', 'accepted', 'released', 'joining_date', 'offered_at'),
    ('shortlists', 'shortlists', 'drive', 'finalized', True, False, 'approved_at', 'name'),
    ('eligible', 'eligibility results', 'department', 'status', 'eligible', 'ineligible', 'cgpa', 'cgpa'),
]


def build_catalog():
    catalog = []
    for module, label, group, facet, first, second, missing, sort in DATASETS:
        title = lambda key: key.replace('_', ' ')
        entries = [
            ('list', f'Show recent {label}', f'Up to 10 {label}, most recently updated first, with the matching total.', {'sorts': [{'field': 'updated_at', 'direction': 'desc'}]}),
            ('count', f'Count all {label}', f'Exact number of visible {label} in this institution; no individual records returned.', {}),
            ('search', f'Search {label} for {{query}}', f'Up to 10 {label} matching the supplied text in the API’s searchable text columns, plus the total.', {}),
            ('group', f'Break down {label} by {title(group)}', f'Counts of {label} grouped by {title(group)}. Missing values are labelled “Not recorded”.', {'group': group}),
            ('first', f"Show {'finalized' if first is True else str(first)} {label}", f'Up to 10 {label} with {title(facet)} = {str(first).lower()}, plus the matching total.', {'filters': {'field': facet, 'operator': 'eq', 'value': first}}),
            ('second', f"Show {'draft' if second is False else str(second)} {label}", f'Up to 10 {label} with {title(facet)} = {str(second).lower()}, plus the matching total.', {'filters': {'field': facet, 'operator': 'eq', 'value': second}}),
            ('missing', f'Show {label} without {title(missing)}', f'Up to 10 {label} whose {title(missing)} is empty, plus the matching total. Missing does not imply failed.', {'filters': {'field': missing, 'operator': 'empty'}}),
            ('recorded', f'Show {label} with {title(missing)} recorded', f'Up to 10 {label} whose {title(missing)} is recorded, plus the matching total.', {'filters': {'field': missing, 'operator': 'not_empty'}}),
            ('ascending', f'Sort {label} by {title(sort)} ascending', f'Up to 10 {label} ordered by {title(sort)} from low to high / A–Z / oldest first; nulls last.', {'sorts': [{'field': sort, 'direction': 'asc'}]}),
            ('descending', f'Sort {label} by {title(sort)} descending', f'Up to 10 {label} ordered by {title(sort)} from high to low / Z–A / newest first; nulls last.', {'sorts': [{'field': sort, 'direction': 'desc'}]}),
        ]
        for action, command, expected, payload in entries:
            catalog.append({'id': f'{module}.{action}', 'number': len(catalog)+1,
                'category': label.title(), 'command': command, 'expected_result': expected,
                'api': f'POST /api/v1/grids/{module}/query', 'module': module, 'action': action,
                'payload': {'page': 1, 'size': 10, **payload}, 'requires_query': action == 'search',
                'access': 'Placement officer only', 'mode': 'Read-only', 'path': '/grids/' + module})
    return catalog


CATALOG = build_catalog()
BY_ID = {c['id']: c for c in CATALOG}


def recognize(message):
    value = ' '.join(message.strip().rstrip('.?!').split())
    for item in CATALOG:
        template = item['command']
        if '{query}' in template:
            prefix = template.split('{query}')[0]
            if value.casefold().startswith(prefix.casefold()):
                return item['id'], value[len(prefix):].strip().strip('"\'')
        elif value.casefold() == template.casefold():
            return item['id'], ''
    match = re.fullmatch(r'(?:command\s+)?(\d{1,3})', value, re.I)
    if match and 1 <= int(match[1]) <= len(CATALOG):
        return CATALOG[int(match[1])-1]['id'], ''
    return None


async def execute(command_id, query, session, actor, *, page=1, count_only=False, direction=None):
    from .ruhi_context import Context, seal
    item = BY_ID.get(command_id)
    if not item:
        raise HTTPException(422, 'Choose a supported command from the 200-command library')
    if item['requires_query'] and (not query.strip() or query.strip() == '{query}'):
        return {'reply': 'Please provide the search text for this command.', 'records': [], 'command_id': command_id}
    if not item['requires_query'] and query.strip():
        raise HTTPException(422, 'This command does not accept additional search filters')
    if len(query) > 100:
        raise HTTPException(422, 'Search text must be at most 100 characters')
    state = Context(command_id=command_id, query=query, page=page, count_only=count_only, direction=direction)
    payload = {**item['payload'], 'page': state.page, 'q': query.strip() if item['requires_query'] else ''}
    if direction:
        sort_field = next(d[-1] for d in DATASETS if d[0] == item['module'])
        payload['sorts'] = [{'field': sort_field, 'direction': direction}]
    result = await rows(item['module'], GridQuery.model_validate(payload), actor=actor, session=session)
    records = []
    group_count = len(result['groups'])
    if count_only or item['action'] == 'count':
        reply = f"{result['total']} matching {item['category'].lower()} records."
    elif item['action'] == 'group':
        records = [{'title': str(g['value']) if g['value'] is not None else 'Not recorded',
                    'detail': f"{g['count']} records", 'path': item['path']} for g in result['groups'][:50]]
        reply = f"{result['total']} records across {group_count} groups. Showing up to 50 groups."
    else:
        for row in result['items']:
            visible = {k: v for k, v in row.items() if k not in {'id', 'record_version', 'updated_at'} and not k.endswith('_id')}
            heading = row.get('name') or row.get('title') or row.get('skill') or row.get('subject') or item['category']
            detail = ' · '.join(f"{k.replace('_', ' ')}: {v}" for k, v in visible.items() if v is not None and str(v) != str(heading))[:1800]
            records.append({'title': str(heading), 'detail': detail, 'path': '/students/' + row['student_id'] if row.get('student_id') else item['path']})
        reply = f"{result['total']} matching records. Page {page}; showing {len(records)}."
    pageable = not count_only and item['action'] not in {'count', 'group'}
    suggestions = []
    if pageable and page * 10 < result['total']: suggestions.append('Next page')
    if pageable and page > 1: suggestions.append('Previous page')
    if pageable: suggestions.extend(['Count these', 'Sort descending', 'Sort ascending'])
    if count_only or item['action'] == 'count': suggestions.append('Show these records')
    return {'reply': reply, 'records': records, 'command_id': command_id, 'total': result['total'],
            'source_api': item['api'], 'expected_result': item['expected_result'],
            'context': seal(state, actor), 'suggestions': suggestions, 'page': page,
            'query_details': {'dataset': item['category'], 'filters': payload.get('filters'),
                'search': payload['q'], 'sorts': payload.get('sorts', []), 'page': page},
            'notice': 'Live institution-scoped data. Read-only; no records changed.'}
