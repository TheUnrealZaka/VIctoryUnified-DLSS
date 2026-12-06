# For a hybrid-graphics laptop with an RTX 5060 8 GB (play-5060.cmd). Makes Windows run larp.exe on the
# high-performance GPU (without it the integrated GPU is used and the game crawls at a few frames a second),
# checks the NVIDIA driver setting larp needs on 8 GB cards, then starts the game as a Series S with a
# 2200 MB stream budget, so it stays inside 8 GB of video memory (upstream larp's docs/faq.md: 8 GB cards
# crash after 5-10 minutes with the 512 MiB driver default or a larger budget).
# A stream_budget set in options.ini wins over the 2200. LARP_NO_GPU_PREF=1 skips the GPU preference.
# Anything else (-Intro, -Resolution 1920x1080) is handed on to launch.ps1.
$exe = Join-Path $PSScriptRoot 'larp.exe'
if (-not $env:LARP_NO_GPU_PREF) {
    try {
        $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        Set-ItemProperty -Path $k -Name $exe -Value 'GpuPreference=2;'
        Write-Host "Windows GPU preference: high performance for $exe"
    } catch { Write-Host "Could not set the GPU preference: $_" -ForegroundColor Yellow }
}
# The NVIDIA setting 0x001abc0f (1 GB) for larp.exe: -Status only reads it. menu.ps1 asks once; this asks
# at each launch until it is set, since an 8 GB card crashes without it.
& (Join-Path $PSScriptRoot 'nvidia-profile.ps1') -Status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'The NVIDIA driver setting for larp.exe is not set: 8 GB cards crash after a few minutes without it.' -ForegroundColor Red
    if ("$(Read-Host 'Set it now? Asks for administrator (Y/n)')".Trim() -notmatch '^[nN]') {
        try { Start-Process -FilePath (Join-Path (Split-Path -Parent $PSScriptRoot) 'nvidia-profile.cmd') -Verb RunAs -Wait }
        catch { Write-Host "not set: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
}
# A stop of 2 s without a frame is reported in the log (which of our threads waits for what; at 6 s every
# thread's stack, once a run), not only one of 20 s: driving on 8 GB freezes for 1-5 s.
# Texture detail one level down while the game's setting is still default: a 2026-12-06 drive froze more and
# more and the game stopped itself after 8 min with its 2200 MB streaming pool full ("TileHeap: used (2199Mb)
# - total (2200Mb)", 884 requests waiting); a level down takes about three quarters off the nearest textures'
# memory, where a larger pool would not fit the card. F10 (Picture, Texture detail) changes it.
& (Join-Path $PSScriptRoot 'launch.ps1') -Intro -SeriesS -DefaultStreamBudget 2200 -DefaultTextureDetail '1 level down' -StallSeconds 2 @args
exit $LASTEXITCODE
