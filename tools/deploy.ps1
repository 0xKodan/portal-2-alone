# Copy the mod into <Portal 2>\update (only our own files; see $OwnedPaths). Uninstall removes exactly those.
param(
    [string]$TestName = '',   # when set, writes solo/test_config.nut so the test runner activates
    [switch]$Uninstall
)
. "$PSScriptRoot\common.ps1"

# Pictures and fonts are copied over in place, not deleted first: deleted while the game runs, it took them as missing
# for the rest of the session (the result sign came up as the purple-black checkerboard)
$KeepInPlace = @('materials\vgui\solo', 'resource\solo')
function Remove-Owned {
    foreach ($rel in $OwnedPaths) {
        if (-not $Uninstall -and $KeepInPlace -contains $rel) { continue }
        $p = Join-Path $ModDir $rel
        if (Test-Path $p) { Remove-Item -Recurse -Force $p }
    }
    # old install location (broke game sounds) - clean up if still there
    if ($Uninstall -and (Test-Path (Join-Path $ModDir $PluginRel))) { Remove-Item -Force (Join-Path $ModDir $PluginRel) }
    if (Test-Path $LegacyDir) { Remove-Item -Recurse -Force $LegacyDir; "Removed legacy $LegacyDir" }
}

# the game holds the DLL and the VPK open: an uninstall while it runs would stop halfway
if ($Uninstall -and (Get-Process portal2 -ErrorAction SilentlyContinue)) { throw 'Portal 2 is running - close it before uninstalling' }
if (-not (Test-Path (Join-Path $ModDir 'pak01_dir.vpk'))) { throw "Unexpected game layout: $ModDir has no pak01_dir.vpk" }
if ((Test-Path (Join-Path $ModDir 'scripts\vscripts\mapspawn.nut')) -and -not (Test-Path (Join-Path $ModDir 'scripts\vscripts\solo'))) {
    throw 'update\scripts\vscripts\mapspawn.nut exists but is not ours (no solo\ next to it) - refusing to overwrite'
}

# local switches (solo/options.nut) are the player's own: keep them across deploys
$optionsFile = Join-Path $ModDir 'scripts\vscripts\solo\options.nut'
$options = if (Test-Path $optionsFile) { Get-Content -Raw $optionsFile } else { $null }

Remove-Owned
$notDeployed = @()   # files the running game holds: left old (the summary at the end says so)
if ($Uninstall) {
    # the keys the mod bound go back to the game (B H N SHIFT G V F8 unbound, TAB +remote_view), as the release's uninstaller does
    $cfg = Join-Path $GameDir 'portal2\cfg\config.cfg'
    if (Test-Path $cfg) {
        $q = [char]34
        $t = Get-Content $cfg | Where-Object { $_ -notmatch "^bind $q[^$q]+$q $q(\+solo_stop|solo_stop|solo_swap|solo_stack|solo_stack_clear|\+solo_now|\+solo_nowmenu|solo_report)$q" } |
            ForEach-Object { $_ -replace "^bind ${q}TAB$q $q\+solo_peek$q", "bind ${q}TAB$q $q+remote_view$q" }
        Set-Content -Encoding ascii $cfg $t
    }
    "Uninstalled from $ModDir"; return
}

$src = Join-Path $RepoDir 'mod'
New-Item -ItemType Directory -Force (Join-Path $ModDir 'scripts\vscripts') | Out-Null
New-Item -ItemType Directory -Force (Join-Path $ModDir 'cfg') | Out-Null
Copy-Item (Join-Path $src 'scripts\vscripts\mapspawn.nut') (Join-Path $ModDir 'scripts\vscripts\mapspawn.nut')
Copy-Item -Recurse (Join-Path $src 'scripts\vscripts\solo') (Join-Path $ModDir 'scripts\vscripts\solo')
if ($null -ne $options) { Set-Content -NoNewline -Encoding ascii $optionsFile $options }
Get-ChildItem (Join-Path $src 'cfg') -Filter 'solo*.cfg' | Copy-Item -Destination (Join-Path $ModDir 'cfg')
Copy-Item (Join-Path $src 'scripts\vgui_screens.txt') (Join-Path $ModDir 'scripts\vgui_screens.txt')
Copy-Item (Join-Path $src 'scripts\radialmenu_solo.txt') (Join-Path $ModDir 'scripts\radialmenu_solo.txt')   # ping menu (solo play only: plugin RadialFileSolo)
Copy-Item (Join-Path $src 'scripts\mod_lessons.txt') (Join-Path $ModDir 'scripts\mod_lessons.txt')   # partner-view hint shows TAB (+solo_peek)
Copy-Item (Join-Path $src 'scripts\signifier_textures.txt') (Join-Path $ModDir 'scripts\signifier_textures.txt')   # ping icons + 4..9 s countdown
Copy-Item -Recurse (Join-Path $src 'scripts\screens') (Join-Path $ModDir 'scripts\screens')
New-Item -ItemType Directory -Force (Join-Path $ModDir 'materials\vgui\solo') | Out-Null
Get-ChildItem (Join-Path $ModDir 'materials\vgui\solo') -File | Where-Object { -not (Test-Path (Join-Path $src ('materials\vgui\solo\' + $_.Name))) } |
    ForEach-Object { Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue }   # gone from the mod
Get-ChildItem (Join-Path $src 'materials\vgui\solo') -File | ForEach-Object {
    $to = Join-Path $ModDir ('materials\vgui\solo\' + $_.Name)
    # unchanged files are left alone (the game may hold them open)
    if (-not (Test-Path $to) -or (Get-Item $to).Length -ne $_.Length -or (Get-FileHash $to).Hash -ne (Get-FileHash $_.FullName).Hash) {
        try { Copy-Item $_.FullName $to -Force -ErrorAction Stop } catch { Write-Warning "$($_.Exception.Message)" }
    }
}
# menu overrides must be inside a VPK (any VPK beats loose files): update/pak02_dir.vpk, built by tools/makevpk.py
# (a build output, not in git: packed here when missing or older than a file under mod/vpk)
$vpk = Join-Path $src 'pak02_dir.vpk'
$vpkSrcNewest = Get-ChildItem -Recurse -File (Join-Path $src 'vpk') | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not (Test-Path $vpk) -or ($vpkSrcNewest -and $vpkSrcNewest.LastWriteTime -gt (Get-Item $vpk).LastWriteTime)) {
    & python -I (Join-Path $RepoDir 'tools\makevpk.py') | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'tools/makevpk.py failed - pak02_dir.vpk not built' }
}
try { Copy-Item (Join-Path $src 'pak02_dir.vpk') (Join-Path $ModDir 'pak02_dir.vpk') -ErrorAction Stop }
catch { Write-Warning "pak02_dir.vpk is in use (game running?) - not updated"; $notDeployed += 'pak02_dir.vpk' }
New-Item -ItemType Directory -Force (Join-Path $ModDir 'resource\solo') | Out-Null
Get-ChildItem (Join-Path $ModDir 'resource\solo') -File | Where-Object { -not (Test-Path (Join-Path $src ('resource\solo\' + $_.Name))) } |
    ForEach-Object { Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue }   # gone from the mod (the old Pretendard fonts)
Get-ChildItem (Join-Path $src 'resource\solo') -File | ForEach-Object {   # localization files (tools/lang.py), in place
    $to = Join-Path $ModDir ('resource\solo\' + $_.Name)
    if (-not (Test-Path $to) -or (Get-FileHash $to).Hash -ne (Get-FileHash $_.FullName).Hash) {
        try { Copy-Item $_.FullName $to -Force -ErrorAction Stop } catch { Write-Warning "$($_.Exception.Message)" }
    }
}
New-Item -ItemType Directory -Force (Join-Path $ModDir 'addons') | Out-Null
Copy-Item (Join-Path $src 'addons\solo_radial.vdf') (Join-Path $ModDir 'addons\solo_radial.vdf')   # plugin loads at startup (menu button)
$dll = Join-Path $src $PluginRel
$dllTo = Join-Path $ModDir $PluginRel
if (Test-Path $dll) {
    New-Item -ItemType Directory -Force (Split-Path $dllTo) | Out-Null
    $same = (Test-Path $dllTo) -and ((Get-FileHash $dll).Hash -eq (Get-FileHash $dllTo).Hash)
    if (-not $same) {
        try { Copy-Item $dll $dllTo -Force -ErrorAction Stop }
        catch { Write-Warning "plugin DLL is in use (game running?) - not updated: $dllTo"; $notDeployed += $PluginRel }
    }
} else {
    Write-Warning "mod\$PluginRel not found - build it with tools/build_plugin.ps1 (or take it from a release)"
}

# a developer install: the bot's debug status lines (solo/hud.nut SoloHud) show. A release (tools/release.ps1) has none.
Set-Content -Encoding ascii (Join-Path $ModDir 'scripts\vscripts\solo\dev.nut') '::SOLO_DEV <- true'

# Test hooks: tests/*.nut -> scripts/vscripts/solo/tests, plus test_config.nut
$testsTo = Join-Path $ModDir 'scripts\vscripts\solo\tests'
New-Item -ItemType Directory -Force $testsTo | Out-Null
Get-ChildItem (Join-Path $RepoDir 'tests') -Filter *.nut -ErrorAction SilentlyContinue | Copy-Item -Destination $testsTo
if ($TestName) {
    Set-Content -Encoding ascii (Join-Path $ModDir 'scripts\vscripts\solo\test_config.nut') "SOLO_TEST <- `"$TestName`""
}

# The scripts (and their build number, solo/build.nut) went in, but a DLL or VPK the game held did not: the game would
# report the new build without that part of the patch. Said loudly, last, so it is not lost among the lines above.
if ($notDeployed.Count -gt 0) {
    $bar = '=' * 72
    Write-Host $bar -ForegroundColor Red
    Write-Host "  NOT DEPLOYED (the game is running): $($notDeployed -join ', ')" -ForegroundColor Red
    Write-Host '  The scripts and their build number are new, these files are still old.' -ForegroundColor Red
    Write-Host '  Quit Portal 2 and run tools/deploy.ps1 again.' -ForegroundColor Red
    Write-Host $bar -ForegroundColor Red
    "Deployed to $ModDir WITHOUT $($notDeployed -join ', ')" + $(if ($TestName) { " (test: $TestName)" } else { '' })
} else {
    "Deployed to $ModDir" + $(if ($TestName) { " (test: $TestName)" } else { '' })
}
