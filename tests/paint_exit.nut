// Run on either mp_coop_lobby_3 or mp_coop_paint_come_along.
// Ping the partner's hatch while staying clear and verify that the map's own trigger sees the bot.
::PaintExitTest <- { stage = 0, until = 0.0, touched = false }
::PaintExitTestTick <- function(t) {
	local s = PaintExitTest
	if (s.stage == 100) return
	if (t > 150) {
		SoloTest(false, "paint_exit_watchdog", "stage " + s.stage)
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		local lifts = GetMapName() == "mp_coop_lobby_3" ? SoloHubPaintHatches() : SoloPaintExitLifts()
		local own = null, other = null, color = SoloPlayerColor(Solo.bot)
		foreach (l in lifts) {
			if (l.color == color) own = l
			else other = l
		}
		if (own == null || other == null) {
			SoloTest(false, "paint_exit_triggers", "expected one hatch for each color")
			SoloServerCmd("quit"); s.stage = 100; return
		}
		local from = own.entry + SoloNorm(SoloFlat(own.entry - own.floor)) * 48
		local f = SoloFindFloor(from.x, from.y, from.z + 32, from.z - 40)
		Solo.bot.SetOrigin((f != null ? f : own.entry) + Vector(0, 0, 4))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		local output = color == "blue" ? "OnStartTouchBluePlayer" : "OnStartTouchOrangePlayer"
		EntFireByHandle(own.ent, "AddOutput", output + " !self:RunScriptCode:PaintExitTest.touched = true:0:1", 0, null, null)
		s.own <- own
		s.other <- other
		s.stage = 1; s.until = t + 1.5; break
	case 1:
		local p = s.other.floor
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = p, normal = Vector(0, 0, 1) })
		s.deadline <- t + 35.0
		s.stage = 2; s.until = t + 0.5; break
	case 2:
		local inside = SoloInLift(s.own, Solo.bot), stopped = SoloBot.move == null && SoloPath.search == null
		if ((!s.touched || !inside || !stopped) && t < s.deadline) return
		SoloTest(s.touched && inside && stopped, "paint_exit_bot_in_own_trigger",
			"touch " + s.touched + " stopped " + stopped + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg paint_exit 85")
		s.stage = 3; s.until = t + 0.5; break
	case 3:
		SoloServerCmd("quit"); s.stage = 100; break
	}
}
Solo.tickFns.append(PaintExitTestTick)
