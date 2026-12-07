# Starts the game with the program in this folder, in its window, and waits for it to end. Started by
# series-x.cmd (the game sees an Xbox Series X) and series-s.cmd (which passes -SeriesS); both hand on
# -Intro, which keeps the game's intro video.
#
# The game's folder is read from game-dir.txt (configure.cmd writes it), the frame-rate cap and the
# stream budget from options.ini, both in the package's folder, at each launch. The shader cache, the
# game's saves and settings, and the log stay there too: cache\, data\, logs\play.log (written anew at
# each launch).
# -DefaultStreamBudget MB is used when options.ini leaves stream_budget at default (play-5060.cmd).
# -Precompile (precompile-5060.cmd) makes every pipeline earlier runs listed, on every processor, with
# the game held at its menu, writes the cache and ends before the world: shader_wait = full for the run.
# -DefaultTextureDetail 'TEXT' is written to the game's settings.ini while its texture_detail is still default
# (F10 changes it later); -StallSeconds N reports in the log any stop of N s without a frame (play-5060.cmd).
param([switch]$Intro, [switch]$SeriesS, [string]$Resolution, [switch]$ChooseCache, [string]$DefaultStreamBudget, [switch]$Precompile,
      [string]$DefaultTextureDetail, [int]$StallSeconds)
$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
$here = Split-Path -Parent $bin

# Saves, settings, logs and the cache choice live in %APPDATA%\TheUnrealZaka\VIctoryUnified-DLSS.
# Before 2026-12-07 that was %APPDATA%\GimzzyLarp: it is moved there once.
$home_ = Join-Path $env:APPDATA 'TheUnrealZaka\VIctoryUnified-DLSS'
$oldHome = Join-Path $env:APPDATA 'GimzzyLarp'
if (-not (Test-Path -LiteralPath $home_) -and (Test-Path -LiteralPath $oldHome)) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $home_) | Out-Null
    Move-Item -LiteralPath $oldHome -Destination $home_
    Write-Host "saves, settings and logs: moved from $oldHome to $home_"
}

# GIMZZY: where the shader cache goes. Asked before it is first built, and kept in
# cache-dir.txt in $home_; change-cache.cmd asks again.
$pick = Join-Path $home_ 'cache-dir.txt'
$local = Join-Path $here 'cache'
# Played from the source tree (.larp-root): larp refuses a cache inside it (larp-core policy.rs, Rule #1).
if (Test-Path -LiteralPath (Join-Path $here '.larp-root')) {
    $local = Join-Path $env:LOCALAPPDATA 'TheUnrealZaka\VIctoryUnified-DLSS\cache'
}
$cache = $null
if (-not $ChooseCache -and (Test-Path -LiteralPath $pick)) {
    $saved = "$(Get-Content -LiteralPath $pick -Encoding UTF8 -TotalCount 1)".Trim()
    if ($saved -eq 'default') { $cache = $local }
    elseif ($saved -and (Test-Path -LiteralPath (Split-Path -Qualifier $saved))) { $cache = $saved }
    else { Write-Host "shader cache: the saved folder '$saved' is not there" -ForegroundColor Yellow }
}
if (-not $cache) {
    Write-Host ''
    Write-Host 'Where should the shader cache go? It grows to several GB.' -ForegroundColor Cyan
    Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free } | ForEach-Object { Write-Host ("  {0}:  {1:N0} GB free" -f $_.Name, ($_.Free / 1GB)) }
    Write-Host "  1. This game folder ($local)"
    Write-Host '  2. Another drive or folder'
    do { $n = "$(Read-Host 'Number (Enter = 1)')".Trim() } until ($n -in '', '1', '2')
    if ($n -eq '2') {
        do {
            $to = "$(Read-Host 'Folder, as D:\LarpCache (Enter = cancel)')".Trim().Trim('"')
            $ok = $to -eq '' -or ($to -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath $to.Substring(0, 3)))
            if (-not $ok) { Write-Host 'Type a full path on a drive that exists.' }
        } until ($ok)
        if ($to) { $cache = Join-Path $to 'VIctoryUnified-DLSS-Cache' }
    }
    if (-not $cache) { $cache = $local }
    # A cache built here before goes along, into an empty folder only.
    if ($cache -ne $local -and (Test-Path -LiteralPath $local) -and -not $cache.StartsWith("$local\", 'OrdinalIgnoreCase') -and -not (Get-ChildItem -LiteralPath $cache -Force -ErrorAction SilentlyContinue)) {
        Write-Host "shader cache: moving what is already built to $cache (can take a few minutes)"
        robocopy $local $cache /E /MOVE /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "moving the shader cache failed (robocopy $LASTEXITCODE): it is partly in $local and partly in $cache" }
    }
    New-Item -ItemType Directory -Force (Split-Path -Parent $pick), $cache | Out-Null
    Set-Content -LiteralPath $pick -Encoding UTF8 -Value $(if ($cache -eq $local) { 'default' } else { $cache })
}
Write-Host "shader cache: $cache"
if ($ChooseCache) { exit 0 }


$gameFile = Join-Path $here 'game-dir.txt'
if (-not (Test-Path $gameFile)) { throw 'no game-dir.txt: run configure.cmd first' }
$gameDir = (Get-Content $gameFile -TotalCount 1).Trim()
$title = Join-Path $gameDir 'game_scarlett_master.exe'
if (-not (Test-Path $title)) { throw "no game at ${title}: run configure.cmd again" }

# options.ini: `key = value` lines, `;` starts a comment. A key left out keeps the value below.
$ini = Join-Path $here 'options.ini'
$opt = @{ frame_rate = '60'; stream_budget = 'default'; recording_threads = 'default'; audio_reverb = 'on'; audio_gain = 'default'; keyboard = 'on'; mouse_sensitivity = 'default'; shader_wait = 'skip'; shader_wait_in_play = 'skip' }
if (Test-Path $ini) {
    foreach ($line in Get-Content $ini) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t) { continue }
        $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $v -or -not $opt.ContainsKey($k)) { throw "${ini}: not an option: $line" }
        $opt[$k] = $v
    }
}
if ($DefaultStreamBudget -and $opt['stream_budget'] -eq 'default') { $opt['stream_budget'] = $DefaultStreamBudget }
if ($opt['frame_rate'] -notin '30', '40', '60') {
    throw "${ini}: frame_rate is 30, 40 or 60, not $($opt['frame_rate'])"
}
if ($opt['stream_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') {
    throw "${ini}: stream_budget is default or a number of MB (as 2000), not $($opt['stream_budget'])"
}

if ($opt['recording_threads'] -notmatch '^(default|[5-8])$') {
    throw "${ini}: recording_threads is default or 5 to 8, not $($opt['recording_threads'])"
}

if ($opt['audio_reverb'] -notin 'on', 'off') { throw "${ini}: audio_reverb is on or off, not $($opt['audio_reverb'])" }
if ($opt['audio_gain'] -notmatch '^(default|[0-4](\.[0-9]+)?)$') { throw "${ini}: audio_gain is default or 0 to 4.9, not $($opt['audio_gain'])" }

if ($opt['keyboard'] -notin 'on', 'off') { throw "${ini}: keyboard is on or off, not $($opt['keyboard'])" }
if ($opt['mouse_sensitivity'] -notmatch '^(default|0\.[0-9]{1,6})$') { throw "${ini}: mouse_sensitivity is default or a number as 0.0015, not $($opt['mouse_sensitivity'])" }

if ($opt['shader_wait'] -notin 'full', 'skip') { throw "${ini}: shader_wait is full or skip, not $($opt['shader_wait'])" }
if ($opt['shader_wait_in_play'] -notin 'wait', 'skip') { throw "${ini}: shader_wait_in_play is wait or skip, not $($opt['shader_wait_in_play'])" }

# Only these switches: none taken over from the shell this is started in.
Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
$env:LARP_CACHE_DIR = $cache
# GIMZZY: saves, settings and logs live in $home_. A data folder from an earlier
# version beside this script's folder is copied there the first time, and left where it is.
$env:LARP_DATA_DIR = Join-Path $home_ 'data'
$oldData = Join-Path $here 'data'
if (-not (Test-Path $env:LARP_DATA_DIR) -and (Test-Path $oldData)) {
    New-Item -ItemType Directory -Force $home_ | Out-Null
    $copy = "$($env:LARP_DATA_DIR).copying"
    if (Test-Path $copy) { Remove-Item -LiteralPath $copy -Recurse -Force }
    Copy-Item -LiteralPath $oldData -Destination $copy -Recurse
    Rename-Item -LiteralPath $copy -NewName 'data'
    Write-Host "saves: copied from $oldData to $($env:LARP_DATA_DIR)"
}
$env:LARP_FRAME_RATE = $opt['frame_rate']
if ($opt['audio_reverb'] -eq 'off') { $env:LARP_DSP_CONVOLVE = '0' }
if ($opt['audio_gain'] -ne 'default') { $env:LARP_DSP_GAIN = $opt['audio_gain'] }
if ($opt['recording_threads'] -ne 'default') { $env:LARP_SUBRENDER_WORKERS = $opt['recording_threads'] }
if ($opt['keyboard'] -eq 'on') { $env:LARP_KEYBOARD = '1' }
if ($opt['mouse_sensitivity'] -ne 'default') { $env:LARP_MOUSE_SENS = $opt['mouse_sensitivity'] }
if ($opt['shader_wait'] -eq 'skip' -and -not $Precompile) { $env:LARP_PIPELINE_WAIT = '0' }
if ($opt['shader_wait_in_play'] -eq 'wait') { $env:LARP_PIPELINE_IN_PLAY = 'wait' }
if ($Resolution) { $env:LARP_RESOLUTION = $Resolution }
# Set here, after the LARP_* cleanup above: play-5060.ps1 setting LARP_STALL_S itself was cleared by it.
if ($StallSeconds -gt 0) { $env:LARP_STALL_S = "$StallSeconds" }
if ($DefaultTextureDetail) {
    $set = Join-Path $env:LARP_DATA_DIR '7952987A\settings.ini'
    if (Test-Path -LiteralPath $set) {
        $text = [IO.File]::ReadAllText($set)
        if ($text -match '(?m)^texture_detail\s*=\s*default\s*$') {
            $text = $text -replace '(?m)^texture_detail\s*=\s*default(\s*)$', "texture_detail = $DefaultTextureDetail`$1"
            [IO.File]::WriteAllText($set, $text, (New-Object Text.UTF8Encoding($false)))
            Write-Host "texture detail: set to $DefaultTextureDetail for this card (F10 changes it)"
        }
    }
}
$env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
$env:LARP_FSR_PATH = Join-Path $bin 'fsr'
# MFG Unlocker (someone else's mod, not included): used if you put it at bin\mfg\MFGUnlocker.dll.
$mfg = Join-Path $bin 'mfg\MFGUnlocker.dll'
if (Test-Path $mfg) {
    $env:LARP_MFG_UNLOCKER = $mfg
    # MFG Unlocker works through the Streamline generator: chosen here while the setting is still default.
    $set = Join-Path $env:LARP_DATA_DIR '7952987A\settings.ini'
    if (Test-Path -LiteralPath $set) {
        $text = [IO.File]::ReadAllText($set)
        if ($text -notmatch '(?m)^\s*mfg_unlocker\s*=\s*off' -and $text -match '(?m)^frame_generator\s*=\s*default') {
            $text = $text -replace '(?m)^frame_generator\s*=\s*default', 'frame_generator = streamline'
            [IO.File]::WriteAllText($set, $text, (New-Object Text.UTF8Encoding($false)))
            Write-Host 'MFG Unlocker: frame generator set to streamline (F10 changes it)'
        }
    }
    # The mod's own Backspace menu is taken away: its key becomes F24 (135), which keyboards lack.
    # Frame generation is set in the F10 menu. The mod keeps this file beside larp.exe.
    $ui = Join-Path $bin 'RTX40MFG-UI.ini'
    $lines = @(); if (Test-Path $ui) { $lines = @(Get-Content $ui | Where-Object { $_ -notmatch '^\s*(ToggleKey|FirstLaunchMenuShown)\s*=' }) }
    if ($lines -notcontains '[Overlay]') { $lines += '[Overlay]' }
    $out = foreach ($line in $lines) { $line; if ($line -eq '[Overlay]') { 'ToggleKey=135'; 'FirstLaunchMenuShown=1' } }
    Set-Content -LiteralPath $ui -Encoding ascii -Value $out
}

$logs = Join-Path $home_ 'logs'
New-Item -ItemType Directory -Force $env:LARP_CACHE_DIR, $env:LARP_DATA_DIR, $logs | Out-Null
# Each launch writes a log of its own, play-<date>-<time>.log (the newest 10 kept), copied to play.log at the end:
# a single play.log lost a driving run's log on 2026-12-06.
$log = Join-Path $logs "play-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
Get-ChildItem -LiteralPath $logs -Filter 'play-*.log' | Sort-Object Name -Descending | Select-Object -Skip 9 | Remove-Item -Force
Set-Location $here
$args_ = @('run', "`"$title`"", '--execute')
if ($Precompile) { $args_ += '--precompile' }
if ($SeriesS) { $args_ += @('--console', 'series-s') }
if ($opt['stream_budget'] -ne 'default') { $args_ += @('--stream-budget', $opt['stream_budget']) }
$args_ += '--'
if (-not $Intro) { $args_ += '-skipToIIS' }
Write-Host "game: $title, as an Xbox Series $(if ($SeriesS) { 'S' } else { 'X' })"
Write-Host "options.ini: $($opt['frame_rate']) frames a second, stream budget $($opt['stream_budget'])"
Write-Host "saves: $($env:LARP_DATA_DIR)"
Write-Host "log:  $log"
$p = Start-Process -FilePath (Join-Path $bin 'larp.exe') -ArgumentList $args_ -NoNewWindow -PassThru `
    -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$null = $p.Handle
$p.WaitForExit()
Get-Content "$log.err" | Add-Content $log
Remove-Item -LiteralPath "$log.err"
Copy-Item -LiteralPath $log (Join-Path $logs 'play.log') -Force
Write-Host "exit $($p.ExitCode)"
exit $p.ExitCode
