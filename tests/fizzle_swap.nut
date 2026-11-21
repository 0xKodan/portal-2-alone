// mp_coop_teambts: the human's portals are fizzled by walking through a fizzler; a character swap afterwards must not
// bring them back (user report: the swap's colour re-fire put the fizzled portals back in place).
::FZ <- { stage = 0, until = 0.0, cl = null, refired = 0 }
::FZW <- function(t, s) { FZ.until = t + s; FZ.stage++ }
if (!("SoloLogOrigFZ" in getroottable())) ::SoloLogOrigFZ <- SoloLog
::SoloLog <- function(m) { if (m.find("re-fired") == 0) FZ.refired++; SoloLogOrigFZ(m) }
::FZOpen <- function(group) { local n = 0; foreach (p, k in SoloPortal.info) if (k.open && k.group == group) n++; return n }
::FZStep <- function(t) {
	if ((FZ.stage == 0 && !SoloSettled()) || t < FZ.until || FZ.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "fizzle_swap_watchdog", "stage " + FZ.stage); SoloServerCmd("quit"); FZ.stage = 100; return }
	switch (FZ.stage) {
	case 0:   // a thin fizzler with floor on both sides
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		local e = null
		while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
			local mins = e.GetOrigin() + e.GetBoundingMins(), maxs = e.GetOrigin() + e.GetBoundingMaxs(), ext = maxs - mins
			if (ext.x > 48 && ext.y > 48) continue
			local c = (mins + maxs) * 0.5, thinX = ext.x < ext.y
			local side = thinX ? Vector(64, 0, 0) : Vector(0, 64, 0)
			local fa = SoloFindFloor(c.x - side.x, c.y - side.y, c.z + 40, mins.z - 64), fb = SoloFindFloor(c.x + side.x, c.y + side.y, c.z + 40, mins.z - 64)
			if (fa == null || fb == null) continue
			FZ.cl = { a = fa, b = fb, mid = SoloFindFloor(c.x, c.y, c.z + 40, mins.z - 64) }
			break
		}
		if (FZ.cl == null) { SoloTest(false, "fizzle_swap_setup", "no fizzler"); SoloServerCmd("quit"); FZ.stage = 100; return }
		SoloLog("FZ fizzler sides " + SoloVecStr(FZ.cl.a) + " " + SoloVecStr(FZ.cl.b))
		Solo.human.SetOrigin(FZ.cl.a + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(FZ.cl.b + Vector(0, 0, 2) + (FZ.cl.b - FZ.cl.a) * 0.6); Solo.bot.SetVelocity(Vector(0, 0, 0))
		FZW(t, 1.0); break
	case 1:   // the human's two portals (portal_place) on the floor behind it
		local away = SoloNorm(SoloFlat(FZ.cl.a - FZ.cl.b))
		SoloTestPortal(Solo.human, 0, FZ.cl.a + away * 90, Vector(0, 0, 1))
		SoloTestPortal(Solo.human, 1, FZ.cl.a + away * 90 + Vector(-away.y, away.x, 0) * 110, Vector(0, 0, 1))
		FZW(t, 1.0); break
	case 2:   // walk through the fizzler
		SoloTest(FZOpen(SoloLinkageOf(Solo.human)) >= 1, "fizzle_swap_portals_placed", "open " + FZOpen(SoloLinkageOf(Solo.human)))
		Solo.human.SetOrigin(FZ.cl.mid + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		FZW(t, 0.6); break
	case 3:
		Solo.human.SetOrigin(FZ.cl.b + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		FZW(t, 1.0); break
	case 4:
		SoloTest(FZOpen(1) + FZOpen(2) == 0, "fizzle_swap_closed_after_fizzler", "open g1 " + FZOpen(1) + " g2 " + FZOpen(2))
		FZ.refired = 0
		SoloSwap()
		FZW(t, 2.5); break
	case 5:
		SoloTest(FZ.refired == 0 && FZOpen(1) + FZOpen(2) == 0, "fizzle_swap_not_restored", "re-fired " + FZ.refired + " open g1 " + FZOpen(1) + " g2 " + FZOpen(2))
		SoloServerCmdDelayed("quit", 0.3); FZ.stage = 100; break
	}
}
Solo.tickFns.append(FZStep)
