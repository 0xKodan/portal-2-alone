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

$argv = @('-novid', '-condebug', '-console')
if ($Windowed) { $argv += @('-windowed', '-w', '1280', '-h', '720') }
# sv_cheats: the plugin sets it at each map (Options > Play Solo > achievements: on = 0, off = 1)
# sv_lan 1: avoids "Steam validation rejected" on this machine (user requirement - always on)
$argv += @('+sv_lan', '1', '+exec', 'solo') + $Extra + @('+ss_map', $Map)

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
