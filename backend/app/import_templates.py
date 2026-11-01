"""Import contracts shared by template downloads and file readers.

This is application code: workbooks use the application's existing openpyxl
runtime, so officers can download current templates without an external service.
"""
import csv
import io
import json
from typing import Literal
from fastapi import HTTPException
from fastapi.responses import Response

TemplateFormat = Literal['csv', 'xlsx']
STUDENT_COLUMNS = ['full_name', 'roll_number', 'registration_number', 'department_id', 'course_id', 'batch_id']


def field_guide(model, columns=None):
    schema = model.model_json_schema()
    required = set(schema.get('required', []))
    result = []
    for name in columns or model.model_fields:
        spec = schema.get('properties', {}).get(name, {})
        variants = spec.get('anyOf', [spec])
        value = next((x for x in variants if x.get('type') != 'null'), spec)
        kind = value.get('format', value.get('type', 'text'))
        guidance = spec.get('description', '')
        if value.get('enum'):
            guidance += ' Allowed values: ' + ', '.join(map(str, value['enum']))
        if kind in {'array', 'object'}:
            guidance += ' Use JSON, for example ["value"] or {"key":"value"}.'
        if kind == 'date-time':
            guidance += ' Use ISO 8601 with a timezone, for example 2027-06-01T10:00:00+05:30.'
        if kind == 'date':
            guidance += ' Use YYYY-MM-DD.'
        if kind == 'uuid':
            guidance += ' Use the existing record ID from this institution.'
        if kind == 'boolean':
            guidance += ' Use true or false.'
        for key in ['minimum', 'maximum', 'minLength', 'maxLength']:
            if key in value:
                guidance += f' {key}: {value[key]}.'
        result.append([name, 'Required' if name in required else 'Optional', kind, guidance.strip()])
    return result


def style_sheet(sheet):
    from openpyxl.styles import Font, PatternFill
    sheet.freeze_panes = 'A2'
    sheet.auto_filter.ref = sheet.dimensions
    for cell in sheet[1]:
        cell.font = Font(bold=True, color='FFFFFF')
        cell.fill = PatternFill('solid', fgColor='153453')
        sheet.column_dimensions[cell.column_letter].width = min(48, max(23, len(str(cell.value or '')) + 3))


def template_response(name, columns, format='csv', *, sheet_name='Import data', guide=(), notes=(), rows=()):
    if format not in {'csv', 'xlsx'}:
        raise HTTPException(422, 'Choose csv or xlsx')
    if format == 'csv':
        output = io.StringIO()
        writer = csv.writer(output)
        writer.writerow(columns)
        writer.writerows(rows)
        content, mime = output.getvalue().encode('utf-8-sig'), 'text/csv'
    else:
        from openpyxl import Workbook
        book = Workbook()
        data = book.active
        data.title = sheet_name
        data.append(list(columns))
        for row in rows:
            data.append(list(row))
        style_sheet(data)
        instructions = book.create_sheet('Instructions')
        instructions.append(['How to use this template'])
        for note in [f'Enter records on the {sheet_name} sheet, starting at row 2.',
                     'Keep the column headers unchanged. Leave optional cells empty. Do not add example rows to the data sheet.',
                     'Paste values only; formulas are not accepted. Keep identifiers and phone numbers as text.',
                     'Upload this same file to its matching module, review validation errors, then explicitly confirm the import.', *notes]:
            instructions.append([note])
        style_sheet(instructions)
        instructions.column_dimensions['A'].width = 110
        if guide:
            fields = book.create_sheet('Field guide')
            fields.append(['Column', 'Requirement', 'Format', 'Guidance'])
            for row in guide:
                fields.append(list(row))
            style_sheet(fields)
            fields.column_dimensions['D'].width = 100
        output = io.BytesIO()
        book.save(output)
        content, mime = output.getvalue(), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    return Response(content, media_type=mime, headers={'Content-Disposition': f'attachment; filename="{name}.{format}"'})


def structured_values(row, model):
    """Excel and CSV represent structured values as documented JSON cells."""
    schema = model.model_json_schema().get('properties', {})
    result = dict(row)
    for key, value in result.items():
        spec = schema.get(key, {})
        types = {x.get('type') for x in spec.get('anyOf', [spec])}
        if isinstance(value, str) and types & {'array', 'object'}:
            try:
                result[key] = json.loads(value)
            except ValueError:
                raise ValueError(f'{key} must contain valid JSON as described in the template')
    return result


def column_contract(source, model, *, extra=(), required_extra=(), aliases=None, mapping='{}'):
    """Describe and apply a reviewed, one-to-one source-column mapping."""
    columns = list(dict.fromkeys(key for row in source for key in row))
    allowed = [*extra, *model.model_fields]
    required = [*required_extra, *model.model_json_schema().get('required', [])]
    normalize = lambda value: ''.join(c for c in value.lower() if c.isalnum())
    lookup = {normalize(key): key for key in allowed}
    lookup.update({normalize(key): value for key, value in (aliases or {}).items() if value in allowed})
    try:
        supplied = json.loads(mapping)
        if not isinstance(supplied, dict) or any(key not in columns or not isinstance(value, str) or value not in ['', *allowed] for key, value in supplied.items()):
            raise ValueError()
        mapped = {}
        used = {value for value in supplied.values() if value}
        for key in columns:
            suggestion = lookup.get(normalize(key), '')
            mapped[key] = supplied[key] if key in supplied else suggestion if suggestion not in used else ''
            if mapped[key]: used.add(mapped[key])
        targets = [value for value in mapped.values() if value]
        if len(targets) != len(set(targets)):
            raise ValueError()
    except (ValueError, TypeError):
        raise HTTPException(422, 'Map each input column to one unique template field; ignore unused columns')
    return {
        'columns': columns, 'mapping': mapped, 'template_fields': allowed,
        'required_fields': required,
        'sample': {key: next((row[key] for row in source if row.get(key) not in (None, '')), '') for key in columns},
    }


def mapped_rows(source, contract):
    mapping = contract['mapping']
    return [{mapping[key]: value for key, value in row.items() if mapping.get(key) and value not in (None, '')} for row in source]
