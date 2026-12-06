# Compile-only syntax check of our .nut files with Squirrel 2.2.3 (the exact version in Portal 2's bin/vscript.dll).
# Catches what makes the game log "FAILED to compile" without launching it. Runtime errors
# (unknown names, null access) still only show up in game.
#   ./tools/nutcheck.ps1                 # mod/scripts/vscripts + tests
#   ./tools/nutcheck.ps1 path\a.nut ...  # just these files/folders
# First run builds tools/nutcheck/bin/nutc.exe (MSVC, 32-bit) from the Squirrel 2.2.3 stable sources;
# if they are missing it downloads them from SourceForge (sha256-checked) to $env:USERPROFILE\tools\squirrel2.
param([string[]]$Paths)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$here = Join-Path $PSScriptRoot 'nutcheck'
$exe = Join-Path $here 'bin\nutc.exe'
$src = Join-Path $here 'nutc.cpp'

if (-not (Test-Path $exe) -or (Get-Item $src).LastWriteTime -gt (Get-Item $exe).LastWriteTime) {
    $root = Join-Path $env:USERPROFILE 'tools\squirrel2'
    $sq = Join-Path $root '2.2.3'
    if (-not (Test-Path (Join-Path $sq 'squirrel\sqcompiler.cpp'))) {
        $tgz = Join-Path $root 'dl\squirrel_2.2.3_stable.tar.gz'
        New-Item -ItemType Directory -Force (Split-Path $tgz) | Out-Null
        Write-Host 'nutcheck: downloading Squirrel 2.2.3 stable sources'
        Invoke-WebRequest -UseBasicParsing -Uri 'https://sourceforge.net/projects/squirrel/files/squirrel2/squirrel%202.2.3%20stable/squirrel_2.2.3_stable.tar.gz/download' -OutFile $tgz -UserAgent 'Wget'
        $hash = (Get-FileHash $tgz -Algorithm SHA256).Hash
        if ($hash -ne 'A822DEF76B177024E45A013017DF43E390CBBC7FAC970A131B50855B54EDED37') { throw "nutcheck: unexpected sha256 $hash" }
        tar -xzf $tgz -C $root
        if ($LASTEXITCODE -ne 0) { throw 'nutcheck: extract failed' }
        Rename-Item (Join-Path $root 'SQUIRREL2') '2.2.3'
    }
    $vcvars = 'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars32.bat'
    $obj = Join-Path $here 'obj'
    New-Item -ItemType Directory -Force (Split-Path $exe), $obj | Out-Null
    Write-Host 'nutcheck: building nutc.exe'
    $cmd = "`"$vcvars`" >nul 2>&1 && cl /nologo /O2 /MT /EHsc /w /I`"$sq\include`" /Fo`"$obj\\`" `"$src`" `"$sq\squirrel\*.cpp`" /Fe`"$exe`""
    cmd /c "$cmd 2>&1" | Where-Object { $_ -notmatch '^\S+\.cpp$|vswhere|operable program|^코드를|^Generating code' }
    if ($LASTEXITCODE -ne 0) { throw "nutcheck: build failed ($LASTEXITCODE)" }
}

if (-not $Paths) { $Paths = @((Join-Path $repo 'mod\scripts\vscripts'), (Join-Path $repo 'tests')) }
$files = foreach ($p in $Paths) {
    if (Test-Path $p -PathType Container) { Get-ChildItem $p -Recurse -Filter *.nut | ForEach-Object FullName }
    else { (Resolve-Path $p).Path }
}
# Relative paths keep the output short; batch to stay under the command-line limit.
Push-Location $repo
try {
    $rel = @($files | ForEach-Object { Resolve-Path -Relative $_ })
    $bad = 0
    for ($i = 0; $i -lt $rel.Count; $i += 150) {
        $out = & $exe @($rel[$i..([Math]::Min($i + 149, $rel.Count - 1))])
        $bad += $LASTEXITCODE
        $out | Where-Object { $_ -notmatch '^nutc: ' }
    }
} finally { Pop-Location }
if ($bad) { Write-Host "nutcheck: $bad of $($rel.Count) files FAILED to compile"; exit 1 }
Write-Host "nutcheck: $($rel.Count) files OK"
