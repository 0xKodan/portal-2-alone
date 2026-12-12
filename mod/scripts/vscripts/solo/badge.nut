// The no-swap badge: the mod is meant to be played with as few character swaps as possible. Finishing a course map
// without a single swap earns that level's badge (kept in the progress file, SoloProgress.badges); the HUD badge in the
// upper left corner fizzles at the first swap of a map (plugin: solo_hud, BadgeSet), and the level select screen shows
// the selected level's badge or its dashed outline (progress.nut SoloSelBadge).
// Swaps done by the player are counted per map load.

::SoloSwapCount <- 0
::SoloBadgeDone <- false   // the map's result is in (the level ended)

// The level is ending: the exit tube triggers are gone (both players stepped in). The end scene moves the bodies from
// here, so the bot stops walking and following, and says no "can't find a way" lines: a follow that went on after the
// tubes shut planned to the human through the closed glass and the bot said "I can't find a way there" from inside its
// lift (mp_coop_race_2, laser_crusher, come_along), and a walk or search still running then failed the same way.
::SoloLevelEnding <- false
::SoloLevelEnd <- function(why) {
	if (::SoloLevelEnding) return
	::SoloLevelEnding = true
	SoloLog("level ending (" + why + "): the bot stops, follow off, no more path lines")
	SoloFollowCancel("level over")
	SoloPathCancel()
	SoloBot.move = null
	SoloBot.pending = null
}

// a swap the player made
::SoloSwapCounted <- function() {
	::SoloSwapCount++
	::SoloSwapCounterT = 0.0; ::SoloHudSentT = 0.0   // redraw the corner badge now
	// the first one fizzles the no-swap badge: with a portal's fizzle sound (not a prop's - far too loud)
	if (::SoloSwapCount == 1 && SoloBadgeShows()) SoloServerCmd("cmd1 playvol " + SOLO_BADGE_SOUND + " 0.7")
}
::SOLO_BADGE_SOUND <- "weapons/portalgun/portal_fizzle_01.wav"
// the no-swap badge shows on the course maps only (not in calibration: its swaps are forced; not on Workshop maps:
// swapping is part of the fun there, so no badge pushes against it)
::SoloBadgeShows <- function() {
	return ::SoloHudOK != false && SoloBranchLevel(GetMapName()) != null
}

// The HUD badge: pictures on the game's own challenge-mode HUD element (CHUDChallengeStats), driven by the plugin
// (solo_hud <show> <swaps>: no swaps the badge, swaps its dashed outline, the first swap its fizzle - plugin
// BadgeSet). The state is sent when it changes and every 5 s (a new map, a HUD reload). Without the plugin nothing
// shows.
::SoloSwapCounterT <- 0.0
::SoloHudSent <- ""
::SoloHudSentT <- 0.0
::SoloHudOK <- null   // null untested, true plugin HUD, false no plugin HUD
::SoloHudAskT <- 0.0
::SoloHudTries <- 0
::SoloHudDone <- function(ok) {
	if (::SoloHudOK != (ok != 0)) SoloLog("badge HUD: " + (ok != 0 ? "challenge HUD" : "plugin HUD failed"))
	::SoloHudOK = ok != 0
}
::SoloSwapCounterTick <- function(t) {
	if (!Solo.ready || t < ::SoloSwapCounterT) return
	::SoloSwapCounterT = t + 0.5
	local show = SoloBranchLevel(GetMapName()) != null
	// no plugin answer: ask again (a lost command - a full command buffer at the map start - must not hide the badge for
	// the whole map); give up after three tries
	if (::SoloHudOK == null && ::SoloHudAskT > 0 && t > ::SoloHudAskT + 3.0) {
		::SoloHudTries++
		if (::SoloHudTries >= 3) SoloHudDone(0)
		else { SoloLog("badge HUD: no plugin answer, asking again"); ::SoloHudAskT = t; ::SoloHudSent = "" }
	}
	if (::SoloHudOK == false) return
	if (::SoloHudAskT == 0) ::SoloHudAskT = t
	local st = format("%d %d -1 -1 -1", show ? 1 : 0, ::SoloSwapCount)   // (the last three: unused)
	if (st == ::SoloHudSent && t < ::SoloHudSentT + 5.0) return
	::SoloHudSent = st; ::SoloHudSentT = t
	SoloServerCmd("cmd1 solo_hud " + st)
}
Solo.tickFns.append(SoloSwapCounterTick)

// a level's badge: 2 bits per level in SoloProgress.badges, 3 = earned (the old medal bits: 3 was gold, and every gold
// target was 0 swaps - so an old gold medal reads as the badge)
::SoloHasBadge <- function(b, l) {
	if (b < 0 || b >= SoloProgress.badges.len()) return false
	return ((SoloProgress.badges[b] >> (l * 2)) & 3) == 3
}

// map finished (the exit tubes closed, or MarkMapComplete)
::SoloBadgeOnComplete <- function(map) {
	if (::SoloBadgeDone || SoloBranchLevel(map) == null) return
	::SoloBadgeDone = true
	local bl = SoloBranchLevel(map)
	if (::SoloSwapCount == 0 && SoloProgressUsable() && !SoloHasBadge(bl[0], bl[1])) {
		SoloProgress.badges[bl[0]] = SoloProgress.badges[bl[0]] | (3 << (bl[1] * 2))
		SoloProgressSave()
	}
	SoloLog("no-swap badge: " + (::SoloSwapCount == 0 ? "earned" : "not this time") + ", swaps " + ::SoloSwapCount)
}

// the level ends the moment both players are in their exit tubes: the tube triggers are killed then (MarkMapComplete
// comes later, during the elevator ride, and stays as the fallback)
::SoloBadgeLiftT <- 0.0
::SoloBadgeLiftSeen <- false
::SoloBadgeTick <- function(t) {
	if (!Solo.ready || ::SoloBadgeDone || t < ::SoloBadgeLiftT) return
	::SoloBadgeLiftT = t + 0.3
	local n = 0
	foreach (l in SoloExitLifts()) if (l.ent.IsValid()) n++
	n += SoloPaintCloseTriggers()   // course 5's gel elevators (mp_coop_paint_come_along ...)
	if (n > 0) { ::SoloBadgeLiftSeen = true; return }
	if (::SoloBadgeLiftSeen) { SoloLog("exit tubes gone: level over"); SoloLevelEnd("exit tubes gone"); SoloBadgeOnComplete(GetMapName()) }
}
Solo.tickFns.append(SoloBadgeTick)

// PeTI Workshop maps end by calling RequestMapRating() (transitions/voting_dialog.nut callvote). Wrap it so the
// level-end state is recorded even on maps without standard exit tube triggers, and the plugin knows rating was
// requested (fallback to main menu if RateMapDialog cannot open, e.g. a map started from console without a Workshop ID).
if ("RequestMapRating" in SoloNative) {
	::RequestMapRating <- function() {
		try { SoloLevelEnd("map rating") } catch (e) { SoloLog("level end error: " + e) }
		SoloLog("workshop: RequestMapRating called")
		SoloServerCmd("cmd1 solo_rate_requested")
		return SoloNative.RequestMapRating()
	}
}
