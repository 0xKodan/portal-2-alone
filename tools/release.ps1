# Build the release zip: dist/Portal2Alone-<date>.zip with the mod's own files under update/ (as tools/deploy.ps1 puts
# them, without the tests, solo/dev.nut, test_config or options), an uninstaller and a read-me. The player extracts it
# into the Portal 2 folder. Build the plugin first (tools/build_plugin.ps1); pak02_dir.vpk is packed here when stale.
param([string]$Version = (Get-Date -Format 'yyyy-MM-dd'))
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"

$src = Join-Path $RepoDir 'mod'
$dll = Join-Path $src $PluginRel
if (-not (Test-Path $dll)) { throw "mod\$PluginRel not found - run tools/build_plugin.ps1 first" }
$newestPlugin = Get-ChildItem (Join-Path $RepoDir 'plugin') -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($newestPlugin.LastWriteTime -gt (Get-Item $dll).LastWriteTime) { throw "plugin\$($newestPlugin.Name) is newer than the DLL - run tools/build_plugin.ps1" }
& python -I (Join-Path $RepoDir 'tools\makevpk.py') | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'tools/makevpk.py failed' }
& powershell -NoProfile -File (Join-Path $RepoDir 'tools\nutcheck.ps1') | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'tools/nutcheck.ps1 failed - a script does not compile' }

$dist = Join-Path $RepoDir 'dist'
$stage = Join-Path $dist 'stage'
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
$update = Join-Path $stage 'update'
New-Item -ItemType Directory -Force $update | Out-Null

# every owned path that exists in mod/ (the old names in $OwnedPaths are only there for clean-up), plus the plugin
foreach ($rel in @($OwnedPaths) + @($PluginRel)) {
    $from = Join-Path $src $rel
    if (-not (Test-Path $from)) { continue }
    $to = Join-Path $update $rel
    New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
    Copy-Item -Recurse $from $to
}
# never in a release: developer and test switches
foreach ($rel in 'scripts\vscripts\solo\dev.nut', 'scripts\vscripts\solo\test_config.nut', 'scripts\vscripts\solo\options.nut', 'scripts\vscripts\solo\tests') {
    $p = Join-Path $update $rel
    if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}

# the uninstaller: removes exactly the mod's files, then gives the keys the mod bound back to the game (config.cfg)
$dirs = @(); $files = @()
foreach ($rel in @($OwnedPaths) + @($PluginRel)) {
    if ((Test-Path (Join-Path $src $rel) -PathType Container) -or $rel -match '\\solo$|\\screens$') { $dirs += $rel } else { $files += $rel }
}
$lines = @(
    '@echo off',
    'rem Portal 2 Alone uninstaller: run it from the Portal 2 folder with the game closed.',
    'cd /d "%~dp0"',
    'if not exist "portal2.exe" ( echo Put this file in the Portal 2 folder ^(next to portal2.exe^) and run it again. & pause & exit /b 1 )',
    'tasklist /FI "IMAGENAME eq portal2.exe" | find /I "portal2.exe" >nul && ( echo Close Portal 2 first. & pause & exit /b 1 )'
)
foreach ($d in $dirs) { $lines += "if exist ""update\$d"" rd /s /q ""update\$d""" }
foreach ($f in $files) { $lines += "if exist ""update\$f"" del /q ""update\$f""" }
# the keys: B H N SHIFT G V F8 unbound and TAB back to +remote_view, only where they still hold the mod's commands
$fix = '$c=''portal2\cfg\config.cfg''; if(Test-Path $c){$t=Get-Content $c | Where-Object { $_ -notmatch ''^bind \x22[^\x22]+\x22 \x22(\+solo_stop|solo_stop|solo_swap|solo_stack|solo_stack_clear|\+solo_now|\+solo_nowmenu|solo_report)\x22'' } | ForEach-Object { $_ -replace ''^bind \x22TAB\x22 \x22\+solo_peek\x22'', (''bind ''+[char]34+''TAB''+[char]34+'' ''+[char]34+''+remote_view''+[char]34) }; Set-Content -Encoding ascii $c $t}'
$lines += "powershell -NoProfile -ExecutionPolicy Bypass -Command ""$fix"""
$lines += 'echo Portal 2 Alone has been removed. Your saves and progress files are kept.'
$lines += 'pause'
$lines += 'del "%~f0"'
Set-Content -Encoding ascii (Join-Path $stage 'Portal 2 Alone uninstall.cmd') ($lines -join "`r`n")

$readme = @"
Portal 2 Alone $Version

Install
  1. Close Portal 2.
  2. Extract everything in this zip into the Portal 2 folder (Steam: right-click Portal 2 > Manage > Browse local files).
     The folder "update" merges with the game's own; allow it to replace files when an older version is there.
  3. Start Portal 2: Co-op > Play Solo.

Uninstall
  Close Portal 2 and run "Portal 2 Alone uninstall.cmd" in the Portal 2 folder. It removes only the mod's files and
  gives the keys the mod bound (B H N SHIFT G V F8 TAB) back. Your saves and solo progress (portal2\SAVE) are kept.
"@
Set-Content -Encoding ascii (Join-Path $stage 'Portal 2 Alone README.txt') ($readme -replace "`n", "`r`n")

$zip = Join-Path $dist "Portal2Alone-$Version.zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
# (not Compress-Archive: Windows PowerShell 5's writes backslashes into the entry names, which other unzip tools take
# as part of a file name)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($zip, 'Create')
try {
    foreach ($f in Get-ChildItem -Recurse -File $stage) {
        $name = $f.FullName.Substring($stage.Length + 1) -replace '[\\]', '/'
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.FullName, $name, 'Optimal')
    }
} finally { $archive.Dispose() }
Remove-Item -Recurse -Force $stage
"Release: $zip ($([math]::Round((Get-Item $zip).Length / 1MB, 1)) MB)"
