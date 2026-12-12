# Portal 2 Alone

[![Latest Release](https://img.shields.io/github/v/release/0xKodan/portal-2-alone?include_prereleases&style=flat-square)](https://github.com/0xKodan/portal-2-alone/releases)
[![License](https://img.shields.io/github/license/0xKodan/portal-2-alone?style=flat-square)](LICENSE)

English | [한국어](README-ko.md)

**Portal 2 Alone** is a mod for playing Portal 2's co-op campaign solo. You always control Player 1, while Player 2 is a bot you direct with the game's built-in ping menu. When a puzzle needs two actions timed together, you can queue orders with **Action Stacking** (`N`), or press **Swap** (`H`) to trade places, views, teams, and portal ownership with your partner.

It covers Calibration, the Hub, Courses 1-6, and Steam Workshop co-op chambers. Progress is kept in a separate file so your regular co-op save, single-player, and online co-op are left alone. Both English and Korean are included and switch automatically with your Portal 2 language setting (other languages default to English).

The mod is built around minimizing swaps: clear an official course chamber without swapping once to earn its **No-Swap Badge**.

## Installation

Requires Windows and a Steam copy of Portal 2.

1. Download the latest zip from [Releases](https://github.com/0xKodan/portal-2-alone/releases).
2. Close Portal 2 and extract it straight into your Portal 2 folder (*Steam > right-click Portal 2 > Manage > Browse local files*). If updating, let `update/` merge and overwrite older mod files.
3. Launch Portal 2 and pick **Co-op > Play Solo**.
   - First-time runs start in Calibration (`mp_coop_start`); after that, you spawn in the Hub.
   - For Steam Workshop co-op maps, pick **Community Test Chambers > Play Co-op Chambers Solo**.

### Uninstalling

Close Portal 2 and run `Portal 2 Alone uninstall.cmd` in the Portal 2 folder. It removes only the files added by the mod and restores key bindings while leaving your saves and progress files alone.

## Gameplay

**Ping menu (`Z`)**
Hold your ping key to open the radial menu. Available orders depend on what you're aiming at: walls, portals, buttons, cubes, faith plates, funnels, levers, or hazards.

**Action stacking (`N`)**
Press `N` to start queueing pings instead of running them immediately. While stacking, you can also insert 1-9s **Countdown** waits (scroll the mouse wheel to adjust the timer), then press `N` again to run the whole sequence in order.
- Hold `Shift` while pinging (or hold `G` instead of `Z`) to send an immediate order without adding it to the stack.
- Tap `V` to clear the queue and exit stacking in one go.

**Swap (`H`) & No-Swap Badge**
Press `H` whenever you can't see where to aim or just want to handle the other side yourself. Official course maps show a No-Swap Badge in the upper-left corner; your first swap fizzles it into a dashed outline. Finishing a chamber with the badge intact records it permanently on the Hub's level select panels.

**Workshop co-op maps**
You can bring the bot into community co-op chambers from **Community Test Chambers > Play Co-op Chambers Solo**. Because the bot was tuned around the official courses, it can get stuck on unusual community layouts; if it does, send a bug report with `F8`. Community maps don't award No-Swap Badges, so feel free to swap freely.

You can also open the pause menu during Play Solo and click **Guide** for an in-game walkthrough of these mechanics.

## Controls

The mod binds these keys once when you enter your first solo map. You can rebind them under **Options > Keyboard/Mouse > Edit keys > Play Solo**. Outside Play Solo, they do nothing (`Tab` keeps its normal game binding). Run `exec solo_unbind` in the console to remove all mod bindings.

### Keys

| Key | Action |
|---|---|
| `Z` *(game default)* | Hold to open the ping menu |
| `H` | Swap identities (Atlas / P-body) |
| `N` | Start stacking pings; press again to run the stack |
| `Shift` | Hold while pinging during stacking to run immediately instead of queueing |
| `G` | Hold to open the ping menu and execute immediately, even while stacking |
| `V` | Discard all stacked actions and exit stacking (also stops a running stack) |
| `B` | Stop the bot (pauses a running stack). While stacking: tap to undo the last action, hold to clear |
| `Tab` | Hold to view your partner's screen (PIP) |
| `F8` | Open the bug report window |

### Ping menu

| Order | What the bot does |
|---|---|
| **Move** | Finds a path and walks there; waits at closed doors until they open, enters exit lifts, and stands on floor buttons |
| **Look** | Faces the target and aims a held or nearby redirection cube's laser toward it |
| **Portal 1 / Portal 2** | Fires the bot's primary or secondary portal onto that surface |
| **Enter / Fly into portal** | Walks or jumps into the portal (`Enter`), or drops in from above to keep momentum for flings (`Exit / Fly`) |
| **Press button** | Presses a pedestal button, or puts a cube on / stands on a floor button |
| **Pull lever** | Pulls a circuit breaker lever |
| **Pick up / Put down cube** | Picks up a cube, or sets the held cube down (centered on a cube button) |
| **Ride faith plate** | Launches off an Aerial Faith Plate |
| **Ride funnel** | Enters and rides an Excursion Funnel |
| **Follow / Countdown** | Outside stacking: follows you until given another order or stopped. While stacking: adds a 1-9s wait (scroll wheel to adjust) |
| **Die** | On goo or a deadly pit: jumps into the nearest reachable hazard when the bot needs to respawn |

## Options, Saves & Achievements

Open **Options > Play Solo** to configure:

- **Edit keys**: Rebind Play Solo keys under the *Play Solo* section.
- **After running the stack**: Clear the stack automatically when a run finishes, or keep it for replay.
- **Achievement unlocks**: Off by default. Turn on to unlock Steam co-op achievements solo, including solo-adapted conditions for *Professor Portal* and *Friends List With Benefits*.
- **Reset Play Solo**: Wipes solo course progress, no-swap badges, achievement tracking, and hub scoreboard to start over from Calibration (settings, keybinds, and already-unlocked Steam achievements are kept).

Solo progress lives in `portal2/SAVE/solo_coop_progress.txt`, separate from your regular co-op save. Plugin hooks, UI overrides, and mod bindings only activate during Play Solo.

The mod keeps `sv_cheats` at `0` and runs the few internal commands it needs through its server plugin. Achievements unlock only while **Achievement unlocks** is on and `sv_cheats` has stayed `0` since map load; turning `sv_cheats 1` on yourself disables achievements until the next map load.

## Bug Reports

If the bot gets stuck or behaves weirdly, press `F8` to open the report window over the pause menu:

1. Pick the map where it happened (from your last 8 maps).
2. Write a short description and click **Send**.

This uploads only your note and the mod's own log lines for that map (Windows usernames in file paths are masked) and returns a report number. If uploading fails (for example, offline), the same text is saved to your Desktop as `Portal 2 Alone bug report <date time>.txt`.

## Building from Source

You'll need Windows, Portal 2 on Steam, PowerShell, Python 3, and Visual Studio 2022 (*Desktop development with C++*) for the native plugin.

```powershell
.\tools\build_plugin.ps1     # compile plugin/solo_radial.cpp -> mod/addons/solo_radial.dll
.\tools\deploy.ps1           # pack pak02_dir.vpk and copy mod files into <Portal 2>\update
```

Other scripts in `tools/`:

```powershell
.\tools\deploy.ps1 -Uninstall                                              # remove only the mod's files
.\tools\release.ps1                                                        # build release zip in dist/
.\tools\launch.ps1 -Map mp_coop_doors                                      # launch straight into a co-op map
.\tools\test.ps1 -Name maze_stairs -Map mp_coop_tbeam_maze -TimeoutSec 200 # run an automated test (output in tests/out/<name>/)
.\tools\nutcheck.ps1                                                       # compile-check VScripts with Squirrel 2.2.3
python -I tools/sigcheck.py                                                # check plugin byte signatures against game binaries
```

A few notes when working on the mod:
- The scripts locate Portal 2 from your Steam library automatically (`tools/common.ps1`); set `PORTAL2_DIR` to override it.
- You can load a solo map manually from the console with `exec solo; ss_map mp_coop_lobby_3`.
- If you only edited `.nut` scripts while the game is running, run `sv_cheats 1` then `script_execute solo/reload` in the console to hot-reload without restarting the map.
- Always install into `update/`, never a `portal2_dlcN` folder (even an empty `portal2_dlcN` folder breaks most Portal 2 sounds).

Main directories:
- `mod/scripts/vscripts/solo/`: core Squirrel VScripts (bot AI, pathfinding, swap, pings, stacking, badge, progress), plus per-map fixes in `mapfix/` and generated brush floor data in `maps/` (built by `tools/brushfloors.py`, don't edit by hand).
- `plugin/`: C++ server plugin (`solo_radial.cpp`, `solo_path.h`, `solo_floors.h`, `solo_sigs.h`, `solo_report_upload.h`).
- `mod/vpk/`: menu and HUD resources packed into `pak02_dir.vpk` by `tools/makevpk.py`.
- `tools/` and `tests/`: build/deploy/asset scripts and the in-game test suite (`tests/README.md`).

## License

The mod's code and original resources are licensed under the [MIT License](LICENSE).

Portal 2 and its assets belong to Valve Corporation and are not covered by this license. A legitimate copy of Portal 2 is required.
