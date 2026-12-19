"""Officer-only question imports and student performance reports."""
from collections import defaultdict
from io import BytesIO
from uuid import UUID

from fastapi import Depends, File, HTTPException, Response, UploadFile
from openpyxl import Workbook, load_workbook
from pydantic import ValidationError
from sqlalchemy import select
from starlette.concurrency import run_in_threadpool

from .core import db
from .import_templates import style_sheet, template_response
from .models import Student
from .private_files import check_workbook_archive
from .quizzes import Attempt, Bank, Item, Mock, Question, officer, owned, router

COLUMNS = ['Question', 'Option A', 'Option B', 'Option C', 'Option D', 'Correct answer', 'Explanation']


@router.get('/template.xlsx')
async def template(actor=Depends(officer)):
    return template_response('quiz-questions', COLUMNS, 'xlsx', sheet_name='Questions',
        notes=['Enter four different options. For Correct answer use A, B, C or D.',
               'Explanation is optional. Upload up to 1,000 questions per workbook.',
               'Example: What is 3 + 4?  |  6  |  7  |  8  |  9  |  B  |  Adding three and four gives seven.'])


def read_questions(content):
    check_workbook_archive(content)
    book = load_workbook(BytesIO(content), read_only=True, keep_links=False)
    try:
        if 'Questions' not in book.sheetnames:
            raise ValueError('Missing Questions sheet')
        sheet = book['Questions']
        sheet.reset_dimensions()
        rows = sheet.iter_rows()
        header = next(rows, ())
        if [cell.value for cell in header[:7]] != COLUMNS or any(c.value is not None for c in header[7:]):
            raise ValueError('Use the original column headers on the Questions sheet.')
        questions, errors = [], []
        for n, cells in enumerate(rows, 2):
            if n > 1001:
                raise ValueError('Use rows 2 through 1001 only.')
            if all(c.value is None for c in cells):
                continue
            if any(c.data_type in ('f', 'e') for c in cells) or any(c.value is not None for c in cells[7:]):
                errors.append(f'Row {n} · Use seven columns of plain values without formulas or errors.')
                continue
            values = [str(c.value).strip() if c.value is not None else '' for c in cells[:7]] + [''] * 7
            key = values[5].upper()
            if key not in ('A', 'B', 'C', 'D'):
                errors.append(f'Row {n} · Correct answer must be A, B, C or D.')
                continue
            try:
                question = Question(prompt=values[0], options=values[1:5], correct='ABCD'.index(key),
                                    explanation=values[6])
                questions.append((n, question.model_dump()))
            except ValidationError as exc:
                issue = exc.errors()[0]
                field = ' '.join(map(str, issue['loc']))
                errors.append(f"Row {n} · {field} {issue['msg']}")
        if not questions and not errors:
            raise ValueError('Enter at least one question.')
        return questions, errors
    finally:
        book.close()


@router.post('/banks/{key}/import')
async def upload(key: UUID, confirm: bool = False, file: UploadFile = File(...),
                 actor=Depends(officer), session=Depends(db)):
    if not (file.filename or '').lower().endswith('.xlsx'):
        raise HTTPException(422, 'Select an .xlsx workbook.')
    content = await file.read(5_000_001)
    if len(content) > 5_000_000:
        raise HTTPException(413, 'Workbook exceeds 5 MB.')
    bank = await owned(session, Bank, key, actor, lock=confirm)
    try:
        questions, errors = await run_in_threadpool(read_questions, content)
    except HTTPException:
        raise
    except Exception as exc:
        return dict(errors=[str(exc) if type(exc) is ValueError else 'Could not read the template.'], count=0)
    existing = await session.scalars(select(Item.content).where(
        Item.institution_id == actor.institution_id, Item.bank_id == bank.id))
    def signature(q):
        return (q['prompt'].casefold(), tuple(q['options']))
    seen = {signature(q) for q in existing}
    for n, q in questions:
        if signature(q) in seen:
            errors.append(f'Row {n} · Duplicate question and options in this workbook or bank.')
        seen.add(signature(q))
    if confirm and not errors:
        session.add_all(Item(institution_id=actor.institution_id, bank_id=bank.id, content=q)
                        for _, q in questions)
        await session.commit()
    return dict(count=len(questions), errors=errors, imported=confirm and not errors,
                preview=[q for _, q in questions[:3]])


@router.get('/reports/mocks')
async def report_mocks(actor=Depends(officer), session=Depends(db)):
    rows = await session.execute(select(Mock.id, Mock.title, Mock.published, Mock.created_at)
        .where(Mock.institution_id == actor.institution_id).order_by(Mock.created_at.desc()))
    return rows.mappings().all()


async def results(session, institution, mock, practice, student=None):
    stmt = (select(Student.id.label('student'), Student.full_name.label('name'),
                   Student.roll_number.label('roll'), Attempt.mock_id, Attempt.title,
                   Attempt.mode, Attempt.completed_at, Attempt.score, Attempt.size)
            .join_from(Attempt, Student, Student.user_id == Attempt.user_id)
            .where(Student.institution_id == institution, Attempt.institution_id == institution,
                   Attempt.completed_at.is_not(None)))
    if student:
        stmt = stmt.where(Student.id == str(student))
    if mock:
        stmt = stmt.where(Attempt.mock_id == str(mock))
    elif practice:
        stmt = stmt.where(Attempt.mock_id.is_(None))
    else:
        stmt = stmt.where(Attempt.mock_id.is_not(None))
    rows = await session.execute(stmt.order_by(Attempt.completed_at.desc(), Attempt.id))
    return [dict(row, percent=round(100 * row.score / row.size, 2)) for row in rows.mappings()]


def standings(rows, practice):
    groups = defaultdict(list)
    for row in rows:
        groups[row['student']].append(row)
    scores = []
    for student, attempts in groups.items():
        first = attempts[0]
        best = {}
        for row in attempts:
            key = row['mock_id']
            best[key] = max(best.get(key, 0), row['percent'])
        scores.append(dict(student=student, name=first['name'], roll=first['roll'],
            attempts=len(attempts), quizzes=len(best) if not practice else None,
            average=round(sum(a['percent'] for a in attempts)/len(attempts), 2),
            best=max(best.values()), latest=first['percent'], completed_at=first['completed_at'],
            ranked_score=None if practice else round(sum(best.values())/len(best), 2), rank=None))
    scores.sort(key=lambda s: (-(s['ranked_score'] or 0), s['name'], s['roll']))
    if not practice:
        for i, s in enumerate(scores):
            s['rank'] = i+1 if not i or s['ranked_score'] != scores[i-1]['ranked_score'] else scores[i-1]['rank']
    return scores


@router.get('/reports')
async def report(mock: UUID | None = None, practice: bool = False, student: UUID | None = None,
                 actor=Depends(officer), session=Depends(db)):
    rows = await results(session, actor.institution_id, mock, practice, student)
    return rows if student else standings(rows, practice)


def build_report(rows, practice):
    book = Workbook()
    summary = book.active
    summary.title = 'Student performance'
    detail = book.create_sheet('Attempts')
    def append(sheet, cells):
        from openpyxl.cell import Cell
        safe = []
        for value in cells:
            cell = Cell(sheet, value=value)
            if isinstance(value, str):
                cell.data_type = 's'
            safe.append(cell)
        sheet.append(safe)
    summary.append(['Rank','Student','Roll number','Mocks taken','Attempts','Mean best (%)',
                    'Average (%)','Best (%)','Latest (%)','Last attempt (UTC)'])
    for s in standings(rows, practice):
        append(summary, [s['rank'],s['name'],s['roll'],s['quizzes'],s['attempts'],s['ranked_score'],
                         s['average'],s['best'],s['latest'],s['completed_at'].replace(tzinfo=None)])
    detail.append(['Student','Roll number','Quiz','Type','Correct','Questions','Score (%)','Completed (UTC)','Mock ID'])
    for r in rows:
        append(detail,[r['name'],r['roll'],r['title'],r['mode'],r['score'],r['size'],r['percent'],
                       r['completed_at'].replace(tzinfo=None),r['mock_id']])
    for sheet in book:
        style_sheet(sheet)
    output = BytesIO()
    book.save(output)
    return output.getvalue()


@router.get('/reports.xlsx')
async def download(mock: UUID | None = None, practice: bool = False,
                   actor=Depends(officer), session=Depends(db)):
    rows = await results(session, actor.institution_id, mock, practice)
    content = await run_in_threadpool(build_report, rows, practice)
    return Response(content, media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                    headers={'Content-Disposition':'attachment; filename="quiz-performance.xlsx"',
                             'Cache-Control':'no-store'})
