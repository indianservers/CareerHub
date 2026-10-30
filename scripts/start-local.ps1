$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
Set-Location -LiteralPath $projectRoot
$pythonPath = Join-Path $projectRoot '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $pythonPath)) { throw 'Create .venv and install backend requirements first. See README.md.' }
$pgControl = if ($env:PG_BIN) { Join-Path $env:PG_BIN 'pg_ctl.exe' } else { 'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin\pg_ctl.exe' }
if (-not (Get-NetTCPConnection -LocalPort 55434 -State Listen -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path -LiteralPath $pgControl)) { throw 'Set PG_BIN to your PostgreSQL bin directory.' }
    & $pgControl -D (Join-Path $projectRoot '.runtime\pgdata') -l (Join-Path $projectRoot '.runtime\postgres.log') -o '-p 55434 -h 127.0.0.1' start
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL did not start.' }
}
if (-not (Test-Path -LiteralPath 'frontend\build\web\index.html')) { throw 'Build Flutter web first. See README.md.' }
if (-not (Get-NetTCPConnection -LocalPort 8018 -State Listen -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath $pythonPath -ArgumentList @('-m', 'uvicorn', 'backend.app.main:app', '--host', '127.0.0.1', '--port', '8018','--no-access-log') -WorkingDirectory $projectRoot -WindowStyle Hidden -RedirectStandardOutput '.runtime\api.log' -RedirectStandardError '.runtime\api-error.log'
}
if (-not (Get-NetTCPConnection -LocalPort 5188 -State Listen -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath $pythonPath -ArgumentList @('-m', 'http.server', '5188', '--bind', '127.0.0.1', '--directory', 'frontend/build/web') -WorkingDirectory $projectRoot -WindowStyle Hidden -RedirectStandardOutput '.runtime\web.log' -RedirectStandardError '.runtime\web-error.log'
}
$healthy = $false
for ($attempt = 0; $attempt -lt 15; $attempt++) {
    try {
        $health = Invoke-RestMethod -Uri 'http://127.0.0.1:8018/api/health' -TimeoutSec 5
        if ($health.status -eq 'ok') { $healthy = $true; break }
    } catch { Start-Sleep -Milliseconds 300 }
}
if (-not $healthy) { throw 'API health check failed. Inspect .runtime\api-error.log.' }
Write-Host 'CampusHub is available at http://localhost:5188'
Write-Host 'Generated local credentials: .runtime\access.txt'
