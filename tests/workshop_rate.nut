// PeTI Workshop co-op map end: sets a community map ID, puts both players in their exit tubes so
// callvote() -> RequestMapRating() runs, and verifies RateMapDialog opens (logged by plugin as
// "workshop: RateMapDialog opened"). Uses solo_after (real-time) because GameUI can pause VScript ticks.
::WR <- { stage = 0, until = 0.0 }
::WRStep <- function(t) {
	if (WR.stage >= 100) return
	if (Time() > 90) { SoloTest(false, "workshop_rate_watchdog", "stage " + WR.stage); SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); WR.stage = 100; return }
	if ((WR.stage == 0 && !SoloSettled()) || t < WR.until) return
	switch (WR.stage) {
	case 0:
		SoloServerCmd("volume 0")
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		SoloServerCmd("cm_current_community_map 123456789")
		WR.until = t + 0.5
		WR.stage = 1
		break
	case 1:
		local lifts = SoloExitLifts()
		if (lifts.len() != 2) {
			SoloTest(false, "workshop_rate_lifts", lifts.len() + " exit tubes")
			SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); WR.stage = 100; return
		}
		foreach (l in lifts) {
			local who = SoloPlayerColor(Solo.human) == l.color ? Solo.human : Solo.bot
			who.SetVelocity(Vector(0, 0, 0))
			who.SetOrigin(l.floor + Vector(0, 0, 4))
		}
		SoloServerCmd("cmd1 solo_after 2000 jpeg workshop_rate_open 85")
		SoloServerCmd("cmd1 solo_after 3000 cm_current_community_map \"\"")
		SoloServerCmd("cmd1 solo_after 3200 volume 0.025")
		SoloServerCmd("cmd1 solo_after 3500 quit")
		WR.until = t + 1.0
		WR.stage = 2
		break
	case 2:
		if (!::SoloLevelEnding && t < WR.until + 10.0) return
		SoloTest(::SoloLevelEnding, "workshop_rate_level_over", "badge done " + ::SoloBadgeDone)
		WR.stage = 3
		break
	}
}
Solo.tickFns.append(WRStep)
