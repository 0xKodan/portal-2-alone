# Build plugin/solo_radial.cpp -> mod/addons/solo_radial.dll (32-bit, static CRT)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$vcvars = 'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars32.bat'
$src = Join-Path $repo 'plugin\solo_radial.cpp'
$outDir = Join-Path $repo 'mod\addons'
$objDir = Join-Path $repo 'plugin\obj'
New-Item -ItemType Directory -Force $outDir, $objDir | Out-Null
$cmd = "`"$vcvars`" >nul && cl /nologo /O2 /MT /LD /EHsc /W3 /Fo`"$objDir\\`" `"$src`" /link /OUT:`"$outDir\solo_radial.dll`" /IMPLIB:`"$objDir\solo_radial.lib`" user32.lib"
cmd /c $cmd
if ($LASTEXITCODE -ne 0) { throw "build failed ($LASTEXITCODE)" }
Get-Item (Join-Path $outDir 'solo_radial.dll') | Select-Object Name, Length, LastWriteTime
