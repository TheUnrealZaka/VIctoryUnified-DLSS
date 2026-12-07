# Builds larp and lays it out in the repository's root as CI's Pack step lays out a package: the launchers
# (play-5060.cmd, ...) are already there, the program and its scripts go in bin\ (git-ignored). The play
# files at the root stay as they are: cache\ (the built pipelines), game-dir.txt, bin\dlss and bin\fsr.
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
if (Test-Path D3D12) {
    New-Item -ItemType Directory -Force (Join-Path $bin 'D3D12') | Out-Null
    Copy-Item D3D12\* (Join-Path $bin 'D3D12') -Force
}
Write-Host "deployed to $bin (larp.exe $((Get-FileHash (Join-Path $bin 'larp.exe')).Hash.Substring(0,16)))"
