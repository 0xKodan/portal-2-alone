// Hub (mp_coop_lobby_3): the hub's "reveal already seen" flags live in the mod's progress file, so the newest
// course's long reveal plays only once (splitscreen does not keep GetGladosSpokenFlags between hub visits).
// The test runner restores the player's progress file afterwards.
::HS <- { stage = 0, until = 0.0 }
::HSStep <- function(t) {
	if (HS.stage >= 100) return
	if (Time() > 120) { SoloTest(false, "hub_seen_watchdog", "stage " + HS.stage); SoloServerCmd("quit"); HS.stage = 100; return }
	if (!SoloProgress.loaded || t < HS.until) return
	switch (HS.stage) {
	case 0:
		HS.until = t + 3.0; HS.stage++; break
	case 1:
		local seen = SoloProgress.hubSeen
		SoloTest((GetGladosSpokenFlags(2) & 0xFFFF) == (seen & 0xFFFF), "hub_seen_get", "seen " + seen + " flags " + GetGladosSpokenFlags(2))
		SoloTest(GetHaveSeenDLCTubesReveal() == ((seen & SOLO_HUB_SEEN_TUBES) != 0), "hub_seen_tubes", "seen " + seen)
		SoloProgress.hubSeen = 0
		AddGladosSpokenFlags(2, 1 << 4)
		SoloTest(SoloProgress.hubSeen == 16 && (GetGladosSpokenFlags(2) & 16) != 0, "hub_seen_add", "seen " + SoloProgress.hubSeen)
		SoloTest(split(SoloProgressString(), " ").len() == 13, "hub_seen_string", SoloProgressString())
		HS.until = t + 1.0; HS.stage++; break
	case 2:
		SoloServerCmd("quit"); HS.stage = 100; break
	}
}
Solo.tickFns.append(HSStep)
