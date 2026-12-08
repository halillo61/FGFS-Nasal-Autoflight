# FGFS Nasal Autoflight Suite - Windows Installer (PowerShell)
$ErrorActionPreference = "Stop"

$RepoZip = "https://github.com/halillo61/FGFS-Nasal-Autoflight/archive/refs/heads/main.zip"
$FgHome  = if ($env:FG_HOME) { $env:FG_HOME } else { Join-Path $env:APPDATA "flightgear.org" }
$Stamp   = Get-Date -Format "yyyyMMdd-HHmmss"
$Backup  = Join-Path $FgHome "backup-nasal-autoflight-$Stamp"

Write-Host "Target FG_HOME: $FgHome" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path (Join-Path $FgHome "Nasal") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $FgHome "Nasal_modules") | Out-Null

$TmpDir = Join-Path $env:TEMP "fgfs-nasal-autoflight-$Stamp"
New-Item -ItemType Directory -Force -Path $TmpDir | Out-Null
$ZipFile = Join-Path $TmpDir "repo.zip"

Write-Host "Downloading FGFS-Nasal-Autoflight..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $RepoZip -OutFile $ZipFile
Expand-Archive -Path $ZipFile -DestinationPath $TmpDir -Force
$SrcDir = Join-Path $TmpDir "FGFS-Nasal-Autoflight-main"

if ((Test-Path (Join-Path $FgHome "Nasal")) -or (Test-Path (Join-Path $FgHome "Nasal_modules"))) {
    Write-Host "Backing up existing files to $Backup" -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $Backup | Out-Null
    Copy-Item -Recurse -Force (Join-Path $FgHome "Nasal") $Backup -ErrorAction SilentlyContinue
    Copy-Item -Recurse -Force (Join-Path $FgHome "Nasal_modules") $Backup -ErrorAction SilentlyContinue
}

Write-Host "Installing Nasal and Nasal_modules..." -ForegroundColor Cyan
Copy-Item -Recurse -Force (Join-Path $SrcDir "Nasal\*") (Join-Path $FgHome "Nasal")
Copy-Item -Recurse -Force (Join-Path $SrcDir "Nasal_modules\*") (Join-Path $FgHome "Nasal_modules")
Remove-Item -Recurse -Force $TmpDir

Write-Host ""
Write-Host "Installation complete! Restart FlightGear." -ForegroundColor Green
Write-Host "Shortcuts: Alt+J (Settings), Alt+L (Autoland), Alt+M (Radar/Autotaxi), Alt+P (All HUDs)" -ForegroundColor Green
