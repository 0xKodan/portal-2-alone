# Shared paths for the solo co-op tools.
$Script:GameDir    = 'C:\Program Files (x86)\Steam\steamapps\common\Portal 2'
# Mod files go into Valve's always-mounted "update" folder (higher priority than portal2/).
# NOT a portal2_dlcN folder: the mere existence of portal2_dlc3 (even empty) breaks most game sounds.
$Script:ModDir     = Join-Path $GameDir 'update'
$Script:LegacyDir  = Join-Path $GameDir 'portal2_dlc3'
$Script:RepoDir    = Split-Path -Parent $PSScriptRoot
$Script:ConsoleLog = Join-Path $GameDir 'portal2\console.log'

# Files we own inside ModDir (relative). Everything else in update/ belongs to Valve - never touch it.
$Script:OwnedPaths = @(
    'scripts\vscripts\mapspawn.nut',
    'scripts\vscripts\solo',
    'cfg\solo.cfg', 'cfg\solo_binds.cfg', 'cfg\solo_unbind.cfg'
)
$Script:PluginRel = 'addons\solo_radial.dll'   # handled separately (may be locked while the game runs)
