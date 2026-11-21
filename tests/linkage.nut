// A map can relink the bot's gun to the other colour's portal set (calibration's portal room links P-body's gun to
// Atlas's set). Portal pings must still alternate the bot's two portals and count as placed (user report: the bot
// only ever fired portal 1 there, with "포탈을 놓을 수 없는 표면"). Run on mp_coop_doors (both players have guns).
::L <- { stage = 0, until = 0.0, di = 0, ok = [], last = -1 }
::LW <- function(t, s) { L.until = t + s; L.stage++ }
::LDirs <- [Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0.7, 0.7, 0), Vector(-0.7, 0.7, 0),
	Vector(0.7, -0.7, 0), Vector(-0.7, -0.7, 0), Vector(1, 0, 0.4), Vector(-1, 0, 0.4), Vector(0, 1, 0.4), Vector(0, -1, 0.4)]
::LNext <- function() {
	local o = Solo.bot.EyePosition()
	while (L.di < LDirs.len()) {
		local d = SoloNorm(LDirs[L.di++])
		local tr = SoloTrace(o, o + d * 900, Solo.bot)
		if (tr.hit && (tr.pos - o).Length() > 128) return tr.pos
	}
	return null
}
// wrap the fire report to see each shot's slot and result
if (!("SoloLogOrigL" in getroottable())) ::SoloLogOrigL <- SoloLog
::SoloLog <- function(m) {
	if (m.find("bot fire #") == 0 && m.find("ok=") != null) {
		local idx = m.slice(10, 11).tointeger(), ok = m.find("ok=true") != null
		if (ok) L.ok.append(idx)
		L.last = idx
	}
	SoloLogOrigL(m)
}
::LStep <- function(t) {
	if (!Solo.ready || t < L.until) return
	if (L.stage < 100 && Time() > 100) { SoloTest(false, "link_watchdog", "stage " + L.stage); SoloServerCmd("quit"); L.stage = 100; return }
	switch (L.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("cmd2 change_portalgun_linkage_id " + SoloLinkageOf(Solo.human))   // bot's gun -> the human's set
		LW(t, 1.0); break
	case 1:   // portal pings at successive walls until two shots landed
		if (L.ok.len() >= 2) { L.stage = 2; break }
		if (SoloBot.act != null) return
		local p = LNext()
		if (p == null) { L.stage = 2; break }
		SoloOnRadial(-1, format("signify portal_place_wall -1 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", p.x, p.y, p.z))
		L.until = t + 2.5; break
	case 2:
		SoloTest(L.ok.len() >= 2, "link_bot_shots_land", "landed " + L.ok.len())
		SoloTest(L.ok.len() >= 2 && L.ok[0] != L.ok[1], "link_bot_shots_alternate", "slots " + (L.ok.len() > 0 ? L.ok[0] : -1) + " " + (L.ok.len() > 1 ? L.ok[1] : -1))
		SoloTest(SoloLinkageOf(Solo.bot) == SoloLinkageOf(Solo.human), "link_learned", "bot group " + SoloLinkageOf(Solo.bot))
		SoloServerCmd("quit"); L.stage = 100; break
	}
}
Solo.tickFns.append(LStep)
