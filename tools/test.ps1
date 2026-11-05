# Run a scripted in-game test: deploy with test flag, launch, wait for quit, summarise [SOLO-TEST] lines.
param(
    [Parameter(Mandatory)][string]$Name,         # tests/<Name>.nut
    [string]$Map = 'mp_coop_doors',
    [int]$TimeoutSec = 240
)
. "$PSScriptRoot\common.ps1"

if (Get-Process portal2 -ErrorAction SilentlyContinue) { throw 'Portal 2 is already running - close it first.' }

& "$PSScriptRoot\deploy.ps1" -TestName $Name
if (Test-Path $ConsoleLog) { Remove-Item $ConsoleLog }
$shotDir = Join-Path $GameDir 'portal2\screenshots'
$t0 = Get-Date

& "$PSScriptRoot\launch.ps1" -Map $Map -Windowed -Wait -TimeoutSec $TimeoutSec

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
