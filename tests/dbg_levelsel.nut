// How does coop_lobby_select_level change GetCoopBranchLevelIndex?
::L <- { stage = 0, until = 0.0 }
::LIdx <- function(tag) {
	local s = tag + ":"
	for (local b = 1; b <= 6; b++) { local v = "?"; try { v = GetCoopBranchLevelIndex(b) } catch (e) {}; s += " b" + b + "=" + v }
	SoloLog("levelsel " + s)
}
::LCmds <- ["coop_lobby_select_level 1 99", "coop_lobby_select_level 1 4", "coop_lobby_select_level 1 3 1", "cmd1 coop_lobby_select_level 1 2",
	"coop_lobby_select_level 2 5", "lobby_select_day 1", "coop_lobby_select_level 1 5"]
::LStep <- function(t) {
	if (!Solo.ready || t < L.until) return
	if (L.stage == 0) { LIdx("start"); L.stage = 1; L.until = t + 0.5; return }
	local i = L.stage - 1
	if (i > 0) LIdx("after '" + LCmds[i - 1] + "'")
	if (i >= LCmds.len()) { SoloServerCmd("quit"); L.until = 9999; return }
	SoloServerCmd(LCmds[i])
	L.stage++; L.until = t + 0.6
}
Solo.tickFns.append(LStep)
