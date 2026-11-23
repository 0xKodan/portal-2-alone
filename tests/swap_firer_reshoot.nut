// After a swap, the new owner shooting a portal entity the other character made: its firer must become the shooter
// (the game keeps the maker otherwise - those portals then fizzled with the bot and outlined in the bot's colour).
// mp_coop_tbeam_polarity3: the bot (P-body) shoots group 2 #0, swap, the bot now Atlas; the human (P-body) re-shoots
// group 2 #0 with its real gun - the plugin must report the firer changed to the human.
::SR <- { stage = 0, until = 0.0, spot = Vector(352, 200, -192), target = Vector(256, 255.7, -184), changed = false }
::SRW <- function(t, s) { SR.until = t + s; SR.stage++ }
::SRStep <- function(t) {
	if (SR.stage < 100 && Time() > 120) { SoloTest(false, "swap_firer_reshoot_watchdog", "stage " + SR.stage); SoloServerCmd("quit"); SR.stage = 100; return }
	if ((SR.stage == 0 && !SoloSettled()) || t < SR.until || SR.stage >= 100) return
	switch (SR.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		Solo.bot.SetOrigin(SR.spot + Vector(0, 0, 1)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(SR.spot + Vector(0, 0, 300)); Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloBotFire(0, { pos = SR.target, normal = Vector(0, 0, 1), dir = Vector(0, 0, -1), isFloor = true, isWall = false })
		SRW(t, 2.0); break
	case 1: SoloSwap(); SRW(t, 3.0); break
	case 2:   // the human (now P-body) at the spot, its real gun fires portal 1 at the target
		Solo.human.SetOrigin(SR.spot + Vector(0, 0, 1)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(SR.spot + Vector(0, 0, 300)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(SR.target - (SR.spot + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		SRW(t, 0.5); break
	case 3:
		local g = SoloGunOf(Solo.human)
		SoloPortalExpect(Solo.human, 0)
		EntFireByHandle(g, "FirePortal1", "", 0, null, null)
		SRW(t, 2.0); break
	case 4: SoloServerCmd("quit"); SR.stage = 100; break
	}
}
Solo.tickFns.append(SRStep)
