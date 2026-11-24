# Run a scripted in-game test: deploy with test flag, launch, wait for quit, summarise [SOLO-TEST] lines.
param(
    [Parameter(Mandatory)][string]$Name,         # tests/<Name>.nut
    [string]$Map = 'mp_coop_doors',
    [int]$TimeoutSec = 240,
    [string[]]$Extra = @()     # extra launch arguments (e.g. '+ss_pipsplit','1')
)
. "$PSScriptRoot\common.ps1"

if (Get-Process portal2 -ErrorAction SilentlyContinue) { throw 'Portal 2 is already running - close it first.' }

# tests must never change the player's real course progress (plugin store) - back it up and restore it
$progress = Join-Path $GameDir 'portal2\SAVE\solo_coop_progress.txt'
$progressBak = if (Test-Path $progress) { Get-Content -Raw $progress } else { $null }

& "$PSScriptRoot\deploy.ps1" -TestName $Name
# solo.cfg sends the console to portal2\solo_console.log (con_logfile) once it runs: the test lines land there,
# -condebug's console.log only has what came before
$soloLog = Join-Path $GameDir 'portal2\solo_console.log'
# (solo_console.log is also the player's own log: keep it, read only what this run appends)
if (Test-Path $ConsoleLog) { Remove-Item $ConsoleLog }
$soloStart = if (Test-Path $soloLog) { (Get-Item $soloLog).Length } else { 0 }
$shotDir = Join-Path $GameDir 'portal2\screenshots'
$t0 = Get-Date

# Scripted tests drive the game through console commands, so skip gameplay mouse capture.
& "$PSScriptRoot\launch.ps1" -Map $Map -Windowed -Minimized -Wait -TimeoutSec $TimeoutSec -Extra (@('-nomouse', '+ss_force_primary_fullscreen', '0') + $Extra)

if ($null -ne $progressBak) { Set-Content -NoNewline -Encoding ascii $progress $progressBak }
elseif (Test-Path $progress) { Remove-Item $progress }

# Normal deploy again so the test flag doesn't linger
& "$PSScriptRoot\deploy.ps1" | Out-Null

$outDir = Join-Path $RepoDir "tests\out\$Name"
New-Item -ItemType Directory -Force $outDir | Out-Null
$outLog = Join-Path $outDir 'console.log'
$all = @()
if (Test-Path $ConsoleLog) { $all += Get-Content $ConsoleLog }
if (Test-Path $soloLog) {
    $fs = [System.IO.File]::Open($soloLog, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -gt $soloStart) { $null = $fs.Seek($soloStart, 'Begin') } else { $null = $fs.Seek(0, 'Begin') }
        $sr = New-Object System.IO.StreamReader($fs)
        $all += ($sr.ReadToEnd() -split "`r?`n")
    } finally { $fs.Close() }
}
Set-Content -Encoding utf8 $outLog $all
if (Test-Path $shotDir) {
    Get-ChildItem $shotDir | Where-Object { $_.LastWriteTime -ge $t0 } | Copy-Item -Destination $outDir -Force
}

$lines = if ($all.Count -gt 0) { $all | Where-Object { $_ -match '\[SOLO' -or $_ -match 'AN ERROR HAS OCCURED|script error|\(eval\)' } } else { @('NO console.log') }
$lines
$pass = ($lines | Where-Object { $_ -match '\[SOLO-TEST\] PASS' }).Count
$fail = ($lines | Where-Object { $_ -match '\[SOLO-TEST\] FAIL' }).Count
"==== $Name : PASS=$pass FAIL=$fail  (artifacts: $outDir)"
