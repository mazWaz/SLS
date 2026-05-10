# One-shot Windows dev setup — installs deps and builds everything.
# Run from project root in PowerShell:
#   .\scripts\setup-windows.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== SLS Ghost Hunter — Windows Setup ===" -ForegroundColor Cyan

# --- 1. Verify prerequisites -------------------------------------------------
function Need($cmd, $hint) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        Write-Host "MISSING: $cmd — $hint" -ForegroundColor Red
        return $false
    }
    return $true
}

$ok = $true
$ok = (Need "rustc" "Install from https://rustup.rs") -and $ok
$ok = (Need "node"  "Install Node 20+ from https://nodejs.org") -and $ok
$ok = (Need "pnpm"  "Install: npm i -g pnpm") -and $ok
$ok = (Need "cmake" "Install CMake 3.16+") -and $ok
if (-not $ok) {
    Write-Host "Install missing tools above and rerun." -ForegroundColor Yellow
    exit 1
}

# --- 2. Verify Kinect SDK + OpenNI2 + NiTE2 ----------------------------------
if (-not $env:OPENNI2_REDIST) {
    $guess = "C:\Program Files\OpenNI2\Redist"
    if (Test-Path $guess) {
        $env:OPENNI2_REDIST = $guess
        Write-Host "Auto-set OPENNI2_REDIST = $guess"
    } else {
        Write-Host "OPENNI2_REDIST not set. Install OpenNI2 from structure.io/openni" -ForegroundColor Red
        exit 2
    }
}
if (-not $env:NITE2_REDIST) {
    $guess = "C:\Program Files\PrimeSense\NiTE2\Redist"
    if (Test-Path $guess) {
        $env:NITE2_REDIST = $guess
        Write-Host "Auto-set NITE2_REDIST = $guess"
    } else {
        Write-Host "NITE2_REDIST not set. See docs/setup-windows.md" -ForegroundColor Red
        exit 3
    }
}

# --- 3. Download stb_image_write.h if missing --------------------------------
$stbPath = Join-Path $root "kinect-bridge\src\stb_image_write.h"
if (-not (Test-Path $stbPath)) {
    Write-Host "Downloading stb_image_write.h..."
    Invoke-WebRequest `
        -Uri "https://raw.githubusercontent.com/nothings/stb/master/stb_image_write.h" `
        -OutFile $stbPath
}

# --- 4. Frontend deps --------------------------------------------------------
Write-Host "`n=== Installing pnpm deps ===" -ForegroundColor Cyan
Push-Location $root
pnpm install
Pop-Location

# --- 5. Build kinect-bridge sidecar ------------------------------------------
Write-Host "`n=== Building kinect-bridge (C++) ===" -ForegroundColor Cyan
$buildDir = Join-Path $root "kinect-bridge\build"
cmake -S (Join-Path $root "kinect-bridge") -B $buildDir -G "Visual Studio 17 2022" -A x64
cmake --build $buildDir --config Release

# --- 6. Copy NiTE2 + OpenNI2 runtime next to sidecar -------------------------
$binariesDir = Join-Path $root "src-tauri\binaries"
New-Item -ItemType Directory -Force -Path $binariesDir | Out-Null

# Drivers needed at runtime
Copy-Item -Recurse -Force "$env:OPENNI2_REDIST\OpenNI2"  $binariesDir -ErrorAction SilentlyContinue
Copy-Item -Force "$env:OPENNI2_REDIST\OpenNI.ini"        $binariesDir -ErrorAction SilentlyContinue
Copy-Item -Recurse -Force "$env:NITE2_REDIST\NiTE2"      $binariesDir -ErrorAction SilentlyContinue
Copy-Item -Force "$env:NITE2_REDIST\NiTE.ini"            $binariesDir -ErrorAction SilentlyContinue

Write-Host "`n=== Setup complete ===" -ForegroundColor Green
Write-Host "Run dev server:"
Write-Host "  pnpm tauri dev" -ForegroundColor Yellow
