// On-screen text (game_text) + ping marker

// SoloHud: the bot's status lines - log only, never drawn on screen (the console and the report show them)
// SoloNotice: a line the player must see (why a swap did not happen): always shown, in the player's language, as the
// game's own instructor notice (the info icon in the middle of the screen, like its tutorial hints).
::SoloHud <- function(msg, hold) {
	SoloLog("hud: " + msg)
}
::SoloNotice <- function(msg, hold) {
	local e = Entities.FindByName(null, "solo_notice")
	if (e == null) {
		e = Entities.CreateByClassname("env_instructor_hint")
		e.__KeyValueFromString("targetname", "solo_notice")
		e.__KeyValueFromString("hint_color", "255 255 255")
		e.__KeyValueFromString("hint_static", "1")
		e.__KeyValueFromString("hint_local_player_only", "1")
		e.__KeyValueFromString("hint_allow_nodraw_target", "1")
	}
	// the info icon: icon_tip, as the game's own "Look up" hint (sp_a1_intro1); set every time, so a notice made before
	// a script reload takes it too
	e.__KeyValueFromString("hint_icon_onscreen", "icon_tip")
	e.__KeyValueFromString("hint_icon_offscreen", "icon_tip")
	// (whole seconds: the instructor's timeout; the same notice again starts over)
	local secs = hold.tointeger()
	if (secs < hold) secs++
	e.__KeyValueFromString("hint_timeout", (secs < 2 ? 2 : secs).tostring())
	e.__KeyValueFromString("hint_caption", msg)
	e.__KeyValueFromString("hint_activator_caption", msg)
	EntFireByHandle(e, "EndHint", "", 0, Solo.human, Solo.human)
	EntFireByHandle(e, "ShowHint", "", 0.05, Solo.human, Solo.human)
	SoloLog("notice: " + msg)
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

// On-screen hints in the game's own style (instructor hint with the key icon, like "Z 핑 도구 사용")
::SoloHint <- function(name, caption, binding) {
	local e = Entities.FindByName(null, name)
	if (e == null) {
		e = Entities.CreateByClassname("env_instructor_hint")
		e.__KeyValueFromString("targetname", name)
		e.__KeyValueFromString("hint_icon_offscreen", "icon_tip")
		e.__KeyValueFromString("hint_color", "255 255 255")
		e.__KeyValueFromString("hint_static", "1")
		e.__KeyValueFromString("hint_timeout", "0")
		e.__KeyValueFromString("hint_local_player_only", "1")
		e.__KeyValueFromString("hint_allow_nodraw_target", "1")
	}
	// caption: a string or [Korean, English] (picked by the game language, solo/chat.nut SoloL)
	if (typeof caption == "array") caption = SoloL(caption[0], caption[1])
	// caption and key every time: a hint made before a script reload keeps showing its old text otherwise
	e.__KeyValueFromString("hint_caption", caption)
	e.__KeyValueFromString("hint_activator_caption", caption)
	e.__KeyValueFromString("hint_binding", binding != null ? binding : "")
	e.__KeyValueFromString("hint_icon_onscreen", binding != null ? "use_binding" : "icon_tip")
	EntFireByHandle(e, "ShowHint", "", 0, Solo.human, Solo.human)
}
::SoloHintEnd <- function(name) {
	local e = Entities.FindByName(null, name)
	if (e != null) EntFireByHandle(e, "EndHint", "", 0, Solo.human, Solo.human)
}
