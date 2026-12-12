// Bot chat briefings: the bot (always split-screen slot 2) says short status lines in the chat.
// "cmd2 say" makes the second split-screen player speak, so the line carries its name and team colour.

// The game language: "ko" or "en". The plugin sets it once solo play is on (solo_session, after this file ran) from the
// localization file that won (resource/solo/solo_<language>.txt: Korean for korean/koreana, English for the rest).
// Text the scripts make themselves (chat, instructor hints, the stack's text fallback) picks its language with SoloL.
::SoloLang <- "ko"
::SoloL <- function(ko, en) { return ::SoloLang == "en" ? en : ko }

// Chat name of the bot. The trailing space is deliberate: the game drops the last character of a
// Korean name ("동행 봇" showed as "동행 "), so the space is what gets cut. (English names keep every character.)
::SOLO_CHAT_NAME <- "동행 봇 "
::SOLO_CHAT_NAME_EN <- "Companion Bot"
// The second player's name is sent when it joins, so a name2 set at script load (before the join, on every map
// change) is lost and the chat shows "split"/"empty". It is set once both players are there instead - first to
// something else, because name2 already holds the name and setting the same value sends nothing.
// The chat's "changed name" lines this prints are hidden by the plugin (NameMsgPatch).
::SoloChatSetName <- function() {
	local name = SoloL(SOLO_CHAT_NAME, SOLO_CHAT_NAME_EN)
	SoloServerCmd("name2 \"" + name + "x\"")
	SoloServerCmdDelayed("name2 \"" + name + "\"", 0.2)
}
::SoloChatNamed <- false
::SoloChatNameTick <- function(t) {
	if (::SoloChatNamed || !Solo.ready || t - Solo.firstSeen < 1.0) return
	::SoloChatNamed = true
	SoloChatSetName()
}
Solo.tickFns.append(SoloChatNameTick)

// Quotes and semicolons would break out of the console command, so they are replaced.
// (find/slice keep the UTF-8 bytes of Korean text intact.)
::SoloChatReplace <- function(text, from, to) {
	local out = ""
	local i = 0
	local j
	while ((j = text.find(from, i)) != null) {
		out += text.slice(i, j) + to
		i = j + from.len()
	}
	return out + text.slice(i)
}

::SoloChatClean <- function(text) {
	return SoloChatReplace(SoloChatReplace(text, "\"", "'"), ";", ",")
}

// Say a line now, no cooldown.
::SoloSay <- function(text) {
	text = SoloChatClean(text)
	SoloLog("chat: " + text)
	SoloServerCmd("cmd2 say \"" + text + "\"")
}

// Briefing lines by key (SOLO_CHAT_LINES_EN: the same keys in English). Only failures and waits are said, never successes.
::SOLO_CHAT_LINES <- {
	wait_door = "문이 열리면 마저 이동할게요.",
	wait_platform = "발판이 올라오면 마저 이동할게요.",
	no_path_near = "그곳까지 가는 길이 없어서 갈 수 있는 가장 가까운 곳까지 왔어요.",
	no_path = "그곳으로 가는 길을 찾지 못했어요.",
	follow_no_path = "그쪽으로 갈 길을 못 찾아서 멈췄어요.",
	player_blocking = "길을 막고 계세요!",
	blocked = "가는 길이 막혀서 멈췄어요.",
	cant_drop_down = "여기서는 못 내려가요.",
	lift_no_path = "리프트까지 가는 길을 찾지 못했어요.",
	no_gun = "아직 포털건이 없어요.",
	not_visible = "여기서는 거기가 안 보여요.",
	no_portal_surface = "거기에는 포털이 안 열려요.",
	no_fire_spot = "그곳을 쏠 수 있는 자리를 못 찾았어요.",
	fire_relocate = "그곳이 보이는 자리로 옮겨서 쏠게요.",
	already_holding = "이미 무언가를 들고 있어요.",
	nothing_held = "지금 들고 있는 게 없어요.",
	prop_lost = "놓쳤어요!",
	cant_place = "이걸 놓을 자리가 없어요.",
	laser_no_reach = "레이저를 못 보냈어요.",
	laser_no_redirect = "그쪽으로 레이저를 보낼 수 없어요.",
	cant_reach_use = "거기에는 손이 안 닿아요.",
	portal_no_entry = "그 포털로는 들어갈 수 없어요.",
	portal_enter_fail = "포털에 못 들어갔어요.",
	portal_closed = "포털이 닫혀서 못 들어갔어요.",
	fling_cant = "여기서는 그 포털로 뛰어들 수 없어요.",
	funnel_no_path = "유도 터널까지 갈 길을 못 찾았어요.",
	funnel_stuck = "터널 안에서 막혔어요.",
	funnel_upstream = "터널이 반대로 흘러서 거기로는 못 가요.",
	funnel_exit_grate = "출구 포털 위에 격자가 있어서 터널로 못 지나가요.",
	funnel_exit_blocked = "터널 끝 포털로 못 지나가요.",
	funnel_passed = "갈아탈 곳을 이미 지나왔어요.",
	no_floor = "내릴 바닥이 없어요.",
	catapult_cant = "그 발사대에는 올라갈 수 없어요.",
	die_no_spot = "근처에 뛰어들 곳이 없어요.",
	die_no_path = "뛰어들 곳까지 가는 길을 찾지 못했어요.",
	solo_only = "거긴 혼자서는 갈 수 없어요!"
}
::SOLO_CHAT_LINES_EN <- {
	wait_door = "I'll keep going once the door opens.",
	wait_platform = "I'll keep going once the platform comes up.",
	no_path_near = "I couldn't find a way there, so I got as close as I could.",
	no_path = "I can't find a way there.",
	follow_no_path = "I can't find a way to you, so I stopped.",
	player_blocking = "You're in my way!",
	blocked = "Something's in my way, so I stopped.",
	cant_drop_down = "I can't drop down from here.",
	lift_no_path = "I can't find a way to the lift.",
	no_gun = "I don't have a portal gun yet.",
	not_visible = "I can't see that spot from here.",
	no_portal_surface = "Portals won't open there.",
	no_fire_spot = "I can't find a spot to shoot that from.",
	fire_relocate = "I'll move to where I can see it and shoot.",
	already_holding = "I'm already holding something.",
	nothing_held = "I'm not holding anything.",
	prop_lost = "Lost it!",
	cant_place = "There's nowhere to put this down.",
	laser_no_reach = "I couldn't send the laser.",
	laser_no_redirect = "I can't send the laser that way.",
	cant_reach_use = "I can't reach that.",
	portal_no_entry = "I can't get into that portal.",
	portal_enter_fail = "I couldn't get into the portal.",
	portal_closed = "The portal closed before I got in.",
	fling_cant = "I can't fling into that portal from here.",
	funnel_no_path = "I can't find a way to the funnel.",
	funnel_stuck = "I'm stuck in the funnel.",
	funnel_upstream = "The funnel's carrying me the other way, so I can't get there.",
	funnel_exit_grate = "There's a grate over the exit portal, so the funnel can't take me through.",
	funnel_exit_blocked = "I can't get through the portal at the end of the funnel.",
	funnel_passed = "I've already passed where I could switch.",
	no_floor = "There's no floor to land on.",
	catapult_cant = "I can't get onto that Faith Plate.",
	die_no_spot = "There's nowhere nearby to jump into.",
	die_no_path = "I can't find a way to a spot I can jump into.",
	solo_only = "I can't go there on my own!"
}
// Seconds after any line during which other lines stay quiet: a failure is often reported again by the order that
// started it (a blocked walk, then "could not enter the portal" from the portal order) - the first, closest one is said.
::SOLO_CHAT_GAP <- 1.0
::SoloChatAnyT <- -100.0

// Say the line of `key` (only the SOLO_CHAT_GAP after any line keeps it quiet).
::SoloBrief <- function(key) {
	if (!(key in SOLO_CHAT_LINES)) { SoloLog("chat: unknown key " + key); return }
	// the level is ending (badge.nut SoloLevelEnd): a walk or search cut short by the end scene is no failure to report
	if (::SoloLevelEnding) { SoloLog("chat: " + key + " kept quiet (level ending)"); return }
	local t = Time()
	if (t - ::SoloChatAnyT < SOLO_CHAT_GAP) return
	::SoloChatAnyT = t
	SoloSay(SoloL(SOLO_CHAT_LINES[key], key in SOLO_CHAT_LINES_EN ? SOLO_CHAT_LINES_EN[key] : SOLO_CHAT_LINES[key]))
}

// Brief `key` and give `msg` back, to wrap a HUD message in place: SoloHud(SoloBriefMsg("no_gun", "..."), 1.5)
::SoloBriefMsg <- function(key, msg) {
	SoloBrief(key)
	return msg
}

// (an in-place reload sets it again at once: the players are already there)
if (Solo.ready) SoloChatSetName()
