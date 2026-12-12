//********************************************************************************************
// MAPSPAWN.nut is called on newgame or transitions
// (overridden by portal2_dlc3 / solo co-op mod; only boots the mod in solo play)
//********************************************************************************************
printl("==== calling mapspawn.nut")

// mapspawn also runs in the client VM (no Entities there) - server VM only.
// A co-op map is told by the game mode, not by its name: Workshop maps are "workshop\<file>\<name>" (often a number).
// IsMultiplayer() is a constant the game registers for its mode (server.dll: one registration returns false, the
// other true); the name test is only the fallback should it be missing.
::SoloCoopMap <- function() {
	try { return IsMultiplayer() } catch (e) {}
	return GetMapName().find("mp_coop_") != null
}
if (("Entities" in getroottable()) && SoloCoopMap())
{
	printl("[SOLO] mapspawn on " + GetMapName())
	// the mod's build number (solo/build.nut), also when the mod stays off on this map
	try { IncludeScript("solo/build", getroottable()); printl("[SOLO] build " + ::SOLO_BUILD) } catch (e) {}
	// Solo play is the game Play Solo started: a local splitscreen game on a co-op map with no match session (the menu's
	// own co-op games, online and local splitscreen alike, run in one). An ordinary co-op game loads the same mp_coop_*
	// maps, so the map's name alone cannot tell: the mod waits for the first player and asks IsLocalSplitScreen() (false
	// until a client is in), then the plugin ("solo_session 1"), which looks for a match session. Only when it finds none
	// it patches the game's code for solo play (plugin SoloActivate) and answers with SoloGateGo(), which loads the mod.
	// Anything else runs the game as it is: nothing of the mod is loaded, and this check's timer goes away.
	::SoloGateDone <- false
	::SoloGateLoaded <- false
	::SoloGateGo <- function() {
		if (::SoloGateLoaded) return
		::SoloGateLoaded = true
		// solo/test_config only exists in test deploys (defines SOLO_TEST); a missing include must not
		// abort the gate before the mod itself is loaded.
		try { IncludeScript("solo/test_config", getroottable()) } catch (e) {}
		try { IncludeScript("solo/options", getroottable()) } catch (e) {}   // optional local switches (not shipped)
		try { IncludeScript("solo/dev", getroottable()) } catch (e) {}   // a developer install (tools/deploy.ps1; not in a release)
		IncludeScript("solo/main", getroottable())
	}
	::SoloGateTick <- function() {
		if (::SoloGateDone || Entities.FindByClassname(null, "player") == null) return
		::SoloGateDone = true
		local gate = Entities.FindByName(null, "solo_gate")
		if (gate != null) EntFireByHandle(gate, "Kill", "", 0, null, null)
		local ss = false
		try { ss = IsLocalSplitScreen() } catch (e) {}
		if (!ss) {
			printl("[SOLO] not a local splitscreen game - the mod stays off on " + GetMapName())
			return
		}
		// ask the plugin (main.nut's SoloServerCmd reuses this entity); it answers with SoloGateGo() only for solo play
		local cmd = Entities.CreateByClassname("point_servercommand")
		cmd.__KeyValueFromString("targetname", "solo_servercmd")
		EntFireByHandle(cmd, "Command", "cmd1 solo_session 1", 0, null, null)
	}
	local gate = Entities.CreateByClassname("logic_timer")
	gate.__KeyValueFromString("targetname", "solo_gate")
	EntFireByHandle(gate, "AddOutput", "OnTimer !self:RunScriptCode:SoloGateTick():0:-1", 0, null, null)
	EntFireByHandle(gate, "RefireTime", "0.015", 0, null, null)
	EntFireByHandle(gate, "Enable", "", 0.02, null, null)
}
