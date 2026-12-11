// Ping record lines (radial.nut SoloHintRec): a look ping at a floor button (by its entity index, then by point only).
::HR <- { stage = 0, until = 0.0 }
::HRStep <- function(t) {
	if (!Solo.ready || t < HR.until) return
	if (HR.stage < 100 && Time() > 120) { SoloTest(false, "hintrec_watchdog", ""); SoloServerCmd("quit"); HR.stage = 100; return }
	if (HR.stage == 0) {
		if (!SoloSettled()) return
		local b = Entities.FindByClassname(null, "prop_floor_button"), o = b.GetOrigin()
		SoloOnRadial(1, format("signify look %d 0.00 %.1f %.1f %.1f 0 0 1", SoloEntIndex(b), o.x, o.y, o.z + 4))
		SoloOnRadial(1, format("signify look -1 0.00 %.1f %.1f %.1f 0 0 1", o.x + 20, o.y, o.z))
		SoloTest(::SoloHintRecN == 2, "hintrec_two_pings", "n " + ::SoloHintRecN)
		HR.stage = 1; HR.until = t + 1.0; return
	}
	if (HR.stage == 1) { SoloServerCmd("quit"); HR.stage = 100 }
}
Solo.tickFns.append(HRStep)
