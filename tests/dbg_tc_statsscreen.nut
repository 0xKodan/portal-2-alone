::SOLO_DBG_PART <- "statsscreen"
// mp_coop_teambts crashed when the result sign was made there. Which part? SOLO_DBG_PART: "screen" (ent_create
// vgui_screen with a plain panel), "statsscreen" (with the result panel), "prop" (prop_portal_stats_display).
::DC <- { stage = 0, until = 0.0 }
::DCStep <- function(t) {
	if (!SoloSettled() || t < DC.until || DC.stage >= 100) return
	switch (DC.stage) {
	case 0:
		SoloServerCmd("cmd1 god")
		local part = ::SOLO_DBG_PART
		SoloLog("DC part " + part)
		if (part == "prop") {
			local p = Entities.CreateByClassname("prop_portal_stats_display")
			p.SetOrigin(Solo.human.GetOrigin() + Vector(0, 0, 300))
			p.__KeyValueFromString("rendermode", "10")
		} else {
			local panel = part == "screen" ? "solo_selicon_both" : "solo_stats_live_0"
			SoloServerCmd("cmd1 ent_create vgui_screen targetname dc_vs panelname " + panel + " width 40 height 40")
		}
		DC.until = t + 3.0; DC.stage++; break
	case 1:
		local e = Entities.FindByName(null, "dc_vs")
		SoloLog("DC alive, screen " + e + (e ? " at " + SoloVecStr(e.GetOrigin()) : ""))
		SoloTest(true, "dc_alive_" + ::SOLO_DBG_PART, "")
		SoloServerCmd("jpeg dc_" + ::SOLO_DBG_PART + " 80"); SoloServerCmdDelayed("quit", 0.6); DC.stage = 100; break
	}
}
Solo.tickFns.append(DCStep)
