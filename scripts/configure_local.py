import json
import secrets
from pathlib import Path

path = Path('.env')
if not path.exists():
    path.write_text('DATABASE_URL=postgresql+asyncpg://placement@127.0.0.1:55434/placement\nJWT_SECRET=' + secrets.token_urlsafe(48) + '\nCORS_ORIGINS=' + json.dumps(['http://localhost:5188', 'http://127.0.0.1:5188']) + '\n')
