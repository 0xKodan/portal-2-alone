// The end of a Workshop co-op map in solo play: both bodies are put in their exit tubes; the mod sees the level end
// (none swapped), and the test then watches what the game does next for a while (a map change,
// the stats screen, nothing) - the log shows it. A second map, if one loads, ends the test.
// Map-agnostic: run with -Map <bsp name>, e.g. -Map 1498751877.
::WE <- { stage = 0, until = 0.0, endT = 0.0 }
::WEW <- function(t, s) { WE.until = t + s; WE.stage++ }
::WEEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.3); WE.stage = 100 }
::WEStep <- function(t) {
	if (WE.stage >= 100) return
	if (Time() > 170) { SoloTest(false, "workshop_end_watchdog", "stage " + WE.stage); WEEnd(); return }
	if (("WEFirstMap" in getroottable()) && ::WEFirstMap != GetMapName()) {
		SoloTest(true, "workshop_end_next_map", ::WEFirstMap + " -> " + GetMapName())
		WEEnd(); return
	}
	if ((WE.stage == 0 && !SoloSettled()) || t < WE.until) return
	switch (WE.stage) {
	case 0:
		if ("WEFirstMap" in getroottable()) { SoloLog("WE the same map loaded again: " + GetMapName()) }
		::WEFirstMap <- GetMapName()
		SoloServerCmd("volume 0")
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		local lifts = SoloExitLifts()
		if (lifts.len() != 2) { SoloTest(false, "workshop_end_lifts", lifts.len() + " exit tubes"); WEEnd(); return }
		foreach (l in lifts) {
			local who = SoloPlayerColor(Solo.human) == l.color ? Solo.human : Solo.bot
			SoloLog("WE " + (who == Solo.human ? "human" : "bot") + " -> " + l.color + " tube " + SoloVecStr(l.floor))
			who.SetVelocity(Vector(0, 0, 0))
			who.SetOrigin(l.floor + Vector(0, 0, 4))
		}
		WEW(t, 1.0); break
	case 1:
		// the tube triggers go once both are in: the mod's level end
		if (!::SoloLevelEnding && t < WE.until + 15) return
		SoloTest(::SoloLevelEnding, "workshop_end_level_over", "badge done " + ::SoloBadgeDone + ", swaps " + ::SoloSwapCount)
		SoloServerCmd("jpeg workshop_end_over 85")
		WE.endT = t
		WEW(t, 1.0); break
	case 2:
		// watch: every 5 s a line and a picture, 60 s in all
		local since = t - WE.endT
		SoloLog(format("WE %.0fs after the end: map %s, human %s", since, GetMapName(), SoloVecStr(Solo.human.GetOrigin())))
		SoloServerCmd(format("jpeg workshop_end_%02d 85", since.tointeger()))
		if (since < 60) { WE.until = t + 5.0; return }
		SoloTest(true, "workshop_end_watched", "no map change in 60 s")
		WEEnd(); break
	}
}
Solo.tickFns.append(WEStep)
