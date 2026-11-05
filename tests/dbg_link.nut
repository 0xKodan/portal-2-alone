// Debug: after change_portalgun_linkage_id swap, which prop_portal entity does "portal_place <group> <idx>" move?
::K <- { stage = 0, until = 0.0, helpers = [] }
::KW <- function(t, s) { K.until = t + s; K.stage++ }
::KDump <- function(tag) {
	local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		SoloLog(tag + " " + e + " org=" + SoloVecStr(e.GetOrigin()) + (e in SoloPortal.info ? " group=" + SoloPortal.info[e].group + " #" + SoloPortal.info[e].idx + " open=" + SoloPortal.info[e].open : " untracked"))
}
::KStep <- function(t) {
	if (!SoloSettled() || t < K.until) return
	switch (K.stage) {
	case 0:
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) K.helpers.append(h.GetOrigin())
		Solo.human.SetOrigin(Vector(-10241, -705, 0)); Solo.bot.SetOrigin(Vector(-10120, -705, 0))
		KW(t, 0.5); break
	case 1: local a = SoloVecAng(K.helpers[1] - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])); KW(t, 0.3); break
	case 2: SoloServerCmd("+attack"); KW(t, 0.1); break
	case 3: SoloServerCmd("-attack"); KW(t, 0.8); break
	case 4: KDump("A(after human shot)"); SoloServerCmd("cmd1 change_portalgun_linkage_id 2"); SoloServerCmd("cmd2 change_portalgun_linkage_id 1"); KW(t, 0.5); break
	case 5: KDump("B(after linkage swap)"); local h = K.helpers[0]; SoloServerCmd(format("portal_place 1 0 %.1f %.1f %.1f 0 270 0", h.x - 40, h.y, h.z)); KW(t, 0.6); break
	case 6: KDump("C(after portal_place 1 0 @helper0)"); local h = K.helpers[0]; SoloServerCmd(format("portal_place 2 0 %.1f %.1f %.1f 0 270 0", h.x - 40, h.y, h.z)); KW(t, 0.6); break
	case 7: KDump("D(after portal_place 2 0 @helper0)"); SoloServerCmd("ss_force_primary_fullscreen 0"); KW(t, 0.6); break
	case 8: SoloServerCmd("jpeg dbg_link 70"); KW(t, 0.4); break
	case 9: SoloServerCmd("quit"); K.stage = 100; break
	}
}
Solo.tickFns.append(KStep)
