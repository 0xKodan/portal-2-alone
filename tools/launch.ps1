# Launch Portal 2 in local splitscreen co-op on a map.
param(
    [string]$Map = 'mp_coop_doors',
    [string[]]$Extra = @(),
    [switch]$Windowed,
    [switch]$Wait,
    [int]$TimeoutSec = 300,
    [switch]$Minimized
)
. "$PSScriptRoot\common.ps1"

# A Workshop map by its BSP name alone (-Map 1498751877): the game's own path for it, "workshop\<file>\<name>"
# (the form the game loads and the scripts' GetMapName() gives back)
if ($Map -notmatch '[\\/]' -and -not (Test-Path (Join-Path $GameDir "portal2\maps\$Map.bsp"))) {
    $ws = @(Get-ChildItem (Join-Path $GameDir 'portal2\maps\workshop') -Filter "$Map.bsp" -Recurse -ErrorAction SilentlyContinue)
    if ($ws.Count -gt 1) { throw "Workshop map '$Map' is in more than one folder: $($ws.Directory.Name -join ', ')" }
    if ($ws.Count -eq 1) { $Map = "workshop\$($ws[0].Directory.Name)\$Map" }
}

$argv = @('-novid', '-condebug', '-console')
if ($Windowed) { $argv += @('-windowed', '-w', '1280', '-h', '720') }
# sv_cheats: left at 0 (the plugin runs the mod's cheat commands itself); test.ps1 turns it on
# sv_lan 1: avoids "Steam validation rejected" on this machine (user requirement - always on)
# The server opens a map for two players only when its name starts with mp_coop_ or the hidden cvar
# cm_is_current_community_map_coop (the game's own community co-op start) is on (server.dll, the game settings of a
# new map); anything else gets one slot, and the second splitscreen player is turned away (#Valve_Reject_Server_Full)
$coopFlag = if ($Map -notmatch '^mp_coop_') { '1' } else { '0' }
$argv += @('+sv_lan', '1', '+exec', 'solo') + $Extra + @('+cm_is_current_community_map_coop', $coopFlag, '+ss_map', $Map)

$windowOptions = @{}
if ($Minimized) { $windowOptions.WindowStyle = 'Minimized' }
$p = Start-Process -FilePath (Join-Path $GameDir 'portal2.exe') -WorkingDirectory $GameDir -ArgumentList $argv -PassThru @windowOptions
"Started portal2 pid=$($p.Id): $($argv -join ' ')"
if ($Wait) {
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        "Timeout after ${TimeoutSec}s - killing"
        Stop-Process -Id $p.Id -Force
    }
}
