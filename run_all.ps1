# One-command launcher: CARLA + FastAPI backend + React dashboard + autopilot
#   .\run_all.ps1               -> start everything
#   .\run_all.ps1 -NoCarla      -> only backend + dashboard (video/YOLO detection)
#   .\run_all.ps1 -NoAutopilot  -> start CARLA but do not auto-start the autopilot
param([switch]$NoCarla, [switch]$NoAutopilot)

$ErrorActionPreference = "Stop"
$Root      = $PSScriptRoot
$Backend   = Join-Path $Root "backend"
$VenvPy    = Join-Path $Root ".venv\Scripts\python.exe"
$CarlaExe  = "D:\carla\CARLA_0.9.16\CarlaUE4.exe"

function Test-Port($port) {
    $c = New-Object Net.Sockets.TcpClient
    try { $c.Connect("127.0.0.1", $port); return $true } catch { return $false } finally { $c.Close() }
}
function Wait-Port($port, $seconds, $name) {
    Write-Host "Waiting for $name (port $port)..." -NoNewline
    for ($i = 0; $i -lt $seconds; $i += 2) {
        if (Test-Port $port) { Write-Host " ready" -ForegroundColor Green; return $true }
        Start-Sleep 2; Write-Host "." -NoNewline
    }
    Write-Host " timed out" -ForegroundColor Red; return $false
}

Write-Host "=== Autopilot AI - starting everything ===" -ForegroundColor Cyan

# ---- 1. one-time setup checks ----
if (-not (Test-Path $VenvPy)) {
    Write-Host "Creating Python venv + installing backend packages (one time)..."
    py -3.13 -m venv (Join-Path $Root ".venv")
    & $VenvPy -m pip install -r (Join-Path $Backend "requirements-backend.txt")
}
if (-not (Test-Path (Join-Path $Root "node_modules"))) {
    Write-Host "Installing frontend packages (one time)..."
    Push-Location $Root; npm install; Pop-Location
}

# ---- 2. CARLA ----
if (-not $NoCarla) {
    if (Get-Process -Name "CarlaUE4*" -ErrorAction SilentlyContinue) {
        Write-Host "CARLA already running."
    } elseif (Test-Path $CarlaExe) {
        Write-Host "Starting CARLA..."
        Start-Process $CarlaExe -WorkingDirectory (Split-Path $CarlaExe) `
            -ArgumentList "-dx11 -quality-level=Low -nosplash -windowed -ResX=800 -ResY=600 -nosound -carla-rpc-port=2000"
    } else {
        Write-Host "CARLA not found at $CarlaExe - skipping simulator." -ForegroundColor Yellow
        $NoCarla = $true
    }
}

# ---- 3. Backend (FastAPI :8000) ----
if (Test-Port 8000) {
    Write-Host "Backend already running on :8000."
} else {
    Write-Host "Starting backend..."
    Start-Process powershell -WorkingDirectory $Backend -ArgumentList @(
        "-NoExit", "-Command",
        "`$host.UI.RawUI.WindowTitle='Backend :8000'; `$env:PYTHONUTF8='1'; & '$VenvPy' main.py")
}

# ---- 4. Frontend (Vite :8080) ----
if (Test-Port 8080) {
    Write-Host "Dashboard already running on :8080."
} else {
    Write-Host "Starting dashboard..."
    Start-Process powershell -WorkingDirectory $Root -ArgumentList @(
        "-NoExit", "-Command", "`$host.UI.RawUI.WindowTitle='Dashboard :8080'; npm run dev")
}

$backendOk = Wait-Port 8000 120 "backend"
$null      = Wait-Port 8080 60  "dashboard"
Start-Process "http://localhost:8080"

# ---- 5. Autopilot (after CARLA is ready) ----
if (-not $NoCarla -and -not $NoAutopilot -and $backendOk) {
    if (Wait-Port 2000 240 "CARLA") {
        Write-Host "Giving CARLA 20s to load the map..."; Start-Sleep 20
        try {
            $r = Invoke-RestMethod -Method Post -Uri "http://localhost:8000/run-autopilot"
            Write-Host "Autopilot: $($r.message)" -ForegroundColor Green
        } catch {
            Write-Host "Autopilot did not start: $($_.ErrorDetails.Message)" -ForegroundColor Yellow
            Write-Host "Use the 'Start Automation' button in the dashboard once CARLA has loaded."
        }
    }
}

Write-Host ""
Write-Host "Dashboard : http://localhost:8080" -ForegroundColor Cyan
Write-Host "API docs  : http://localhost:8000/docs" -ForegroundColor Cyan
Write-Host "To stop: close the 'Backend', 'Dashboard' and CARLA windows."
