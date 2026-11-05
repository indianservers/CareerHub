"""Loopback development hosting with the portal's browser security headers."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

def policy(origins):
    for origin in origins:
        parsed=urlsplit(origin)
        if parsed.scheme not in {'http','https'} or not parsed.hostname or parsed.path not in {'','/'} or parsed.query or parsed.fragment or parsed.username or '*'in origin:
            raise ValueError('Provide explicit API origins')
    return ("default-src 'self'; script-src 'self' 'wasm-unsafe-eval' https://www.gstatic.com https://apis.google.com; "
        "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' https://fonts.gstatic.com data:; "
        "img-src 'self' data: blob:; worker-src 'self' blob:; "
        "connect-src 'self' https://identitytoolkit.googleapis.com https://securetoken.googleapis.com https://trainingplacement-c10df.firebaseapp.com https://www.gstatic.com https://fonts.googleapis.com https://fonts.gstatic.com "+' '.join(origins)+"; "
        "object-src 'none'; frame-src https://trainingplacement-c10df.firebaseapp.com; frame-ancestors 'none'; base-uri 'self'; form-action 'self'")

class PortalHandler(SimpleHTTPRequestHandler):
    csp=''
    def end_headers(self):
        self.send_header('Content-Security-Policy',self.csp)
        self.send_header('X-Frame-Options','DENY')
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Referrer-Policy','no-referrer')
        self.send_header('Cache-Control','no-store')
        self.send_header('Permissions-Policy','camera=(), microphone=(), geolocation=()')
        super().end_headers()
    def list_directory(self,path):self.send_error(404,'Not found')
    def log_message(self,format,*args):pass

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--port',type=int,default=5188)
    parser.add_argument('--directory',type=Path,default=Path(__file__).resolve().parents[1]/'frontend/build/web')
    parser.add_argument('--api-origin',action='append',default=[]);args=parser.parse_args()
    PortalHandler.csp=policy(args.api_origin or ['http://localhost:8018','http://127.0.0.1:8018'])
    ThreadingHTTPServer(('127.0.0.1',args.port),partial(PortalHandler,directory=str(args.directory.resolve()))).serve_forever()
