import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import uvicorn
from backend.app.core import settings

if __name__ == '__main__':
    config = settings()
    uvicorn.run('backend.app.main:app', host=config.api_host, port=config.api_port, log_level=config.log_level)
