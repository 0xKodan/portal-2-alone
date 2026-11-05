# Copy the mod into <Portal 2>\update (only our own files; see $OwnedPaths). Uninstall removes exactly those.
param(
    [string]$TestName = '',   # when set, writes solo/test_config.nut so the test runner activates
    [switch]$Uninstall
)
. "$PSScriptRoot\common.ps1"

function Remove-Owned {
    foreach ($rel in $OwnedPaths) {
        $p = Join-Path $ModDir $rel
        if (Test-Path $p) { Remove-Item -Recurse -Force $p }
    }
    # old install location (broke game sounds) - clean up if still there
    if ($Uninstall -and (Test-Path (Join-Path $ModDir $PluginRel))) { Remove-Item -Force (Join-Path $ModDir $PluginRel) }
    if (Test-Path $LegacyDir) { Remove-Item -Recurse -Force $LegacyDir; "Removed legacy $LegacyDir" }
}

if (-not (Test-Path (Join-Path $ModDir 'pak01_dir.vpk'))) { throw "Unexpected game layout: $ModDir has no pak01_dir.vpk" }
if ((Test-Path (Join-Path $ModDir 'scripts\vscripts\mapspawn.nut')) -and -not (Test-Path (Join-Path $ModDir 'scripts\vscripts\solo'))) {
    throw 'update\scripts\vscripts\mapspawn.nut exists but is not ours (no solo\ next to it) - refusing to overwrite'
}

Remove-Owned
if ($Uninstall) { "Uninstalled from $ModDir"; return }

$src = Join-Path $RepoDir 'mod'
New-Item -ItemType Directory -Force (Join-Path $ModDir 'scripts\vscripts') | Out-Null
New-Item -ItemType Directory -Force (Join-Path $ModDir 'cfg') | Out-Null
Copy-Item (Join-Path $src 'scripts\vscripts\mapspawn.nut') (Join-Path $ModDir 'scripts\vscripts\mapspawn.nut')
Copy-Item -Recurse (Join-Path $src 'scripts\vscripts\solo') (Join-Path $ModDir 'scripts\vscripts\solo')
Get-ChildItem (Join-Path $src 'cfg') -Filter 'solo*.cfg' | Copy-Item -Destination (Join-Path $ModDir 'cfg')
$dll = Join-Path $src $PluginRel
$dllTo = Join-Path $ModDir $PluginRel
if (Test-Path $dll) {
    New-Item -ItemType Directory -Force (Split-Path $dllTo) | Out-Null
    $same = (Test-Path $dllTo) -and ((Get-FileHash $dll).Hash -eq (Get-FileHash $dllTo).Hash)
    if (-not $same) {
        try { Copy-Item $dll $dllTo -Force -ErrorAction Stop }
        catch { Write-Warning "plugin DLL is in use (game running?) - not updated: $dllTo" }
    }
}

# Test hooks: tests/*.nut -> scripts/vscripts/solo/tests, plus test_config.nut
$testsTo = Join-Path $ModDir 'scripts\vscripts\solo\tests'
New-Item -ItemType Directory -Force $testsTo | Out-Null
Get-ChildItem (Join-Path $RepoDir 'tests') -Filter *.nut -ErrorAction SilentlyContinue | Copy-Item -Destination $testsTo
if ($TestName) {
    Set-Content -Encoding ascii (Join-Path $ModDir 'scripts\vscripts\solo\test_config.nut') "SOLO_TEST <- `"$TestName`""
}

"Deployed to $ModDir" + $(if ($TestName) { " (test: $TestName)" } else { '' })
