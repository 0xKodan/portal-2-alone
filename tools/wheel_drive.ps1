# Drives tests/wait_wheel_live.nut with real input. It TAKES THE MOUSE AND FOCUS (brings the game to the front, moves
# the cursor) - run it only when the user is not using the PC.
# launches the game (windowed, mouse on), waits for the menu to be
# open, then moves the mouse up (onto the wait) and rolls the wheel down twice. Prints the run's solo log lines.
param([string]$Repo = (Split-Path -Parent $PSScriptRoot))
. "$Repo\tools\common.ps1"
if (Get-Process portal2 -ErrorAction SilentlyContinue) { throw 'game running' }
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class In {
  [StructLayout(LayoutKind.Sequential)] public struct MI { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] public struct IN { public uint type; public MI mi; public int pad1, pad2; }
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, IN[] i, int size);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte sc, uint f, IntPtr e);
  public static void Mouse(int dx, int dy, uint data, uint flags) {
    var a = new IN[1]; a[0].type = 0; a[0].mi.dx = dx; a[0].mi.dy = dy; a[0].mi.data = data; a[0].mi.flags = flags;
    SendInput(1, a, Marshal.SizeOf(typeof(IN)));
  }
}
"@
$progress = Join-Path $GameDir 'portal2\SAVE\solo_coop_progress.txt'
$progressBak = if (Test-Path $progress) { Get-Content -Raw $progress } else { $null }
& "$Repo\tools\deploy.ps1" -TestName wait_wheel_live | Out-Null
$soloLog = Join-Path $GameDir 'portal2\solo_console.log'
$start = (Get-Item $soloLog).Length
& "$Repo\tools\launch.ps1" -Map mp_coop_doors -Windowed -Extra @('+ss_force_primary_fullscreen', '0') | Out-Null
function Read-New {
  $fs = [System.IO.File]::Open($soloLog, 'Open', 'Read', 'ReadWrite')
  try { $null = $fs.Seek($start, 'Begin'); (New-Object System.IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Close() }
}
$t0 = Get-Date
while (-not ((Read-New) -match 'SOLO-WHEEL-OPEN')) {
  if (((Get-Date) - $t0).TotalSeconds -gt 120) { break }
  if (-not (Get-Process portal2 -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 300
}
$p = Get-Process portal2 -ErrorAction SilentlyContinue
if ($p) {
  $h = $p.MainWindowHandle
  [In]::ShowWindow($h, 9) | Out-Null
  [In]::keybd_event(0x12, 0, 0, [IntPtr]::Zero); [In]::keybd_event(0x12, 0, 2, [IntPtr]::Zero)   # (alt: lets SetForegroundWindow through)
  [In]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 600
  for ($i = 0; $i -lt 6; $i++) { [In]::Mouse(0, -40, 0, 0x0001); Start-Sleep -Milliseconds 60 }   # up, onto the wait
  Start-Sleep -Milliseconds 500
  for ($i = 0; $i -lt 2; $i++) { [In]::Mouse(0, 0, [uint32]4294967176, 0x0800); Start-Sleep -Milliseconds 300 }   # wheel down (-120)
  "input sent"
}
$p = Get-Process portal2 -ErrorAction SilentlyContinue
if ($p) { if (-not $p.WaitForExit(60000)) { "timeout" } }
if ($null -ne $progressBak) { Set-Content -NoNewline -Encoding ascii $progress $progressBak }
& "$Repo\tools\deploy.ps1" | Out-Null
(Read-New) -split "`r?`n" | Where-Object { $_ -match 'wait wheel|SOLO-WHEEL|SOLO-TEST|stack: \+|FAILED to compile|AN ERROR' }
