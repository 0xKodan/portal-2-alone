// Replay the reported floor position below the redirected beam in mp_coop_tbeam_end.
::FH <- { stage = 0, until = 0.0 }
::FHStep <- function(t) {
	if (FH.stage == 100) return
	if (Time() > 100) {
		SoloTest(false, "funnel_horizontal_entry_watchdog", "stage " + FH.stage)
		FH.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < FH.until || (FH.stage == 0 && !SoloSettled())) return
	if (FH.stage == 0) {
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 2 0 1152 1408 894 90 0 0")
		SoloServerCmd("portal_place 2 1 768 1024 768 0 270 0")
		Solo.human.SetOrigin(Vector(667.7, 778.1, 640))
		Solo.bot.SetOrigin(Vector(776.8, 954.9, 640))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FH.until = t + 2.0
		FH.stage = 1
		return
	}
	if (FH.stage == 1) {
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = Vector(725.90, 843.31, 732.60), normal = Vector(-0.77, 0, -0.64) })
		FH.deadline <- t + 3.0
		FH.stage = 2
		return
	}
	local inf = SoloFunnelInside(Solo.bot)
	local entered = inf != null && (inf.seg.s - Vector(768, 1024, 768)).Length() < 8
	if (!entered && t < FH.deadline) return
	SoloTest(entered, "funnel_horizontal_entry_from_below", SoloVecStr(Solo.bot.GetOrigin()))
	SoloServerCmdDelayed("quit", 0.6)
	FH.stage = 100
}
Solo.tickFns.append(FHStep)
