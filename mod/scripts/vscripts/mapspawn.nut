//********************************************************************************************
// MAPSPAWN.nut is called on newgame or transitions
// (overridden by portal2_dlc3 / solo co-op mod; only boots the mod in solo play)
//********************************************************************************************
printl("==== calling mapspawn.nut")

// mapspawn also runs in the client VM (no Entities there) - server VM only.
if (("Entities" in getroottable()) && GetMapName().find("mp_coop_") != null)
{
	printl("[SOLO] mapspawn on " + GetMapName())
	// Solo play is a local splitscreen game on a co-op map. An ordinary online co-op game (hosted here) loads the same
	// mp_coop_* maps, so the map's name alone cannot tell: the mod waits for the first player and asks IsLocalSplitScreen()
	// (false until a client is in). Only then it loads, and tells the plugin ("solo_session 1"), which patches the game's
	// code for solo play only from then on (plugin SoloActivate). Anything else runs the game as it is: nothing of the mod
	// is loaded, and this check's timer goes away.
	::SoloGateDone <- false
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
		// the plugin first, ahead of anything the mod sends while it loads (main.nut's SoloServerCmd reuses this entity)
		local cmd = Entities.CreateByClassname("point_servercommand")
		cmd.__KeyValueFromString("targetname", "solo_servercmd")
		EntFireByHandle(cmd, "Command", "cmd1 solo_session 1", 0, null, null)
		// solo/test_config only exists in test deploys (defines SOLO_TEST); a missing include must not
		// abort the gate before the mod itself is loaded.
		try { IncludeScript("solo/test_config", getroottable()) } catch (e) {}
		try { IncludeScript("solo/options", getroottable()) } catch (e) {}   // optional local switches (not shipped)
		IncludeScript("solo/main", getroottable())
	}
	local gate = Entities.CreateByClassname("logic_timer")
	gate.__KeyValueFromString("targetname", "solo_gate")
	EntFireByHandle(gate, "AddOutput", "OnTimer !self:RunScriptCode:SoloGateTick():0:-1", 0, null, null)
	EntFireByHandle(gate, "RefireTime", "0.015", 0, null, null)
	EntFireByHandle(gate, "Enable", "", 0.02, null, null)
}
