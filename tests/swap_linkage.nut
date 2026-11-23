// mp_coop_tbeam_polarity3: which portal group the bot's real gun fires into, before and after character swaps (user
// report: after a swap the bot crossing a fizzler fizzled the human's newly shot portals - is the bot's gun still on the
// human's linkage?). The group of each new portal shows in the log ("portal ... = group N (our shot)").
::SL <- { stage = 0, until = 0.0, spot = null, target = Vector(256, 255.7, -184), shots = [] }
::SLW <- function(t, s) { SL.until = t + s; SL.stage++ }
if (!("SoloLogOrigSL" in getroottable())) ::SoloLogOrigSL <- SoloLog
::SoloLog <- function(m) { if (m.find("(our shot)") != null && m.find("SL ") != 0) SL.shots.append(m); SoloLogOrigSL(m) }
::SLFire <- function(idx) {
	Solo.bot.SetOrigin(SL.spot); Solo.bot.SetVelocity(Vector(0, 0, 0))
	Solo.human.SetOrigin(SL.spot + Vector(0, 0, 400)); Solo.human.SetVelocity(Vector(0, 0, 0))   // (a swap put it on the bot's spot)
	SoloBotFire(idx, { pos = SL.target, normal = Vector(0, 0, 1), dir = Vector(0, 0, -1), isFloor = true, isWall = false })
}
::SLStep <- function(t) {
	if (SL.stage < 100 && Time() > 150) { SoloTest(false, "swap_linkage_watchdog", "stage " + SL.stage); SoloServerCmd("quit"); SL.stage = 100; return }
	if ((SL.stage == 0 && !SoloSettled()) || t < SL.until || SL.stage >= 100) return
	switch (SL.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		foreach (r in [96.0, 140.0, 200.0, 260.0, 340.0, 420.0]) foreach (d in SOLO_DIRS) {
			if (SL.spot != null) break
			local c = SL.target + d * r, f = SoloFindFloor(c.x, c.y, SL.target.z + 400, SL.target.z - 32)
			if (f != null && !SoloTrace(f + Vector(0, 0, 64), SL.target + Vector(0, 0, 2), Solo.bot).hit) SL.spot = f
		}
		SoloLog("SL bot spot " + SL.spot + " human team " + Solo.human.GetTeam() + " bot team " + Solo.bot.GetTeam())
		if (SL.spot == null) { SoloTest(false, "swap_linkage_setup", "no spot"); SoloServerCmd("quit"); SL.stage = 100; return }
		SLW(t, 0.5); break
	case 1: SLFire(0); SLW(t, 1.5); break
	case 2:
		SoloLog("SL before swap: " + (SL.shots.len() > 0 ? SL.shots[SL.shots.len() - 1] : "no shot"))
		SoloSwap(); SLW(t, 3.0); break
	case 3: SLFire(0); SLW(t, 1.5); break
	case 4:
		SoloLog("SL after swap 1 (bot team " + Solo.bot.GetTeam() + ", expects group " + SoloLinkageOf(Solo.bot) + "): " + (SL.shots.len() > 1 ? SL.shots[SL.shots.len() - 1] : "no shot"))
		SoloSwap(); SLW(t, 3.0); break
	case 5: SLFire(1); SLW(t, 1.5); break
	case 6:
		SoloLog("SL after swap 2 (bot team " + Solo.bot.GetTeam() + ", expects group " + SoloLinkageOf(Solo.bot) + "): " + (SL.shots.len() > 2 ? SL.shots[SL.shots.len() - 1] : "no shot"))
		SoloSwap(); SLW(t, 3.0); break
	case 7: SLFire(1); SLW(t, 1.5); break
	case 8:
		SoloLog("SL after swap 3 (bot team " + Solo.bot.GetTeam() + ", expects group " + SoloLinkageOf(Solo.bot) + "): " + (SL.shots.len() > 3 ? SL.shots[SL.shots.len() - 1] : "no shot"))
		SoloServerCmd("quit"); SL.stage = 100; break
	}
}
Solo.tickFns.append(SLStep)
