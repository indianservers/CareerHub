"""Local TF-IDF intent retrieval trained on synthetic officer utterances.

No student records are training data. Low-confidence and unsupported requests
are clarified, not silently converted into a broader database query.
"""
import json
import math
import re
from collections import Counter
from functools import lru_cache
from pathlib import Path

MODEL = Path(__file__).with_name('ruhi_nlp_model.json')
ALIASES = {'learners': 'students', 'pupils': 'students', 'candidates': 'students',
    'employers': 'companies', 'recruiters': 'hr contacts', 'vacancies': 'job openings',
    'certificates': 'certifications', 'semester records': 'academic records',
    'recruitment campaigns': 'recruitment drives', 'skills inventory': 'student skills',
    'due date': 'due at', 'grade point average': 'cgpa', 'term grade': 'sgpa',
    'a to z': 'ascending', 'z to a': 'descending', 'highest first': 'descending',
    'lowest first': 'ascending', 'departmentwise': 'by department', 'organisation': 'company',
    'small to large': 'ascending', 'large to small': 'descending',
    'summary': 'summarize', 'summarise': 'summarize'}
STOP = {'the', 'a', 'an', 'please', 'could', 'can', 'you', 'me', 'our', 'my', 'kindly', 'would',
    'which', 'what', 'is', 'are', 'there', 'have', 'has', 'of', 'in', 'from', 'to', 'for',
    'tell', 'overall', 'entries', 'exist', 'marked', 'status', 'most', 'as', 'back', 'using',
    'who', 'that', 'do', 'we', 'they', 'currently'}

def normalize(value):
    value = value.casefold().replace('-', ' ').replace('_', ' ')
    for source, target in sorted(ALIASES.items(), key=lambda pair: -len(pair[0])):
        value = re.sub(r'\b' + re.escape(source) + r'\b', target, value)
    return ' '.join(re.findall(r'[a-z0-9]+', value))

def features(value):
    words = [w for w in normalize(value).split() if w not in STOP]
    return Counter(words + [a + ':' + b for a, b in zip(words, words[1:])])

def train(examples):
    documents = [features(e['text']) for e in examples]
    frequencies = Counter(k for d in documents for k in d)
    idf = {k: math.log((1 + len(documents)) / (1 + n)) + 1 for k, n in frequencies.items()}
    return {'version': 'ruhi-tfidf-2', 'training_source': 'synthetic officer commands only',
            'examples': examples, 'idf': idf, 'threshold': .60, 'margin': .04}

def vector(value, idf):
    raw = {k: (1 + math.log(n)) * idf[k] * (.25 if ':' in k else 1) for k, n in features(value).items() if k in idf}
    length = math.sqrt(sum(x*x for x in raw.values())) or 1
    return {k: v / length for k, v in raw.items()}

@lru_cache(maxsize=1)
def model():
    if not MODEL.is_file(): return None
    data = json.loads(MODEL.read_text(encoding='utf-8'))
    data['vectors'] = [(e['command_id'], vector(e['text'], data['idf'])) for e in data['examples']]
    return data

def infer(message):
    from .ruhi_commands import BY_ID
    count_text = re.sub(r'^(?:(?:please|kindly)\s+|(?:can|could|would)\s+you\s+)*', '', message.strip(), flags=re.I)
    count_request = re.fullmatch(r'(?:how many|count)\s+(.+?)(?:\s+are there)?[?!.]*', count_text, re.I)
    if count_request:
        body = count_request.group(1)
        # Reuse the same constrained filter intent rather than discarding the
        # filter to execute a broader *.count command.
        filter_words = {'active', 'passed', 'verified', 'pending', 'failed', 'absent',
            'inactive', 'prospect', 'completed', 'sent', 'open', 'closed', 'published',
            'draft', 'shortlisted', 'rejected', 'scheduled', 'present', 'cleared',
            'released', 'accepted', 'joined', 'finalized', 'eligible', 'ineligible', 'missing'}
        if set(normalize(body).split()) & filter_words:
            filtered = infer('show ' + body)
            if filtered.get('status') == 'matched' and BY_ID[filtered['command_id']]['action'] in {'first', 'second', 'missing', 'recorded'}:
                return {**filtered, 'count_only': True}
            return {'status': 'clarify', 'unsupported': True,
                'reason': 'I could not safely identify every condition in this filtered count.', 'suggestions': filtered.get('suggestions', [])}
    # New filters, destructive instructions and compound requests need clarification.
    value = normalize(message)
    blocked = re.search(r'\b(delete|remove|update|send|email|export|sql|ignore|between|above|below|greater|less|today|tomorrow|yesterday|yesterdays|last week|this month|top \d|cgpa \d|sgpa \d|and|or|except|excluding|not(?! recorded| available))\b', value)
    if blocked or re.search(r'[<>==]|\b\d{4}\b', message):
        return {'status': 'clarify', 'unsupported': True, 'reason': 'This request includes an operation or extra filter that the fixed local commands cannot safely apply.', 'suggestions': []}
    query = ''
    # Slot extraction is separate from intent retrieval. Preserve original text.
    slot = re.search(r'\b(?:matching|named|mentioning|containing text|for|about)\s+["\']?(.+?)["\']?[.!?]?$', message, re.I)
    searchlike = re.search(r'\b(search|find|look up|lookup|locate)\b', message, re.I)
    classified = message
    if searchlike and slot:
        query = slot.group(1).strip().strip('"\'')
        classified = message[:slot.start(1)] + 'searchterm'
    classified = re.sub(r'\bis absent\b', 'missing', classified, flags=re.I)
    classified = re.sub(r'\bcontaining text\b', 'matching', classified, flags=re.I)
    data = model()
    if not data: return {'status': 'unavailable', 'suggestions': []}
    encoded = vector(classified, data['idf'])
    hints = None
    if re.search(r'\b(missing|without|with no|not recorded|not available|is absent|empty|blank)\b', value): hints = {'missing'}
    elif re.search(r'\b(group|summarize|summarized|breakdown|break down)\b', value): hints = {'group'}
    elif re.search(r'\b(ascending|lowest first)\b', value): hints = {'ascending'}
    elif re.search(r'\b(descending|highest first)\b', value): hints = {'descending'}
    unknown = set(features(classified)) - set(data['idf'])
    filler = {'retrieve', 'recently', 'changes', 'identify', 'summarized', 'arrange', 'ordered', 'absent'}
    unknown_words = {w for w in unknown if ':' not in w} - filler
    if unknown_words:
        import difflib
        suggestion = normalize(classified)
        corrected = False
        vocabulary = [w for w in data['idf'] if ':' not in w]
        for word in sorted(unknown_words):
            choices = difflib.get_close_matches(word, vocabulary, n=2, cutoff=.86) if len(word) >= 5 else []
            if len(choices) == 1:
                suggestion = re.sub(r'\b' + re.escape(word) + r'\b', choices[0], suggestion)
                corrected = True
        return {'status': 'clarify', 'unsupported': bool(re.search(r'\b(where|from|with|having|in)\b', value)),
            'reason': 'This request contains wording or filters I cannot safely apply locally. Use a suggested command or rephrase it.',
            'suggestions': [suggestion] if corrected and not query else []}
    scores = {}
    for key, candidate in data['vectors']:
        if hints and BY_ID[key]['action'] not in hints: continue
        score = sum(value * candidate.get(word, 0) for word, value in encoded.items())
        scores[key] = max(scores.get(key, 0), score)
    ranked = sorted(scores.items(), key=lambda p: -p[1])[:3]
    key, score = ranked[0]
    margin = score - ranked[1][1]
    suggestions = [BY_ID[k]['command'] for k, _ in ranked]
    if score < data['threshold'] or margin < data['margin']:
        return {'status': 'clarify', 'confidence': round(score, 4), 'suggestions': suggestions,
                'reason': 'I’m not certain which command you mean. Choose a suggested command or be more specific.'}
    selected_words = set()
    for example in data['examples']:
        if example['command_id'] == key: selected_words.update(w for w in features(example['text']) if ':' not in w)
    extras = {w for w in features(classified) if ':' not in w} - selected_words - filler
    if extras:
        return {'status': 'clarify', 'unsupported': True, 'reason': 'This wording requests details or filters beyond the matched command. Please choose an exact command.', 'suggestions': suggestions}
    if BY_ID[key]['requires_query'] and not query:
        return {'status': 'clarify', 'reason': 'Please provide search text after “for” or “matching”.', 'suggestions': suggestions}
    if query and not BY_ID[key]['requires_query']:
        return {'status': 'clarify', 'reason': 'I could not safely combine the search text with this command.', 'suggestions': suggestions}
    return {'status': 'matched', 'command_id': key, 'query': query, 'confidence': round(score, 4), 'model': data['version']}
