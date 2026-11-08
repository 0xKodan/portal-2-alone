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
if (Test-Path $ConsoleLog) { Remove-Item $ConsoleLog }
$shotDir = Join-Path $GameDir 'portal2\screenshots'
$t0 = Get-Date

& "$PSScriptRoot\launch.ps1" -Map $Map -Windowed -Wait -TimeoutSec $TimeoutSec -Extra $Extra

if ($null -ne $progressBak) { Set-Content -NoNewline -Encoding ascii $progress $progressBak }
elseif (Test-Path $progress) { Remove-Item $progress }

# Normal deploy again so the test flag doesn't linger
& "$PSScriptRoot\deploy.ps1" | Out-Null

$outDir = Join-Path $RepoDir "tests\out\$Name"
New-Item -ItemType Directory -Force $outDir | Out-Null
if (Test-Path $ConsoleLog) { Copy-Item $ConsoleLog (Join-Path $outDir 'console.log') -Force }
if (Test-Path $shotDir) {
    Get-ChildItem $shotDir | Where-Object { $_.LastWriteTime -ge $t0 } | Copy-Item -Destination $outDir -Force
}

$lines = if (Test-Path $ConsoleLog) { Get-Content $ConsoleLog | Where-Object { $_ -match '\[SOLO' -or $_ -match 'AN ERROR HAS OCCURED|script error|\(eval\)' } } else { @('NO console.log') }
$lines
$pass = ($lines | Where-Object { $_ -match '\[SOLO-TEST\] PASS' }).Count
$fail = ($lines | Where-Object { $_ -match '\[SOLO-TEST\] FAIL' }).Count
"==== $Name : PASS=$pass FAIL=$fail  (artifacts: $outDir)"
