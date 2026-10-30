"""200 harder synthetic officer utterances; tracked development benchmark."""
import json
import sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.app.ruhi_commands import CATALOG, DATASETS
from backend.app.ruhi_nlp import infer

def cases():
    result = []
    for c in CATALOG:
        _, label, group, _, first, second, missing, sort = next(d for d in DATASETS if d[0] == c['module'])
        group, missing, sort = [s.replace('_', ' ') for s in (group, missing, sort)]
        status = ('finalized' if first is True else str(first)) if c['action'] == 'first' else ('draft' if second is False else str(second))
        text = {
            'list': f'Bring me the most recently updated {label}',
            'count': f'Give total count for {label}',
            'search': f'Locate {label} mentioning "Case200"',
            'group': f'{group}-wise summary of {label}',
            'first': f'Bring back {label} marked as {status}',
            'second': f'Bring back {label} marked as {status}',
            'missing': f'Which {label} have an empty {missing}?',
            'recorded': f'Which {label} have a populated {missing}?',
            'ascending': f'Arrange {label} using {sort}, small to large',
            'descending': f'Arrange {label} using {sort}, large to small',
        }[c['action']]
        result.append({'text': text, 'command_id': c['id'], 'query': 'Case200' if c['requires_query'] else ''})
    return result

def evaluate():
    results = []
    for row in cases():
        predicted = infer(row['text'])
        results.append({**row, 'prediction': predicted,
            'correct': predicted.get('command_id') == row['command_id'] and predicted.get('query') == row['query']})
    return {'examples': 200, 'correct': sum(r['correct'] for r in results), 'results': results,
        'limitation': 'Synthetic development challenge used to improve v2; not a blind real-world accuracy estimate.'}

if __name__ == '__main__':
    report = evaluate()
    target = ROOT/'docs'/'ruhi_nlp_challenge.json'
    if not target.exists():
        report['baseline_correct'] = report['correct']
    else:
        old = json.loads(target.read_text(encoding='utf-8'))
        report['baseline_correct'] = old['baseline_correct']
    target.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding='utf-8')
    print(json.dumps({k:v for k,v in report.items() if k != 'results'}))
