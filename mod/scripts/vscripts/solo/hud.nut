// On-screen text (game_text) + ping marker

// Off for recording: ::SOLO_HUD_OFF <- true in the local solo/options.nut (kept by deploy), or live with
//   script SoloCmd_Hud(0)  /  script SoloCmd_Hud(1)
::SoloHudOff <- ("SOLO_HUD_OFF" in getroottable()) && ::SOLO_HUD_OFF
::SoloCmd_Hud <- function(on) { ::SoloHudOff = !on; SoloLog("hud " + (on ? "on" : "off")) }

::SoloHud <- function(msg, hold) {
	if (::SoloHudOff) { SoloLog("hud (off): " + msg); return }
	local e = Entities.FindByName(null, "solo_hud")
	if (e == null) {
		e = Entities.CreateByClassname("game_text")
		e.__KeyValueFromString("targetname", "solo_hud")
		e.__KeyValueFromString("x", "-1")
		e.__KeyValueFromString("y", "0.82")
		e.__KeyValueFromString("channel", "3")
		e.__KeyValueFromString("color", "255 210 120")
		e.__KeyValueFromString("color2", "255 255 255")
		e.__KeyValueFromString("effect", "0")
		e.__KeyValueFromString("fadein", "0.05")
		e.__KeyValueFromString("fadeout", "0.3")
		e.__KeyValueFromString("spawnflags", "1")   // all players
	}
	e.__KeyValueFromString("message", msg)
	e.__KeyValueFromString("holdtime", hold.tostring())
	EntFireByHandle(e, "Display", "", 0, null, null)
	SoloLog("hud: " + msg)
}

// Short-lived marker at a ping location (reuses the stock co-op ping particle if present)
::SoloMarker <- function(pos) {
	local e = Entities.FindByName(null, "solo_marker")
	if (e == null) {
		e = Entities.CreateByClassname("env_sprite")
		e.__KeyValueFromString("targetname", "solo_marker")
		e.__KeyValueFromString("model", "sprites/glow01.spr")
		e.__KeyValueFromString("rendermode", "9")
		e.__KeyValueFromString("rendercolor", "255 170 40")
		e.__KeyValueFromString("scale", "0.25")
		e.__KeyValueFromString("GlowProxySize", "4")
	}
	e.SetOrigin(pos)
	EntFireByHandle(e, "ShowSprite", "", 0, null, null)
	EntFireByHandle(e, "HideSprite", "", 1.5, null, null)
}
