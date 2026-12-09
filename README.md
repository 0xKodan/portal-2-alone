# Portal 2 Alone

A mod for playing the Portal 2 co-op campaign alone. You are always player 1; player 2 is a bot you direct with the ping menu.
When a section needs both players to act at once, **swap (H)** exchanges the two characters' identities (position, view, team, model and portal ownership), so you take over the other side.

The intended way to play is to **swap as little as possible**. Finish a map without a single swap to earn its no-swap badge.

- Supported: calibration, the hub, and co-op courses 1-6 (community co-op maps are planned)
- Progress is saved separately in `portal2/SAVE/solo_coop_progress.txt`. Your regular co-op save is left untouched.

## Installation

### From a release
Download the latest zip from [Releases](https://github.com/0xKodan/portal-2-alone/releases), close Portal 2 and extract it into the Portal 2 folder (Steam: right-click Portal 2 > Manage > Browse local files). To remove the mod, run `Portal 2 Alone uninstall.cmd` from that folder: it deletes only the mod's files and gives back the keys the mod bound.

### From source
Requirements: Windows, Portal 2 (Steam), PowerShell, Python 3. Building the plugin yourself requires Visual Studio 2022 (Desktop development with C++).

```powershell
.\tools\build_plugin.ps1     # plugin/solo_radial.cpp -> mod/addons/solo_radial.dll
.\tools\deploy.ps1           # mod/ -> <Portal 2>\update (adds only the mod's own files)
```
- To uninstall, run `.\tools\deploy.ps1 -Uninstall`. It removes exactly the files the mod added.
- The game is found through your Steam libraries (`tools/common.ps1`); set `PORTAL2_DIR` to point the tools at another copy.
- `.\tools\release.ps1` builds the release zip in `dist/`.

## Getting started
Main menu -> **Co-op** -> **Play Solo** (홀로 플레이). A new player starts at calibration (`mp_coop_start`); after that you start in the hub.
- You can also open a map from the console, e.g. `exec solo; ss_map mp_coop_lobby_3`.
- For development, `.\tools\launch.ps1 -Map mp_coop_doors` launches the game straight into a map.

Note: the mod leaves `sv_cheats` at 0 and runs the few cheat commands it needs through its plugin. Steam achievements unlock only with Options > Play Solo > achievements on (off by default) and `sv_cheats` 0 since the map was loaded. Turn `sv_cheats 1` on yourself if you want cheats; achievements then stay off until the next map load.

## Directing the bot

### Ping menu (Z)
The game's own ping menu is used as is. The actions offered depend on what you point at.

| Ping | Bot action |
|---|---|
| Move | Finds a path and walks there. At a closed door it waits and goes through once it opens; at an exit lift it gets in |
| Look | Looks at that spot and turns a nearby laser toward it |
| Portal 1 / Portal 2 | Fires the bot's portal onto that surface |
| Enter portal | Walks or jumps into that portal |
| Press button | Presses a pedestal button, or stands on a floor button |
| Pull lever | Pulls the lever |
| Pick up / put down cube | Picks up a cube, or puts the held cube down there (centered on a cube button) |
| Ride faith plate | Launches off an Aerial Faith Plate |
| Ride funnel | Rides an Excursion Funnel |
| Follow / Countdown | Outside stacking: the bot follows you until you give another order or press stop. While stacking: a wait in the action stack (1-9 s, set with the mouse wheel) |
| Die | On goo or a deadly pit: the bot jumps into the nearest one it can reach (for when it has to respawn) |

### Keys
The mod binds these keys once, on the first solo map; after that they are yours to change in Options > Keyboard/Mouse > Edit keys (Play Solo). To undo the binds, enter `exec solo_unbind` in the console. Outside Play Solo the keys do nothing (TAB keeps the game's own use).

| Key | Action |
|---|---|
| H | Swap (Atlas <-> P-body) |
| N | Action stack: press once to queue the following pings, press again to run them in order |
| ALT | Hold while pinging during stacking to have the bot do that ping right away instead of queueing it |
| B | Stop the bot (a running stack stops and stays). While stacking: tap to take the last action off, hold to empty the stack |
| TAB | Hold to see the bot's view (split screen) |
| F8 | Bug report: opens a window over the pause menu. Pick the map where the problem happened (from the last 8 maps you played), then describe what went wrong. Send uploads your note and the mod's own log lines from that map (nothing else from your console, and Windows user names in paths are masked) to the developer's report server, and shows a report number. If sending fails, the same text is saved on your desktop instead (`Portal 2 Alone bug report <date time>.txt`) |

## No-swap badge
The badge sits in the upper left corner of the HUD on every course map. The first swap fizzles it and leaves a dashed outline.
Finishing a map with the badge intact earns that level's badge for good; the level select screen shows the selected level's badge, or its dashed outline if you haven't earned it yet.

## Development
| Path | Contents |
|---|---|
| `mod/scripts/vscripts/solo/` | The mod itself (VScript/Squirrel): bot, pathfinding, swap, pings, no-swap badge, progress |
| `mod/scripts/vscripts/solo/mapfix/` | Per-map fixes |
| `mod/scripts/vscripts/solo/maps/` | Brush entity floor data (generated by `tools/brushfloors.py`; do not edit by hand) |
| `plugin/solo_radial.cpp` | Server plugin: ping menu hookup, bot usercmd input, engine traces, progress, HUD |
| `mod/vpk/` | Menu and HUD resources packed into `pak02_dir.vpk` (`tools/makevpk.py`; `deploy.ps1` packs it automatically) |
| `tools/` | Deploy, launch, build and resource generation scripts |
| `tests/` | Automated tests that run in game (`tests/README.md`) |
| `docs/` | Research notes and the chamber matrix |

```powershell
.\tools\test.ps1 -Name maze_stairs -Map mp_coop_tbeam_maze -TimeoutSec 200   # results: tests/out/<name>/
```
- The mod installs into `update/` rather than a `portal2_dlcN` folder: even an empty `portal2_dlcN` folder breaks most game sounds.
- If you only changed scripts while the game is running, `script_execute solo/reload` in the console reloads the mod's scripts.

## License
The mod's code and its own resources are under the [MIT License](LICENSE).
Portal 2 and its assets are owned by Valve Corporation and are not covered by this license. A legitimate copy of Portal 2 is required.
