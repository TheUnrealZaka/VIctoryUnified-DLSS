# Asks which Xbox and which resolution, then starts the game (launch.ps1).
param([switch]$Intro, [switch]$WhatIf)
$ErrorActionPreference = 'Stop'
function Read-Choice($title, [string[]]$items, [int]$default) {
    Write-Host ""
    Write-Host $title
    for ($i = 0; $i -lt $items.Count; $i++) { Write-Host "  $($i + 1). $($items[$i])" }
    while ($true) {
        $a = "$(Read-Host "Number (Enter = $default)")".Trim()
        if (-not $a) { return $default - 1 }
        $n = 0
        if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $items.Count) { return $n - 1 }
        Write-Host "Type a number from 1 to $($items.Count)."
    }
}
Write-Host @"

  _        _    ____  ____              ____ ___ __  __ __________   __
 | |      / \  |  _ \|  _ \            / ___|_ _|  \/  |__  /__  /\ / /
 | |     / _ \ | |_) | |_) |   _____  | |  _ | || |\/| | / /  / /\ V /
 | |___ / ___ \|  _ <|  __/   |_____| | |_| || || |  | |/ /_ / /_ | |
 |_____/_/   \_\_| \_\_|               \____|___|_|  |_/____/____||_|

"@ -ForegroundColor Magenta
$console = Read-Choice 'Which Xbox?' @('Series X', 'Series S') 1
$sizes = @('3840x2160', '2560x1440', '1920x1080', '1664x936', '1280x720')
$size = $sizes[(Read-Choice 'Which resolution?' $sizes 2)]
$run = @{ Resolution = $size }
if ($console -eq 1) { $run.SeriesS = $true }
if ($Intro) { $run.Intro = $true }
Write-Host ""
Write-Host "Starting: Series $(@('X', 'S')[$console]), $size"
if ($WhatIf) { return }

# Ultrawide: VI-Ultrawide by outcome (https://github.com/outcome/VI-Ultrawide), someone else's mod, not
# included. Choosing Yes downloads its dxgi.dll (v0.1.6) from the author's release into bin\ultrawide\
# once, and keeps it only if it matches the checksum below. It is put next to larp.exe only while chosen.
$uwFrom = Join-Path $PSScriptRoot 'ultrawide\dxgi.dll'
$uwTo = Join-Path $PSScriptRoot 'dxgi.dll'
$uwUrl = 'https://github.com/outcome/VI-Ultrawide/releases/download/v0.1.6/dxgi.dll'
$uwSha = '668a2831c01467d7d9375156e5836aefaf5fcb9a94f9c850ecac63c3ba7e41da'
if ((Read-Choice 'Ultrawide mod? (experimental with larp; Yes downloads it from its author the first time)' @('Yes', 'No') 2) -eq 0) {
    if (-not (Test-Path $uwFrom)) {
        $part = "$uwFrom.part"
        try {
            New-Item -ItemType Directory -Force (Split-Path -Parent $uwFrom) | Out-Null
            Write-Host "downloading $uwUrl"
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $uwUrl -OutFile $part -UseBasicParsing
            if ((Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash -ne $uwSha) { throw 'the downloaded file does not match the expected checksum' }
            Move-Item -LiteralPath $part -Destination $uwFrom -Force
        }
        catch { Write-Host "ultrawide: not installed: $($_.Exception.Message)" -ForegroundColor Yellow }
        finally { if (Test-Path $part) { Remove-Item -LiteralPath $part -Force } }
    }
    if (Test-Path $uwFrom) { Copy-Item -LiteralPath $uwFrom -Destination $uwTo -Force; Write-Host 'ultrawide: on (settings: bin\uw-options.ini)' }
}
elseif ((Test-Path $uwTo) -and (Test-Path $uwFrom)) { Remove-Item -LiteralPath $uwTo }
# The NVIDIA driver setting for larp.exe (nvidia-profile.cmd): asked about once, on a PC with the
# NVIDIA driver. It changes a driver setting and needs administrator rights, so it asks first.
# Delete %APPDATA%\GimzzyLarp\nvidia-asked.txt to be asked again, or run nvidia-profile.cmd.
$asked = Join-Path $env:APPDATA 'GimzzyLarp\nvidia-asked.txt'
if ((Test-Path (Join-Path $env:SystemRoot 'System32\nvapi64.dll')) -and -not (Test-Path $asked)) {
    Write-Host ""
    Write-Host "NEEDED TO FIX CRASHES!!" -ForegroundColor Red
    do {
        $set = (Read-Choice 'Set the NVIDIA profile setting for larp? (asks for administrator; undo: nvidia-profile.cmd -Remove)' @('Yes', 'No') 1) -eq 0
        $done = $set -or (Read-Choice 'Are you sure you do NOT want it?' @('No, go back', 'Yes, skip it') 1) -eq 1
    } until ($done)
    $remember = $true
    if ($set) {
        try { Start-Process -FilePath (Join-Path (Split-Path -Parent $PSScriptRoot) 'nvidia-profile.cmd') -Verb RunAs -Wait }
        catch { Write-Host "not set: $($_.Exception.Message)"; $remember = $false }
    }
    if ($remember) {
        New-Item -ItemType Directory -Force (Split-Path -Parent $asked) | Out-Null
        Set-Content -LiteralPath $asked -Encoding ascii -Value "answered: $(if ($set) { 'yes' } else { 'no' })"
    }
}
& (Join-Path $PSScriptRoot 'launch.ps1') @run