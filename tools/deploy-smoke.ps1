# Builds larp and lays it out in the repository's root as CI's Pack step lays out a package: the launchers
# (play-5060.cmd, ...) are already there, the program and its scripts go in bin\ (git-ignored). The play
# files at the root stay as they are: game-dir.txt, bin\dlss and bin\fsr. The shader cache is not here: larp
# refuses one inside the source tree, so launch.ps1 keeps it in %LOCALAPPDATA%\TheUnrealZaka\VIctoryUnified-DLSS.
# -NoBuild deploys what target\ already holds. Run: powershell -File tools\deploy-smoke.ps1
param([switch]$NoBuild)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$bin = Join-Path $repo 'bin'
Set-Location $repo
if (Get-Process larp -ErrorAction SilentlyContinue) { throw 'larp.exe is running: close the game first' }
if (-not $NoBuild) {
    cargo build --release --locked -p larp
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
New-Item -ItemType Directory -Force $bin, (Join-Path $bin 'shader-replace') | Out-Null
Copy-Item target\release\larp.exe $bin -Force
Copy-Item target\shader-replace\* (Join-Path $bin 'shader-replace') -Force
Copy-Item package-bin\*.ps1 $bin -Force
# bin\D3D12 is not copied from the root's D3D12\: that is an older VIctory Agility SDK (1.614), and larp.exe
# asks for 1.620 (D3D12SDKVersion in apps\larp\src\agility.rs; CI's Pack fetches package 1.620.2).
$core = Join-Path $bin 'D3D12\D3D12Core.dll'
if (-not (Test-Path $core) -or (Get-Item $core).VersionInfo.FileMinorPart -ne 620) {
    throw "bin\D3D12 is not Agility SDK 1.620 (larp.exe will find no D3D12 device): put D3D12Core.dll and d3d12SDKLayers.dll of NuGet package Microsoft.Direct3D.D3D12 1.620.2 there"
}
Write-Host "deployed to $bin (larp.exe $((Get-FileHash (Join-Path $bin 'larp.exe')).Hash.Substring(0,16)))"
