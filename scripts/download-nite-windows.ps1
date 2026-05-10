# Download + extract NiTE 2.2 for Windows x64 from Internet Archive.
# Run from project root:  .\scripts\download-nite-windows.ps1

$ErrorActionPreference = "Stop"

$url = "https://archive.org/download/ni-te/NiTE-Windows-x64-2.2.zip"
$tmp = Join-Path $env:TEMP "NiTE-Windows-x64-2.2.zip"
$extract = Join-Path $env:TEMP "NiTE-Windows-x64-2.2"

if (-not (Test-Path $tmp)) {
    Write-Host "Downloading NiTE2 (~100MB) from Internet Archive..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing
}

Write-Host "Extracting..." -ForegroundColor Cyan
Remove-Item -Recurse -Force $extract -ErrorAction SilentlyContinue
Expand-Archive -Path $tmp -DestinationPath $extract -Force

# Find installer
$installer = Get-ChildItem $extract -Recurse -Filter "NiTE-Windows-x64-2.2.msi" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $installer) {
    $installer = Get-ChildItem $extract -Recurse -Filter "*.msi" -ErrorAction SilentlyContinue | Select-Object -First 1
}

if ($installer) {
    Write-Host "Run installer manually (admin required):" -ForegroundColor Yellow
    Write-Host "  $($installer.FullName)" -ForegroundColor Yellow
    Start-Process explorer.exe $installer.Directory.FullName
} else {
    Write-Host "Extracted to: $extract" -ForegroundColor Green
    Write-Host "Open the folder and run the installer manually." -ForegroundColor Yellow
    Start-Process explorer.exe $extract
}

Write-Host "`nAfter install, set env:"
Write-Host '  $env:NITE2_REDIST = "C:\Program Files\PrimeSense\NiTE2\Redist"'
