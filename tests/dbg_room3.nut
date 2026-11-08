// mp_coop_start portal-ping room: can the orange bot put a portal on the blue room's pinged wall (x -9800)?
::R <- { stage = 0, until = 0.0, tgt = Vector(-9800, -421, 187) }
::RW <- function(t, s) { R.until = t + s; R.stage++ }
::RNear <- function(p) {
	local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) if ((e.GetOrigin() - p).Length() < 96) return e
	return null
}
::RStep <- function(t) {
	if (!SoloSettled() || t < R.until) return
	switch (R.stage) {
	case 0:
		local bf = SoloFindFloor(-10100, -368, 200, 0), hf = SoloFindFloor(-9900, -420, 200, 0)
		SoloLog("room3 bot floor " + (bf ? SoloVecStr(bf) : "-") + " human floor " + (hf ? SoloVecStr(hf) : "-"))
		if (SoloPlayerColor(Solo.bot) != "orange") SoloSwap()
		Solo.bot.SetOrigin((bf ? bf : Vector(-10100, -368, 140)) + Vector(0, 0, 4)); Solo.human.SetOrigin((hf ? hf : Vector(-9900, -420, 140)) + Vector(0, 0, 4))
		Solo.bot.SetVelocity(Vector(0, 0, 0)); Solo.human.SetVelocity(Vector(0, 0, 0))
		if (SoloGunOf(Solo.bot) == null) SoloServerCmd("cmd2 give weapon_portalgun")
		if (SoloGunOf(Solo.human) == null) SoloServerCmd("cmd1 give weapon_portalgun")
		RW(t, 1.5); break
	case 1:
		foreach (p in [Solo.human, Solo.bot]) { local g = SoloGunOf(p); if (g) { g.__KeyValueFromString("CanFirePortal1", "1"); g.__KeyValueFromString("CanFirePortal2", "1") } }
		SoloServerCmd("cmd1 change_portalgun_linkage_id " + SoloLinkageOf(Solo.human))
		SoloServerCmd("cmd2 change_portalgun_linkage_id " + SoloLinkageOf(Solo.bot))
		SoloPortalsScan()
		RW(t, 0.5); break
	case 2:
		local eye = Solo.bot.EyePosition()
		local tr = SoloTrace(eye, R.tgt, Solo.bot)
		SoloLog("room3 world trace bot eye " + SoloVecStr(eye) + " -> target: hit " + tr.hit + " at " + SoloVecStr(tr.pos) + " frac " + tr.frac)
		local e = null
		while ((e = Entities.FindInSphere(e, (eye + R.tgt) * 0.5, 200)) != null) {
			local c = e.GetClassname()
			if (c.find("func_") == 0 || c.find("trigger") == 0 || c.find("prop_") == 0) SoloLog("  between: " + c + " '" + e.GetName() + "' " + SoloVecStr(e.GetOrigin()) + " model " + e.GetModelName())
		}
		local a = SoloVecAng(Solo.human.EyePosition() - Vector(0, 0, 0))
		local la = SoloVecAng(Vector(-10000, -400, 150) - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", la[0], la[1]))
		SoloBotFire(0, { pos = R.tgt, normal = Vector(-1, 0, 0), dir = SoloNorm(R.tgt - Solo.human.EyePosition()), isFloor = false, isWall = true })
		RW(t, 2.5); break
	case 3:
		SoloTest(RNear(R.tgt) != null, "room3_legit_bot_portal_on_blue_wall", "" + RNear(R.tgt))
		SoloServerCmd("screenshot")
		Solo.assist = true
		local hd = SoloNorm(R.tgt - Solo.human.EyePosition()), ha = SoloVecAng(R.tgt - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", ha[0], ha[1]))
		RW(t, 0.5); break
	case 4:
		SoloBotFire(1, { pos = R.tgt + Vector(0, 80, 0), normal = Vector(-1, 0, 0), dir = SoloNorm(R.tgt - Solo.human.EyePosition()), isFloor = false, isWall = true })
		RW(t, 2.5); break
	case 5:
		SoloTest(RNear(R.tgt + Vector(0, 80, 0)) != null, "room3_assist_bot_portal_on_blue_wall", "" + RNear(R.tgt + Vector(0, 80, 0)))
		SoloServerCmd("screenshot")
		RW(t, 1.0); break
	case 6: SoloServerCmd("quit"); R.stage = 9; break
	}
}
Solo.tickFns.append(RStep)
