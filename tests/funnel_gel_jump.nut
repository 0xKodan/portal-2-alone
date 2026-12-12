// Report 63 (Workshop 1498754214): a level funnel comes out of the human's wall portal 320u over a floor the bot's
// earlier portal spilled repulsion gel onto. One jump on the gel gets a player in; the bot knew only the plain jump, found
// no spot to get in from (the one it tried was on top of the wall behind the portal) and gave up. Now: spots under the beam
// on repulsion gel are asked of the paint and the bot jumps in off the gel.
// Run: ./tools/test.ps1 -Name funnel_gel_jump -Map 1498754214 -TimeoutSec 150
::FJ <- { stage = 0, until = 0.0, start = Vector(200, 1716, 128) }
::FJStep <- function(t) {
	if (FJ.stage == 100) return
	if (Time() > 140) {
		SoloTest(false, "funnel_gel_jump_watchdog", "stage " + FJ.stage + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		FJ.stage = 100
		SoloServerCmdDelayed("quit", 0.6)
		return
	}
	if (t < FJ.until || (FJ.stage == 0 && !SoloSettled())) return
	switch (FJ.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		// the bot's pair: under the gel dropper, and the wall the beam will come out of - the gel pours out onto the floor
		SoloServerCmd("portal_place 2 0 320 448 128.1 -90 0 0")
		SoloServerCmd("portal_place 2 1 64 1664.1 448 0 90 0")
		Solo.bot.SetOrigin(Vector(700, 448, 128))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FJ.until = t + 10.0
		FJ.stage++
		break
	case 1:
		// the human's pair: under the emitter, and over the bot's wall portal (the beam comes out of it, the gel stops)
		SoloServerCmd("portal_place 1 0 1344 448 128.1 -90 0 0")
		SoloServerCmd("portal_place 1 1 64 1664.1 448 0 90 0")
		SoloServerCmd("jpeg funnel_gel_jump_paint 85")
		Solo.bot.SetOrigin(FJ.start)
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FJ.until = t + 2.0
		FJ.stage++
		break
	case 2:
		if ((Solo.bot.GetOrigin() - FJ.start).Length() > 32) {
			Solo.bot.SetOrigin(FJ.start)
			Solo.bot.SetVelocity(Vector(0, 0, 0))
			FJ.until = t + 1.0
			return
		}
		SoloRadialDispatch({ cmd = "funnel_ride", ent = -1, value = 0.0, pos = Vector(64, 1892, 393.5), normal = Vector(0, 0, -1) })
		FJ.t0 <- t
		FJ.until = t + 0.1
		FJ.stage++
		break
	case 3:
		local o = Solo.bot.GetOrigin(), inside = SoloFunnelInside(Solo.bot) != null
		if (inside || t - FJ.t0 > 30.0) {
			SoloTest(inside, "funnel_gel_jump_in", SoloVecStr(o) + format(" after %.1fs", t - FJ.t0))
			SoloServerCmd("jpeg funnel_gel_jump_end 85")
			FJ.stage = 100
			SoloServerCmdDelayed("quit", 0.6)
		}
		break
	}
}
Solo.tickFns.append(FJStep)
