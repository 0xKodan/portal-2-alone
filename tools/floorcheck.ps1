# Check plugin/solo_floors.h (native floor data) against tools/brushfloors.py's files for every official map: builds
# tools/floorgen into tools/floorgen/bin, runs it per map, compares byte for byte. No game needed.
param([string[]]$Maps = @())
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$vcvars = 'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars32.bat'
$src = Join-Path $PSScriptRoot 'floorgen\floorgen.cpp'
$bin = Join-Path $PSScriptRoot 'floorgen\bin'
New-Item -ItemType Directory -Force $bin | Out-Null
$exe = Join-Path $bin 'floorgen.exe'
cmd /c "`"$vcvars`" >nul && cl /nologo /O2 /MT /EHsc /W3 /Fo`"$bin\\`" `"$src`" /link /OUT:`"$exe`"" | Where-Object { $_ -notmatch '^floorgen\.cpp$' }
if ($LASTEXITCODE -ne 0) { throw "floorgen build failed" }
$ref = Join-Path $RepoDir 'mod\scripts\vscripts\solo\maps'
if ($Maps.Count -eq 0) { $Maps = Get-ChildItem $ref -Filter *.nut | ForEach-Object { $_.BaseName } }
$out = Join-Path $bin 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$same = 0; $diff = @()
foreach ($m in $Maps) {
    $o = Join-Path $out "$m.nut"
    & $exe $GameDir $m $o
    if ($LASTEXITCODE -ne 0) { $diff += $m; continue }
    # (a git checkout may give the reference CRLF line ends; floorgen writes LF as brushfloors.py)
    $a = [System.IO.File]::ReadAllText((Join-Path $ref "$m.nut")).Replace("`r`n", "`n"); $b = [System.IO.File]::ReadAllText($o)
    if ($a -ceq $b) { $same++ } else { $diff += $m }
}
"==== floorcheck: $same same, $($diff.Count) different: $($diff -join ' ')"
