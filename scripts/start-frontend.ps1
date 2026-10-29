$ErrorActionPreference = 'Stop'
Set-Location (Join-Path (Split-Path $PSScriptRoot -Parent) 'frontend')
$flutterPath = (Get-Command flutter -ErrorAction SilentlyContinue).Source
if (-not $flutterPath) { $flutterPath = 'C:\tools\flutter\bin\flutter.bat' }
& $flutterPath run -d web-server --web-port 5188 --dart-define=API_BASE_URL=http://localhost:8018/api
