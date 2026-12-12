// Report 62 (Workshop 1498754214): a vertical funnel rises out of the human's floor portal under a 4u player clip
// (TraceLine does not see it). Sent from the beam's top to the human's ledge, the bot planned a way out above the clip,
// hung under it, then hung at a diagonal way out still inside the beam's square hold. Now: the ride learns where the body
// is held back, plans again below it, and gets out onto a floor.
// Run: ./tools/test.ps1 -Name funnel_cap -Map 1498754214 -TimeoutSec 150
::FG <- { stage = 0, until = 0.0, goal = Vector(837.6, 1072.0, 382.0) }
::FGStep <- function(t) {
	if (FG.stage == 100) return
	if (Time() > 140) {
		SoloTest(false, "funnel_cap_watchdog", "stage " + FG.stage + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		FG.stage = 100
		SoloServerCmdDelayed("quit", 0.6)
		return
	}
	if (t < FG.until || (FG.stage == 0 && !SoloSettled())) return
	switch (FG.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		// the human's pair: under the emitter and beside it (the funnel comes up out of the second)
		SoloServerCmd("portal_place 1 0 1344 448 128.1 -90 0 0")
		SoloServerCmd("portal_place 1 1 832 448 128.1 -90 0 0")
		Solo.bot.SetOrigin(Vector(700, 448, 128))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FG.until = t + 2.0
		FG.stage++
		break
	case 1:
		// (the move to the beam's side does not always take on the first tick of the map)
		if ((Solo.bot.GetOrigin() - Vector(700, 448, 128)).Length() > 32) {
			Solo.bot.SetOrigin(Vector(700, 448, 128))
			Solo.bot.SetVelocity(Vector(0, 0, 0))
			FG.until = t + 1.0
			return
		}
		SoloRadialDispatch({ cmd = "funnel_ride", ent = -1, value = 0.0, pos = Vector(832, 500, 300), normal = Vector(0, 1, 0) })
		FG.until = t + 10.0
		FG.stage++
		break
	case 2:
		if (Solo.bot.GetOrigin().z < 400) {
			SoloTest(false, "funnel_cap_setup", "the bot did not ride up: " + SoloVecStr(Solo.bot.GetOrigin()))
			FG.stage = 100
			SoloServerCmdDelayed("quit", 0.6)
			return
		}
		SoloLog("test: bot at " + SoloVecStr(Solo.bot.GetOrigin()) + " - sending it to the human's ledge")
		SoloBotCommandGoTo(FG.goal)
		FG.t0 <- t
		FG.until = t + 0.1
		FG.stage++
		break
	case 3:
		local o = Solo.bot.GetOrigin()
		local down = o.z < 400 && SoloFindFloor(o.x, o.y, o.z + 4, o.z - 8) != null && SoloFunnelHolding(Solo.bot) == null
		if (down || t - FG.t0 > 40.0) {
			SoloTest(down, "funnel_cap_gets_out", SoloVecStr(o) + format(" after %.1fs", t - FG.t0))
			SoloServerCmd("jpeg funnel_cap_end 85")
			FG.stage = 100
			SoloServerCmdDelayed("quit", 0.6)
		}
		break
	}
}
Solo.tickFns.append(FGStep)
