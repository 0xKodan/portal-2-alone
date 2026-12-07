// Do vgui_screens created by script draw at all? Eight copies of the hub's known-good little panel, one per angle,
// unparented, in a row in front of the human at the level start; plus one parented to the human.
::VP <- { stage = 0, until = 0.0 }
::VPStep <- function(t) {
	if (!SoloSettled() || t < VP.until || VP.stage >= 100) return
	switch (VP.stage) {
	case 0:
		SoloServerCmd("ss_force_primary_fullscreen 1")
		local eye = Solo.human.EyePosition(), a = Solo.human.GetAngles()
		local yaw = a.y * PI / 180, fwd = Vector(cos(yaw), sin(yaw), 0), side = Vector(-fwd.y, fwd.x, 0)
		SoloServerCmd(format("cmd1 setang 0 %.2f 0", a.y))
		local angs = [Vector(0, 0, 0), Vector(0, 90, 0), Vector(0, 180, 0), Vector(0, -90, 0), Vector(0, 0, 90), Vector(0, 90, 90), Vector(0, 180, 90), Vector(0, -90, 90)]
		foreach (i, an in angs) {
			local e = Entities.CreateByClassname("vgui_screen")
			e.__KeyValueFromString("targetname", "vp" + i)
			e.__KeyValueFromString("width", "24"); e.__KeyValueFromString("height", "24")
			e.__KeyValueFromString("panelname", "solo_selicon_both")
			e.SetOrigin(eye + fwd * 120 + side * (70 - i * 20) - Vector(0, 0, 12))
			e.SetAngles(an.x, an.y + a.y, an.z)
			e.SetSize(Vector(-40, -40, -40), Vector(40, 40, 40))
			EntFireByHandle(e, "SetActive", "", 0, null, null)
		}
		// the map's own level placard screen: moved in front of the camera, switched to the result screen panel
		local pl = null, e2 = null
		while ((e2 = Entities.FindByClassname(e2, "vgui_screen")) != null) if (e2.GetName().find("vp") != 0) pl = e2
		if (pl != null) {
			SoloLog("VP placard " + pl.GetName() + " parent " + pl.GetMoveParent() + " at " + SoloVecStr(pl.GetOrigin()) + " ang " + SoloVecStr(pl.GetAngles()) + " fwd " + SoloVecStr(pl.GetForwardVector()) + " up " + SoloVecStr(pl.GetUpVector()))
			EntFireByHandle(pl, "ClearParent", "", 0, null, null)
			VP.pl <- pl; VP.eye <- eye; VP.fwd <- fwd; VP.side <- side
		}
		SoloLog("VP eye " + SoloVecStr(eye) + " yaw " + a.y)
		VP.until = t + 2.0; VP.stage++; break
	case 1:
		if ("pl" in VP) {
			VP.pl.SetOrigin(VP.eye + VP.fwd * 140 - VP.side * 40 - Vector(0, 0, 40))
			VP.pl.SetAngles(0, atan2(VP.fwd.y, VP.fwd.x) * 180 / PI + 180, 0)
		}
		VP.until = t + 1.0; VP.stage++; break
	case 2: SoloServerCmd("jpeg vgui_probe 85"); VP.until = t + 0.5; VP.stage++; break
	case 3:
		if ("pl" in VP) { VP.pl.__KeyValueFromString("panelname", "solo_selbadge_yes"); SoloLog("VP placard -> solo_selbadge_yes") }
		VP.until = t + 2.0; VP.stage++; break
	case 4: SoloServerCmd("jpeg vgui_probe_badge 85"); SoloServerCmdDelayed("quit", 0.6); VP.stage = 100; break
	}
}
Solo.tickFns.append(VPStep)
