// Solo co-op mod - entry point (included from mapspawn.nut once the first player is in and IsLocalSplitScreen() says
// this is solo play, on co-op maps - the official ones and Workshop ones alike - server VM only)
//
// Model: the human always plays the slot-1 player entity (fullscreen, native input).
// The slot-2 player entity is the bot. "Switching character" swaps identities between the two
// entities (see swap.nut), so the human never changes entity.

::Solo <- {
	tickFns = []
	ready = false        // both players spawned and out of their drop-in tubes
	human = null         // slot-1 player entity
	bot = null           // slot-2 player entity
	freeSince = 0.0
	settledOnce = false
	firstSeen = 0.0
	seenParented = false
	lastTick = 0.0
}

::SoloLog <- function(msg) { printl("[SOLO] " + msg) }
::SoloTest <- function(ok, name, detail) {
	printl("[SOLO-TEST] " + (ok ? "PASS " : "FAIL ") + name + " :: " + detail)
}
::SoloVecStr <- function(v) { return format("(%.1f %.1f %.1f)", v.x, v.y, v.z) }
// Tests: put `player`'s portal idx (0/1) straight onto a surface point with the cheat command portal_place
// (portal_place <linkage group> <0|1> x y z pitch yaw roll; group = the player's current set, 1 Atlas / 2 P-body),
// no walking or aiming. Announced as that player's shot so the mod's portal tracking records it the same way.
::SoloTestPortal <- function(player, idx, pos, normal) {
	local n = SoloNorm(normal), a = SoloVecAng(n), p = pos + n * 0.5
	SoloPortalExpect(player, idx)
	SoloServerCmd(format("portal_place %d %d %.1f %.1f %.1f %.2f %.2f 0", SoloLinkageOf(player), idx, p.x, p.y, p.z, a[0], a[1]))
}

// Console command channel. SendToConsole is blocked in this build (FCVAR_SERVER_CAN_EXECUTE),
// point_servercommand works (incl. cmd1/cmd2 prefixes for per-player commands like setang).
// The cheat commands the mod needs (each checks sv_cheats itself) go through the plugin's "solo_do <key>": it runs
// them with sv_cheats off, so the game's achievements stay open and the player still can't noclip
// (plugin ModCmdRun; the key comes at map start as ::SoloCmdKey).
::SOLO_CHEAT_CMDS <- ["setang", "portal_place", "change_portalgun_linkage_id", "give"]
::SoloCheatWrap <- function(cmd) {
	if (!("SoloCmdKey" in getroottable()) || cmd.len() < 6) return cmd
	local slot = cmd.slice(0, 5)
	if (slot != "cmd1 " && slot != "cmd2 ") return cmd
	local rest = cmd.slice(5)
	foreach (c in SOLO_CHEAT_CMDS)
		if (rest.len() > c.len() && rest.slice(0, c.len() + 1) == c + " ") return slot + "solo_do " + ::SoloCmdKey + " " + rest
	return cmd
}
::SoloServerCmdDelayed <- function(cmd, delay) {
	cmd = SoloCheatWrap(cmd)
	local e = Entities.FindByName(null, "solo_servercmd")
	if (e == null) {
		e = Entities.CreateByClassname("point_servercommand")
		e.__KeyValueFromString("targetname", "solo_servercmd")
	}
	EntFireByHandle(e, "Command", cmd, delay, null, null)
}
::SoloServerCmd <- function(cmd) { SoloServerCmdDelayed(cmd, 0) }

::SoloPlayers <- function() {
	local out = []
	local p = null
	while ((p = Entities.FindByClassname(p, "player")) != null) out.append(p)
	return out
}

::Solo_Tick <- function() {
	local t = Time()
	if (!Solo.ready) SoloCheckReady(t)
	SoloTrackFree(t)
	foreach (fn in Solo.tickFns) {
		try { fn(t) } catch (e) { SoloLog("tick error: " + e) }
	}
	Solo.lastTick = t
}

// Ready as soon as both players exist. While a body is parented (drop-in tube, elevator, scripted
// sequence) actions that move it are deferred - see SoloBodiesFree().
::SoloCheckReady <- function(t) {
	local ps = SoloPlayers()
	if (ps.len() < 2) return
	if (Solo.firstSeen == 0.0) { Solo.firstSeen = t; return }   // give the second player one tick to finish spawning
	Solo.human = ps[0]; Solo.bot = ps[1]
	Solo.ready = true
	SoloOnReady()
}

// Both bodies free right now (not parented to a tube, elevator, etc.)
::SoloBodiesFree <- function() {
	return Solo.ready && Solo.human.GetMoveParent() == null && Solo.bot.GetMoveParent() == null
}

// At map start: both bodies free for 1.5 s in a row. The players are free for a moment and only then get put into
// their drop-in tubes; moving/teleporting them in that window breaks the drop-in sequence. Anything that moves a body
// waits for this. Once that has been true, only the bot counts (free, standing): the human jumping, falling or riding
// a bridge must not hold the bot's orders back.
// Map hook: function() -> true while the map is carrying the bot somewhere on its own (mp_coop_lobby_3: the tube
// ride rooms between the hub and the Peer Review room) - a move waits until it is put down
::SoloMapRiding <- null
::SoloSettled <- function() {
	if (!Solo.ready) return false
	if (::SoloMapRiding != null && ::SoloMapRiding()) return false
	// bouncing on repulsion gel: at the top of a bounce the vertical speed is ~0 and SoloOnGround says "standing", so a
	// move planned from there started high in the air (a drop it could never step off) - wait until it has come to rest
	if (("SoloBotGelDuck" in getroottable()) && SoloBotGelDuck.on) return false
	if (Solo.settledOnce) return Solo.bot.GetMoveParent() == null && (SoloOnGround(Solo.bot) || SoloFunnelInside(Solo.bot) != null)
	return SoloBodiesFree() && Solo.freeSince > 0.0 && Time() - Solo.freeSince > 1.5
}
::SoloTrackFree <- function(t) {
	if (!Solo.ready || Solo.settledOnce) return
	// free AND standing (falling down the drop-in tube is "free" but not settled)
	if (SoloBodiesFree() && SoloOnGround(Solo.human) && SoloOnGround(Solo.bot)) { if (Solo.freeSince == 0.0) Solo.freeSince = t }
	else Solo.freeSince = 0.0
	if (Solo.freeSince > 0.0 && t - Solo.freeSince > 1.5) { Solo.settledOnce = true; SoloLog("settled (from now on only the bot must be standing)") }
}

::SoloOnReady <- function() {
	::SoloReadyT <- Time()
	SoloLog("ready: human=" + Solo.human + " (" + Solo.human.GetName() + ") bot=" + Solo.bot + " (" + Solo.bot.GetName() + ")")
	SoloEyesInit()
	SoloPortalsInit()
	// hook the doors' open/close outputs right away: a door a player opens before the first path search would
	// otherwise be taken for closed (doors are assumed closed when first seen)
	SoloDoorsScan()
	// the key commands (aliases); the default keys only once (the plugin), after that the player's own (config.cfg)
	SoloServerCmd("exec solo_binds")
	SoloServerCmd("cmd1 solo_binds_check")
	SoloHud("솔로 협동 준비 완료  [B]정지 [N]행동 쌓기 [H]스왑", 4.0)
}

// The plugin guards the chosen view during player resets. Keep recovery for builds where
// the plugin cannot patch the client. Ordinary scripted tests use both views.
::SoloFullscreen <- !("SOLO_TEST" in getroottable())
::SoloFullscreenT <- 0.0
::SoloFullscreenTick <- function(t) {
	if (!::SoloFullscreen || t < ::SoloFullscreenT) return
	::SoloFullscreenT = t + 1.0
	SoloServerCmd("ss_force_primary_fullscreen 1")
}

// TAB held: see the partner (bot) as a small picture in the corner (splitscreen's picture-in-picture); fullscreen again
// on release. client.dll's "is PIP" test (0x101CC810) is: 2+ splitscreen players and ss_pipsplit equal to the player
// count ([0x109372DC]) - the layout code then sizes the second view by ss_pipscale and the two ss_pip_*_offset cvars.
// So ss_pipsplit 2, not 1 (that was tried once and "did nothing").
::SoloPeeking <- false   // the partner picture is up
::SoloPeek <- function(on) {
	SoloLog("peek " + on)
	::SoloPeeking = on != 0
	::SoloSwapCounterT = 0.0
	if (on) {
		::SoloFullscreen = false
		SoloServerCmd("ss_pipsplit 2")
		SoloServerCmd("ss_force_primary_fullscreen 0")
	} else {
		::SoloFullscreen = !("SOLO_TEST" in getroottable())
		::SoloFullscreenT = 0.0
		if (::SoloFullscreen) SoloServerCmd("ss_force_primary_fullscreen 1")
		SoloServerCmd("ss_pipsplit 0")
	}
}

// The bot's own HUD only ever shows in the small partner picture: off for the bot's player (SetHUDVisibility =
// HIDEHUD_ALL), on for the human's. Its portal reticle ignores that - the plugin skips drawing it for splitscreen slot 2
// (QuickInfoPatch). Checked every second - a character swap exchanges who is who.
::SoloHudOwner <- { human = null, bot = null, t = 0.0 }
::SoloBotHudTick <- function(t) {
	local h = SoloHudOwner
	if (!Solo.ready || t < h.t) return
	h.t = t + 1.0
	if (h.human == Solo.human && h.bot == Solo.bot) return
	h.human = Solo.human; h.bot = Solo.bot
	EntFireByHandle(Solo.bot, "SetHUDVisibility", "0", 0, null, null)
	EntFireByHandle(Solo.human, "SetHUDVisibility", "1", 0, null, null)
}
Solo.tickFns.append(SoloBotHudTick)

::SoloPeekOn <- function() { SoloPeek(1) }
::SoloPeekOff <- function() { SoloPeek(0) }

::SoloStartTimer <- function(interval) {
	local tm = Entities.CreateByClassname("logic_timer")
	tm.__KeyValueFromString("targetname", "solo_timer")
	EntFireByHandle(tm, "AddOutput", "OnTimer !self:RunScriptCode:Solo_Tick():0:-1", 0, null, null)
	EntFireByHandle(tm, "RefireTime", interval.tostring(), 0, null, null)
	EntFireByHandle(tm, "Enable", "", 0.05, null, null)
	return tm
}

IncludeScript("solo/util")
IncludeScript("solo/hud")
IncludeScript("solo/eyes")
IncludeScript("solo/drive")
IncludeScript("solo/portals")
IncludeScript("solo/ping")
IncludeScript("solo/path")
IncludeScript("solo/gel")
IncludeScript("solo/propulsion")
IncludeScript("solo/longjump")
IncludeScript("solo/entfloor")
IncludeScript("solo/bot")
IncludeScript("solo/exitlift")
IncludeScript("solo/fling")
IncludeScript("solo/portalrun")
IncludeScript("solo/funnel")
IncludeScript("solo/use")
IncludeScript("solo/swap")
IncludeScript("solo/commands")
IncludeScript("solo/radial")
IncludeScript("solo/settings")
IncludeScript("solo/stack")
IncludeScript("solo/follow")
IncludeScript("solo/progress")
IncludeScript("solo/laserhint")
IncludeScript("solo/badge")
IncludeScript("solo/achievements")
IncludeScript("solo/gesture")
IncludeScript("solo/chat")
// per-map fixes (only some maps have one)
// (a broken map fix must never stop the whole mod from loading)
foreach (m in ["mp_coop_start", "mp_coop_race_2", "mp_coop_fling_crushers", "mp_coop_tbeam_end", "mp_coop_lobby_3", "mp_coop_paint_speed_fling", "mp_coop_paint_redirect", "mp_coop_paint_walljumps", "mp_coop_paint_longjump_intro", "mp_coop_teambts", "mp_coop_2paints_1bridge", "mp_coop_paint_conversion", "mp_coop_bridge_catch"]) if (GetMapName() == m) { try { IncludeScript("solo/mapfix/" + m) } catch (e) { SoloLog("map fix " + m + " failed: " + e) } }

SoloLog("main.nut loaded on " + GetMapName())
// the build number (solo/build.nut, read again on a reload) for the plugin: the F8 report's version
IncludeScript("solo/build")
SoloServerCmd("cmd1 solo_build " + SOLO_BUILD)
Solo.tickFns.append(SoloFullscreenTick)
// one-off start-up: not again on an in-place script reload (solo/reload.nut) - a second timer would tick twice
if (!("SoloReloading" in getroottable()) || !::SoloReloading) {
	// Queue the view at map spawn, including transitions while TAB was held.
	SoloServerCmd(::SoloFullscreen ? "ss_force_primary_fullscreen 1" : "ss_force_primary_fullscreen 0")
	SoloServerCmd("ss_pipsplit 0")
	SoloStartTimer(0.015)

	if ("SOLO_TEST" in getroottable()) {
		SoloLog("test mode: " + SOLO_TEST)
		IncludeScript("solo/tests/" + SOLO_TEST)
	}
}
