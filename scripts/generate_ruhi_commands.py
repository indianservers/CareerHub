"""Generate the human-readable and machine-readable 200-command reference."""
import html
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.app.ruhi_commands import CATALOG

assert len(CATALOG) == 200 and len({c['id'] for c in CATALOG}) == 200
(ROOT / 'docs' / 'ruhi_commands.json').write_text(json.dumps(CATALOG, indent=2, ensure_ascii=False), encoding='utf-8')
cards = []
for c in CATALOG:
    e = html.escape
    cards.append(f'''<article data-search="{e((c['command']+' '+c['category']+' '+c['expected_result']).lower(), quote=True)}">
      <div class="number">{c['number']:03d}</div><section><small>{e(c['category'])}</small>
      <h2>{e(c['command'])}</h2><p><strong>Expected result:</strong> {e(c['expected_result'])}</p>
      <details><summary>API integration</summary><code>{e(c['api'])}</code>
      <pre>{e(json.dumps(c['payload'], indent=2))}</pre><p>Execute through <code>POST /api/v1/ruhi/commands/{e(c['id'])}/execute</code>.
      {'Supply a query string in the JSON body.' if c['requires_query'] else 'Use an empty JSON body.'}</p></details></section></article>''')
page = '''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Ruhi Bot · 200 officer commands</title><style>
body{margin:0;background:#f5f7fa;color:#16243b;font:15px/1.6 system-ui,sans-serif}main{max-width:1040px;margin:auto;padding:36px 24px}header{border-bottom:1px solid #cbd5e1;padding-bottom:22px}h1{font-size:30px;margin:6px 0}h2{font-size:17px;margin:4px 0}p{margin:8px 0}small,.number{color:#58677c}input{box-sizing:border-box;width:100%;font:inherit;padding:12px;margin:20px 0;border:1px solid #aeb9c8;border-radius:6px}article{display:flex;gap:22px;padding:22px 0;border-bottom:1px solid #d8dfe8}article[hidden]{display:none}.number{font-size:20px;min-width:48px}section{min-width:0}details{font-size:13px;color:#34445b}summary{cursor:pointer}code{overflow-wrap:anywhere}pre{overflow:auto;background:#e9eef4;padding:10px}a{color:#2156b5}
</style><main><header><small>CAMPUSHUB / PLACEMENT OFFICERS</small><h1>Ruhi Bot: 200 commands and expected results</h1>
<p>20 placement datasets · 10 operations each · Live, institution-scoped API results</p>
<p>These are executable read-only commands, not 200 separate trained NLP models. Use the exact command, substitute the search text for {query}, or type “command 1” through “command 200”. Free-form paraphrases require the configured LLM and explicit processing consent.</p>
<p>Access is restricted to the <strong>officer</strong> role; students and assistants receive HTTP 403. Students may still upload their own resume through their profile. Counts are records, not necessarily unique students. Lists return at most 10 rows; grouped results display at most 50 groups. Empty matches return zero, never invented data. Extra filters and date ranges are not supported by these fixed commands.</p>
<p>Resume analysis remains in the officer analyzer and requires LLM setup. No command sends messages, changes records, shortlists candidates automatically, or trains on student data.</p></header>
<input id="search" aria-label="Search commands" placeholder="Search commands, categories or expected results…"><p id="count">200 commands</p>
''' + '\n'.join(cards) + '''</main><script>
document.getElementById('search').addEventListener('input',function(){let n=0;for(const a of document.querySelectorAll('article')){a.hidden=!a.dataset.search.includes(this.value.toLowerCase());if(!a.hidden)n++;}document.getElementById('count').textContent=n+' commands';});
</script></html>'''
(ROOT / 'docs' / 'RUHI_COMMANDS.html').write_text(page, encoding='utf-8')
print('Generated 200 commands with expected results and API mappings.')
