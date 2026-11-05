// Debug: after an identity swap WITHOUT moving portals, does re-placing a portal in place
// (portal_place <group> <idx> <same transform>) restore its group colour?
::K <- { stage = 0, until = 0.0, helpers = [], p = null }
::KW <- function(t, s) { K.until = t + s; K.stage++ }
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
	case 3: SoloServerCmd("-attack"); SoloServerCmd("ss_force_primary_fullscreen 0"); KW(t, 0.8); break
	case 4: SoloServerCmd("jpeg dbgc_1_shot 70"); KW(t, 0.4); break
	case 5:   // identity swap, no portal moves
		local a = Solo.human, b = Solo.bot, ta = a.GetTeam(), tb = b.GetTeam(), ma = a.GetModelName(), mb = b.GetModelName()
		a.SetTeam(tb); b.SetTeam(ta); a.SetModel(mb); b.SetModel(ma)
		SoloServerCmd("cmd1 change_portalgun_linkage_id 2"); SoloServerCmd("cmd2 change_portalgun_linkage_id 1")
		KW(t, 0.8); break
	case 6: SoloServerCmd("jpeg dbgc_2_swapped 70"); KW(t, 0.4); break
	case 7:
		K.p = Entities.FindByClassname(null, "prop_portal")   // [82] group 1 #0
		local o = K.p.GetOrigin(), an = K.p.GetAngles()
		SoloLog("re-place " + K.p + " at " + SoloVecStr(o) + " ang " + SoloVecStr(an))
		SoloServerCmd(format("portal_place 1 0 %.3f %.3f %.3f %.3f %.3f %.3f", o.x, o.y, o.z, an.x, an.y, an.z))
		KW(t, 0.8); break
	case 8: SoloLog("after re-place " + K.p + " at " + SoloVecStr(K.p.GetOrigin())); SoloServerCmd("jpeg dbgc_3_replaced 70"); KW(t, 0.4); break
	case 9: SoloServerCmd("quit"); K.stage = 100; break
	}
}
Solo.tickFns.append(KStep)
