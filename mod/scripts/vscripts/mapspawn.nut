//********************************************************************************************
// MAPSPAWN.nut is called on newgame or transitions
// (overridden by portal2_dlc3 / solo co-op mod; only boots the mod on co-op maps)
//********************************************************************************************
printl("==== calling mapspawn.nut")

// mapspawn also runs in the client VM (no Entities there) - server VM only.
if (("Entities" in getroottable()) && GetMapName().find("mp_coop_") != null)
{
	printl("[SOLO] mapspawn on " + GetMapName())
	// solo/test_config only exists in test deploys (defines SOLO_TEST); a missing include must not
	// abort mapspawn before the mod itself is loaded.
	try { IncludeScript("solo/test_config") } catch (e) {}
	try { IncludeScript("solo/options") } catch (e) {}   // optional local switches (not shipped)
	IncludeScript("solo/main")
}
