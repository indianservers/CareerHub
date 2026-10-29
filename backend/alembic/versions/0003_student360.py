"""Student 360 normalized records, UUID ownership and preserved legacy metadata."""
import json
import uuid
from datetime import date
from decimal import Decimal, InvalidOperation
from pathlib import Path
from alembic import op
import sqlalchemy as sa

revision = '0003'
down_revision = '0002'
branch_labels = None
depends_on = None


def upgrade():
    connection = op.get_bind()
    for statement in Path(__file__).with_name('0003_schema.sql').read_text(encoding='utf-8').split(';'):
        if statement.strip():
            connection.execute(sa.text(statement))
    connection.execute(sa.text("UPDATE students SET student_code='STU-' || upper(substr(id::text,1,8)), first_name=full_name, profile_verification_status='pending', enrollment_status='enrolled', transfer_status='none', admission_mode='regular', lateral_entry_flag=false, record_version=1"))
    tables = {
        'student_contacts': {'contact_type': ('contact_type',), 'value': ('value',), 'label': ('label',)},
        'student_guardians': {'relationship': ('relationship',), 'name': ('name', 'full_name'), 'occupation': ('occupation',), 'employer': ('employer',), 'phone': ('mobile', 'phone'), 'email': ('email',)},
        'student_addresses': {'address_type': ('type', 'address_type'), 'line1': ('address', 'line1'), 'line2': ('line2',), 'city': ('city',), 'state': ('state',), 'country': ('country',), 'postal_code': ('postal_code',)},
        'student_qualifications': {'qualification_type': ('level', 'qualification_type'), 'institution_name': ('institution', 'institution_name'), 'board_or_university': ('board', 'board_or_university'), 'passing_year': ('passing_year',), 'marks_obtained': ('marks', 'marks_obtained'), 'maximum_marks': ('maximum_marks',), 'percentage': ('percentage',), 'grade': ('grade',), 'result_status': ('result', 'result_status')},
        'student_skills': {'name': ('name',), 'category': ('category',), 'proficiency': ('proficiency',)},
        'student_certifications': {'title': ('title',), 'issuer': ('issuer',), 'issue_date': ('issue_date',), 'expiry_date': ('expiry_date',), 'credential_id': ('credential_id',), 'verification_url': ('verification_url',)},
        'student_projects': {'title': ('title',), 'description': ('description',), 'technologies': ('technologies',), 'contribution': ('contribution',), 'repository_url': ('repository', 'repository_url'), 'demo_url': ('demo', 'demo_url')},
        'student_internships': {'employer': ('company', 'employer'), 'position': ('role', 'position'), 'start_date': ('start_date',), 'end_date': ('end_date',), 'outcome': ('outcome',)},
    }
    metadata = sa.MetaData()
    metadata.reflect(bind=connection)
    for name, mapping in tables.items():
        table = metadata.tables[name]
        for row in connection.execute(sa.select(table)).mappings().all():
            original = row['data'] or {}
            changes = {'record_version': 1}
            for target, candidates in mapping.items():
                value = next((original[key] for key in candidates if original.get(key) not in (None, '')), None)
                if value is None:
                    continue
                kind = table.c[target].type
                try:
                    if isinstance(kind, sa.Numeric):
                        value = Decimal(str(value))
                        if not value.is_finite():
                            continue
                    elif isinstance(kind, sa.Integer):
                        value = int(value)
                    elif isinstance(kind, sa.Date):
                        value = date.fromisoformat(str(value))
                except (ValueError, TypeError, InvalidOperation):
                    # Original is retained verbatim in the private legacy metadata column.
                    continue
                if target == 'qualification_type':
                    value = {'10th': 'class10', '12th': 'class12'}.get(str(value).lower(), str(value).lower())
                changes[target] = value
            connection.execute(table.update().where(table.c.id == row['id']).values(**changes))
            if name == 'student_contacts' and not changes.get('value'):
                contacts = [(key, kind) for key, kind in [('college_email', 'email'), ('personal_email', 'email'), ('mobile', 'phone'), ('alternate_mobile', 'phone')] if original.get(key)]
                for index, (key, kind) in enumerate(contacts):
                    values = {'contact_type': kind, 'value': original[key], 'label': key, 'privacy': 'personal', 'is_primary': index == 0, 'record_version': 1}
                    if index == 0:
                        connection.execute(table.update().where(table.c.id == row['id']).values(**values))
                    else:
                        connection.execute(table.insert().values(id=str(uuid.uuid4()), institution_id=row['institution_id'], student_id=row['student_id'], data={}, verification=row['verification'], created_at=row['created_at'], updated_at=row['updated_at'], **values))
    for row in connection.execute(sa.text('SELECT id,identity FROM students')).mappings().all():
        source = row['identity'] or {}
        values = {key: source[key] for key in ['preferred_name', 'gender', 'nationality', 'admission_year'] if source.get(key) not in (None, '')}
        if source.get('graduation_year'):
            values['expected_graduation_year'] = source['graduation_year']
        if source.get('date_of_birth'):
            try:
                values['date_of_birth'] = date.fromisoformat(source['date_of_birth'])
            except ValueError:
                pass
        if values:
            connection.execute(metadata.tables['students'].update().where(metadata.tables['students'].c.id == row['id']).values(**values))
    connection.execute(sa.text('UPDATE student_semesters SET record_version=1, attempted_credits=total_credits'))
    connection.execute(sa.text("UPDATE student_documents SET record_version=1, mime_type='application/pdf', restricted=true, scan_status='legacy_unscanned', document_type_code='other'"))


def downgrade():
    raise RuntimeError('Student normalization preserves history and is forward-only. Restore a verified backup for rollback.')
