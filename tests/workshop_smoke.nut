// A Workshop co-op map ("workshop\<file>\<name>", no mp_coop_ name): the mod loads at all (this file only runs when
// main.nut did), its brush floor data is built from the BSP, the bot walks a short way, a swap exchanges the bodies,
// the exit tubes are found.
// Map-agnostic: run with -Map <bsp name> (launch.ps1 finds the Workshop folder), e.g. -Map 1498751877.
::WS <- { stage = 0, until = 0.0, dest = null, oh = null, ob = null }
::WSW <- function(t, s) { WS.until = t + s; WS.stage++ }
::WSEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.3); WS.stage = 100 }
// a floor point the bot can walk straight to: 100-200u away, about the same height, nothing in between
::WSPickDest <- function(from) {
	foreach (d in [160.0, 120.0, 200.0, 100.0]) for (local a = 0; a < 360; a += 45) {
		local r = a * PI / 180.0, dir = Vector(cos(r), sin(r), 0)
		local p = SoloFindFloor(from.x + dir.x * d, from.y + dir.y * d, from.z + 40, from.z - 40)
		if (p == null || fabs(p.z - from.z) > 8) continue
		local up = Vector(0, 0, 36)
		if (TraceLine(from + up, p + up, Solo.bot) < 1.0) continue
		return p
	}
	return null
}
::WSStep <- function(t) {
	if (WS.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "workshop_watchdog", "stage " + WS.stage); WSEnd(); return }
	if ((WS.stage == 0 && !SoloSettled()) || t < WS.until) return
	switch (WS.stage) {
	case 0:
		SoloServerCmd("volume 0")
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		local map = GetMapName()
		SoloTest(map.find("workshop") == 0 && map.find("mp_coop_") == null, "workshop_mod_loaded", map)
		SoloLog("WS brush floor data: " + SoloBrushFloorData.len() + " models, human " + SoloVecStr(Solo.human.GetOrigin()) + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		// the plugin builds the floor data from the BSP (solo_floors.h) - none ships for a Workshop map
		SoloTest(::SoloFloorDataFrom == "built from the BSP" && SoloBrushFloorData.len() > 0, "workshop_floor_data",
			::SoloFloorDataFrom + ", " + SoloBrushFloorData.len() + " models, " + SoloWorldClips.len() + " clip walls, " + SoloStaticSolids.len() + " prop walls")
		local lifts = SoloExitLifts(), colours = ""
		foreach (l in lifts) colours += " " + l.color
		SoloTest(lifts.len() == 2, "workshop_exit_lifts_found", lifts.len() + ":" + colours)
		SoloServerCmd("jpeg workshop_smoke_start 85")
		WS.dest = WSPickDest(Solo.bot.GetOrigin())
		if (WS.dest == null) { SoloTest(false, "workshop_bot_walk", "no straight floor around the bot"); WS.stage = 2; break }
		SoloLog("WS walk " + SoloVecStr(Solo.bot.GetOrigin()) + " -> " + SoloVecStr(WS.dest))
		SoloBotCommandGoTo(WS.dest)
		WSW(t, 0.5); break
	case 1:
		local d = SoloFlat(Solo.bot.GetOrigin() - WS.dest).Length()
		if (d > 48 && t < WS.until + 25) return
		SoloTest(d <= 48, "workshop_bot_walk", format("%.0fu from the spot", d))
		WSW(t, 1.0); break
	case 2:
		WS.oh = Solo.human.GetOrigin(); WS.ob = Solo.bot.GetOrigin()
		SoloSwap()
		WSW(t, 2.5); break
	case 3:
		if (WS.oh != null) {
			local dh = (Solo.human.GetOrigin() - WS.ob).Length(), db = (Solo.bot.GetOrigin() - WS.oh).Length()
			SoloTest(dh < 32 && db < 32, "workshop_swap", format("human %.0fu, bot %.0fu off the other's spot", dh, db))
		}
		WSEnd(); break
	}
}
Solo.tickFns.append(WSStep)
