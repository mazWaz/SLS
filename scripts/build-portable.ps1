# Build a portable Windows folder for SLS Ghost Hunter.
# Output: dist-portable/SLS-Ghost-Hunter-Portable/  (everything self-contained)
#
# Usage: .\scripts\build-portable.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== SLS Ghost Hunter — Portable Build ===" -ForegroundColor Cyan

# Verify env vars
if (-not $env:OPENNI2_REDIST -or -not (Test-Path $env:OPENNI2_REDIST)) {
    $env:OPENNI2_REDIST = "C:\Program Files (x86)\OpenNI2\Redist"
}
if (-not $env:NITE2_REDIST -or -not (Test-Path $env:NITE2_REDIST)) {
    $env:NITE2_REDIST = "C:\Program Files (x86)\PrimeSense\NiTE2\Redist"
}

# 1. Build sidecar (always rebuild to be safe)
Write-Host "`n=== Building sidecar (C++) ===" -ForegroundColor Cyan
$cmake = "C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
if (-not (Test-Path $cmake)) {
    $cmake = "cmake"  # fall back to PATH
}
$buildDir = Join-Path $root "kinect-bridge\build"
if (-not (Test-Path $buildDir)) {
    & $cmake -S (Join-Path $root "kinect-bridge") -B $buildDir `
        -G "Visual Studio 18 2026" -A Win32 `
        "-DOPENNI2_ROOT=C:/Program Files (x86)/OpenNI2" `
        "-DNITE2_ROOT=C:/Program Files (x86)/PrimeSense/NiTE2"
}
& $cmake --build $buildDir --config Release | Out-Null

# 2. Build Tauri release
Write-Host "`n=== Building Tauri release ===" -ForegroundColor Cyan
Push-Location $root
npm run tauri build -- --no-bundle | Out-Null
Pop-Location

# 3. Stage portable folder
$dist = Join-Path $root "dist-portable\SLS-Ghost-Hunter-Portable"
Write-Host "`n=== Staging portable folder: $dist ===" -ForegroundColor Cyan
if (Test-Path $dist) {
    # Empty contents (more resilient than full dir delete on Windows)
    Get-ChildItem $dist -Recurse | Sort-Object FullName -Descending | ForEach-Object {
        try { Remove-Item $_.FullName -Force -Recurse -ErrorAction Stop } catch {}
    }
}
New-Item -ItemType Directory -Force -Path $dist | Out-Null

# Main executable
Copy-Item "$root\src-tauri\target\release\sls-ghost-hunter.exe" $dist -Force

# Sidecar — production Tauri drops the target-triple suffix when bundling.
# Copy with the bare name to match `app.shell().sidecar("kinect-bridge")` lookup.
Copy-Item "$root\src-tauri\binaries\kinect-bridge-x86_64-pc-windows-msvc.exe" `
    "$dist\kinect-bridge.exe" -Force

# Runtime DLLs + data
Copy-Item "$root\src-tauri\binaries\OpenNI2.dll" $dist -Force
Copy-Item "$root\src-tauri\binaries\NiTE2.dll" $dist -Force
Copy-Item "$root\src-tauri\binaries\OpenNI.ini" $dist -Force
Copy-Item "$root\src-tauri\binaries\NiTE.ini" $dist -Force
Copy-Item -Recurse -Force "$root\src-tauri\binaries\OpenNI2" $dist
Copy-Item -Recurse -Force "$root\src-tauri\binaries\NiTE2" $dist

# Bundle MSVC redistributable runtime DLLs (vcruntime140, msvcp140) for x86
# in case target system doesn't have VC++ x86 redist installed.
$vcRedist = @(
    "C:\Windows\SysWOW64\vcruntime140.dll",
    "C:\Windows\SysWOW64\msvcp140.dll"
)
foreach ($f in $vcRedist) {
    if (Test-Path $f) { Copy-Item $f $dist -Force }
}

# README for end-user
@"
# SLS Ghost Hunter — Portable

Double-click ``sls-ghost-hunter.exe`` to launch.

Requirements:
- Windows 10/11 64-bit
- Kinect Xbox 360 (v1) connected via 12V adapter and USB
- Kinect SDK 1.8 driver installed (one-time, from Microsoft)

Just-run, no install needed. Move/copy this whole folder anywhere.

Captures saved to: %USERPROFILE%\Videos\SLS-Captures\
"@ | Set-Content -Path (Join-Path $dist "README.txt") -Encoding UTF8

# Summary
Write-Host "`n=== Portable folder ready ===" -ForegroundColor Green
$totalSize = (Get-ChildItem $dist -Recurse | Measure-Object -Property Length -Sum).Sum
Write-Host "Location: $dist"
Write-Host ("Total size: {0:N1} MB" -f ($totalSize / 1MB))
Write-Host ""
Get-ChildItem $dist | Format-Table Name, @{N="Size";E={if($_.PSIsContainer){"<dir>"}else{"{0:N0} KB" -f ($_.Length/1KB)}}} -AutoSize

# Optional zip
$zip = Join-Path $root "dist-portable\SLS-Ghost-Hunter-Portable.zip"
Write-Host "`nCreating zip..."
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path "$dist\*" -DestinationPath $zip -CompressionLevel Optimal
$zipSize = (Get-Item $zip).Length / 1MB
Write-Host ("Zip: $zip ({0:N1} MB)" -f $zipSize) -ForegroundColor Green
