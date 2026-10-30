"""Reproducible synthetic training and separate template-held-out evaluation."""
import json
import sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.app.ruhi_commands import CATALOG, DATASETS
from backend.app import ruhi_nlp as nlp

def corpus():
    train, test = [], []
    for c in CATALOG:
        module, label, group, facet, first, second, missing, sort = next(d for d in DATASETS if d[0] == c['module'])
        group, missing, sort = [s.replace('_', ' ') for s in (group, missing, sort)]
        status = ('finalized' if first is True else str(first)) if c['action'] == 'first' else ('draft' if second is False else str(second))
        expressions = {
            'list': ([f'list recent {label}', f'display latest {label}', f'get newest {label}', f'show me updated {label}'], [f'Please display the latest {label}', f'Could you list recent {label} for me?']),
            'count': ([f'how many {label} are there', f'what is the total number of {label}', f'total {label}', f'count {label}'], [f'Could you count our {label}?', f'Please tell me how many {label} are there']),
            'search': ([f'find {label} matching searchterm', f'look up {label} for searchterm', f'search {label} for searchterm', f'find {label} named searchterm'], [f'Please find {label} matching "TestName"', f'Could you look up {label} for "TestName"']),
            'group': ([f'group {label} by {group}', f'summarize {label} by {group}', f'breakdown of {label} by {group}', f'give {label} counts by {group}'], [f'Please group our {label} by {group}', f'Could you summarize the {label} by {group}?']),
            'first': ([f'list {status} {label}', f'get {status} {label}', f'show {status} {label}', f'only {status} {label}'], [f'Please list the {status} {label}', f'Could you get our {status} {label}?']),
            'second': ([f'list {status} {label}', f'get {status} {label}', f'show {status} {label}', f'only {status} {label}'], [f'Please list the {status} {label}', f'Could you get our {status} {label}?']),
            'missing': ([f'find {label} missing {missing}', f'{label} with no {missing}', f'list {label} where {missing} is not recorded', f'{label} without {missing}'], [f'Please find {label} missing {missing}', f'Could you list {label} with no {missing}?']),
            'recorded': ([f'{label} having {missing}', f'{label} with {missing} available', f'{label} where {missing} is recorded', f'list {label} with {missing} recorded'], [f'Please list {label} with {missing} available', f'Could you get {label} having {missing}?']),
            'ascending': ([f'order {label} by {sort} ascending', f'sort {label} by {sort} ascending', f'{label} by {sort} lowest first', f'{label} by {sort} ascending'], [f'Please order the {label} by {sort} ascending', f'Could you sort our {label} by {sort} lowest first?']),
            'descending': ([f'order {label} by {sort} descending', f'sort {label} by {sort} descending', f'{label} by {sort} highest first', f'{label} by {sort} descending'], [f'Please order the {label} by {sort} descending', f'Could you sort our {label} by {sort} highest first?']),
        }
        learning, heldout = expressions[c['action']]
        learning += {
            'list': [f'fetch current {label} records', f'bring latest {label} records', f'give recent {label} updates'],
            'count': [f'give aggregate count for {label}', f'get {label} total', f'number {label} listed'],
            'search': [f'locate {label} mentioning searchterm', f'retrieve {label} matching searchterm', f'lookup {label} about searchterm'],
            'group': [f'summarise {label} per {group}', f'{label} distribution by {group}', f'{group} wise {label} totals'],
            'first': [f'display {label} with {status} flag', f'retrieve {status} {label} entries', f'bring {status} {label} records'],
            'second': [f'display {label} with {status} flag', f'retrieve {status} {label} entries', f'bring {status} {label} records'],
            'missing': [f'{label} missing values for {missing}', f'{label} where {missing} is blank', f'empty {missing} in {label}'],
            'recorded': [f'{label} where {missing} exists', f'{label} with populated {missing}', f'present {missing} values in {label}'],
            'ascending': [f'arrange {label} {sort} low to high', f'rank {label} by {sort} ascending', f'sort {label} {sort} smallest first'],
            'descending': [f'arrange {label} {sort} high to low', f'rank {label} by {sort} descending', f'sort {label} {sort} largest first'],
        }[c['action']]
        # Different phrasing/order survives stop-word preprocessing; no evaluation
        # feature vector is a memorized training vector.
        heldout = {
            'list': [f'retrieve {label} updated most recently', f'latest changes to {label}'],
            'count': [f'number of {label}', f'count total {label}'],
            'search': [f'find {label} containing text "TestName"', f'look up {label} matching "TestName"'],
            'group': [f'give me {group} breakdown for {label}', f'{label} summarized by {group}'],
            'first': [f'retrieve {label} marked {status}', f'which {label} have {status} status'],
            'second': [f'retrieve {label} marked {status}', f'which {label} have {status} status'],
            'missing': [f'{missing} is missing from which {label}', f'identify {label} where {missing} is absent'],
            'recorded': [f'which {label} have {missing} recorded', f'retrieve {label} where {missing} is available'],
            'ascending': [f'arrange {label} by {sort} in ascending order', f'{label} ordered by {sort} ascending'],
            'descending': [f'arrange {label} by {sort} in descending order', f'{label} ordered by {sort} descending'],
        }[c['action']]
        train.extend({'text': text, 'command_id': c['id']} for text in learning)
        test.extend({'text': text, 'command_id': c['id'], 'query': 'TestName' if c['requires_query'] else ''} for text in heldout)
    return train, test

def final_test():
    cases = []
    for c in CATALOG:
        _, label, group, _, first, second, missing, sort = next(d for d in DATASETS if d[0] == c['module'])
        group, missing, sort = [s.replace('_', ' ') for s in (group, missing, sort)]
        status = ('finalized' if first is True else str(first)) if c['action'] == 'first' else ('draft' if second is False else str(second))
        text = {
            'list': f'display {label} latest', 'count': f'{label} total count',
            'search': f'find {label} for "HoldoutValue"', 'group': f'group {label} counts by {group}',
            'first': f'{status} {label} only', 'second': f'{status} {label} only',
            'missing': f'{label} missing {missing}', 'recorded': f'recorded {missing} in {label}',
            'ascending': f'ascending {label} by {sort}', 'descending': f'descending {label} by {sort}',
        }[c['action']]
        cases.append({'text': text, 'command_id': c['id'], 'query': 'HoldoutValue' if c['requires_query'] else ''})
    return cases

if __name__ == '__main__':
    training, heldout = corpus()
    assert not {x['text'] for x in training} & {x['text'] for x in heldout}
    assert not {tuple(sorted(nlp.features(x['text']).items())) for x in training} & {tuple(sorted(nlp.features(x['text']).items())) for x in heldout}
    artifact = nlp.train(training)
    temporary = nlp.MODEL.with_suffix('.json.tmp')
    temporary.write_text(json.dumps(artifact, ensure_ascii=False), encoding='utf-8')
    temporary.replace(nlp.MODEL)
    nlp.model.cache_clear()
    results = []
    blind = final_test()
    assert not {tuple(sorted(nlp.features(x['text']).items())) for x in training + heldout} & {tuple(sorted(nlp.features(x['text']).items())) for x in blind}
    for row in blind:
        prediction = nlp.infer(row['text'])
        results.append({**row, 'prediction': prediction, 'correct': prediction.get('command_id') == row['command_id'] and prediction.get('query') == row['query']})
    report = {'model': artifact['version'], 'training_examples': len(training), 'development_examples': len(heldout), 'heldout_examples': len(blind),
        'commands': 200, 'correct': sum(r['correct'] for r in results), 'results': results,
        'limitation': 'Synthetic template-held-out examples; not independent real-world or user-validated accuracy.'}
    (ROOT/'docs'/'ruhi_nlp_evaluation.json').write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding='utf-8')
    print(json.dumps({k:v for k,v in report.items() if k != 'results'}))
    if report['correct'] != report['heldout_examples']:
        raise SystemExit('Synthetic command regression: inspect docs/ruhi_nlp_evaluation.json')
