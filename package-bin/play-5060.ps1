# For a hybrid-graphics laptop with an RTX 5060 8 GB (play-5060.cmd). Makes Windows run larp.exe on the
# high-performance GPU (without it the integrated GPU is used and the game crawls at a few frames a second),
# then starts the game as a Series S with a 3500 MB stream budget, so it stays inside 8 GB of video memory.
# A stream_budget set in options.ini wins over the 3500. LARP_NO_GPU_PREF=1 skips the GPU preference.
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
& (Join-Path $PSScriptRoot 'launch.ps1') -SeriesS -DefaultStreamBudget 3500 @args
exit $LASTEXITCODE
