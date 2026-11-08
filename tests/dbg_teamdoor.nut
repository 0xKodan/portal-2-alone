// mp_coop_teambts control-room doorway (x ~1074): where do traces hit vs where the bot gets stuck (1056 -3122)?
::TD <- { done = false }
::TDStep <- function(t) {
	if (TD.done || !SoloSettled()) return
	TD.done = true
	for (local y = -3200; y <= -2990; y += 10) {
		local row = ""
		foreach (z in [5650, 5690, 5710]) {
			local tr = SoloTrace(Vector(1020, y, z), Vector(1130, y, z), Solo.bot)
			row += format(" z%d:%s", z, tr.hit ? format("%.0f", tr.pos.x) : "-")
		}
		SoloLog("door y " + y + row)
	}
	// walk the bot straight through at y -3122 and at the doorway centre found above, report where it stops
	SoloServerCmd("quit")
}
Solo.tickFns.append(TDStep)
