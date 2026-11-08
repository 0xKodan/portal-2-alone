// Logs the co-op progress natives the hub uses (splitscreen forces everything open?)
::P <- { done = false }
::PStep <- function(t) {
	if (P.done || !Solo.ready || t < 3.0) return
	P.done = true
	local s = ""
	foreach (name in ["IsLocalSplitScreen", "GetHighestActiveBranch", "GetCameFromLastDLCMap", "GetHaveSeenDLCTubesReveal"]) {
		try { s += name + "=" + getroottable()[name]() + " " } catch (e) { s += name + "=ERR(" + e + ") " }
	}
	SoloLog("progress natives: " + s)
	for (local b = 0; b < 6; b++) {
		local row = "branch " + b + ": all="
		try { row += IsBranchComplete(b) } catch (e) { row += "ERR" }
		row += " lvls "
		for (local l = 0; l < 9; l++) {
			local a = "?", p0 = "?", p1 = "?"
			try { a = IsLevelComplete(b, l) ? "1" : "0" } catch (e) {}
			try { p0 = IsPlayerLevelComplete(0, b, l) ? "1" : "0" } catch (e) {}
			try { p1 = IsPlayerLevelComplete(1, b, l) ? "1" : "0" } catch (e) {}
			row += a + p0 + p1 + " "
		}
		SoloLog(row)
	}
	SoloServerCmdDelayed("quit", 1.0)
}
Solo.tickFns.append(PStep)
