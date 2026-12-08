# Sobe o Runner sem Docker no Windows. Requer Python 3.11+ no PATH.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Test-Path .venv)) { python -m venv .venv }
& .\.venv\Scripts\pip.exe install -q -r backend\requirements.txt
if (Test-Path .env) {
    Get-Content .env | Where-Object { $_ -match '^\s*[^#].*=' } | ForEach-Object {
        $k, $v = $_ -split '=', 2; [Environment]::SetEnvironmentVariable($k.Trim(), $v.Trim(), 'Process')
    }
}
$port = if ($env:RUNNER_PORT) { $env:RUNNER_PORT } else { 8080 }
Set-Location backend
& ..\.venv\Scripts\uvicorn.exe app.main:app --host 0.0.0.0 --port $port
