// Does "taunt smallWave" from each slot reach the server (plugin -> SoloOnTaunt) and fire player_gesture?
::T <- { stage = 0, until = 0.0, ev = [] }
::TEv <- function(team) { T.ev.append(team); SoloLog("player_gesture event team " + team) }
::TStep <- function(t) {
	if (!SoloSettled() || t < T.until) return
	switch (T.stage) {
	case 0:
		foreach (team in [2, 3]) {
			local l = Entities.CreateByClassname("logic_eventlistener")
			l.__KeyValueFromString("EventName", "player_gesture")
			l.__KeyValueFromString("TeamNum", team.tostring())
			l.__KeyValueFromString("IsEnabled", "1")
			EntFireByHandle(l, "AddOutput", "OnEventFired !self:RunScriptCode:TEv(" + team + "):0:-1", 0, null, null)
			EntFireByHandle(l, "Enable", "", 0, null, null)
		}
		SoloLog("human team " + Solo.human.GetTeam() + " bot team " + Solo.bot.GetTeam())
		T.stage = 1; T.until = t + 0.5; break
	case 1: SoloLog("send cmd1 taunt"); SoloServerCmd("cmd1 taunt smallWave"); T.stage = 2; T.until = t + 4.0; break
	case 2: SoloLog("send cmd2 taunt"); SoloTaunt.selfUntil = 0; SoloServerCmd("cmd2 taunt smallWave"); T.stage = 3; T.until = t + 4.0; break
	case 3: SoloLog("send cmd2 taunt_auto"); SoloServerCmd("cmd2 taunt_auto smallWave"); T.stage = 4; T.until = t + 4.0; break
	case 4: SoloLog("events " + T.ev.len()); SoloServerCmd("quit"); T.stage = 9; break
	}
}
Solo.tickFns.append(TStep)
