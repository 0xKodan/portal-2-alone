// Spike (mp_coop_laser_2): can the server script make the bot press a pedestal button and pick up / drop a cube?
::U <- { stage = 0, until = 0.0, btn = null, cube = null, cubes0 = 0, method = 0 }
::UW <- function(t, s) { U.until = t + s; U.stage++ }
::UCubes <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null) out.append(e)
	return out
}
// floor spot `dist` from p with a clear knee-height line to p, closest to `pref`
::USpotNear <- function(p, dist, pref) {
	local best = null, bestD = 999999.0
	for (local i = 0; i < 16; i++) {
		local a = i * 3.14159265 / 8.0, c = p + Vector(cos(a), sin(a), 0) * dist
		local f = SoloFindFloor(c.x, c.y, p.z + 40, p.z - 120)
		if (f == null) continue
		if (SoloTrace(f + Vector(0, 0, 30), Vector(p.x, p.y, f.z + 30), Solo.bot).hit) continue
		local d = (f - pref).Length()
		if (d < bestD) { bestD = d; best = f }
	}
	return best
}
::UFace <- function(target) {
	local a = SoloVecAng(target - Solo.bot.EyePosition())
	SoloServerCmd(format("cmd2 setang %.2f %.2f 0", a[0], a[1]))
}
::UStep <- function(t) {
	if (!SoloSettled() || t < U.until) return
	if (U.stage < 100 && Time() > 200) { SoloTest(false, "use_watchdog", "stage " + U.stage); U.stage = 30; return }
	switch (U.stage) {
	case 0:
		SoloHud("스파이크 테스트 진행 중 - 조작하지 말고 지켜봐 주세요", 3.0)
		foreach (c in UCubes()) SoloLog("cube " + c + " name=" + c.GetName() + " at " + SoloVecStr(c.GetOrigin()))
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_button")) != null) { SoloLog("button " + e + " name=" + e.GetName() + " at " + SoloVecStr(e.GetOrigin())); U.btn = e }
		U.cubes0 = UCubes().len()
		if (U.btn == null) { U.stage = 30; break }
		local s = USpotNear(U.btn.GetOrigin(), 48, Vector(300, -416, -576))
		SoloLog("button spot " + (s ? SoloVecStr(s) : "none"))
		if (s == null) { U.stage = 30; break }
		Solo.bot.SetOrigin(s + Vector(0, 0, 2)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		EntFireByHandle(U.btn, "AddOutput", "OnPressed !self:RunScriptCode:UOnPressed():0:-1", 0, null, null)
		UW(t, 0.6); break
	case 1:
		UFace(U.btn.GetOrigin() + Vector(0, 0, 40)); UW(t, 0.3); break
	case 2:
		::UPressed <- false
		EntFireByHandle(U.btn, "Press", "", 0, Solo.bot, Solo.bot)
		UW(t, 3.0); break
	case 3:
		SoloTest(::UPressed, "use_button_press_input", "OnPressed fired=" + ::UPressed + " cubes " + U.cubes0 + " -> " + UCubes().len())
		foreach (c in UCubes()) SoloLog("cube " + c + " at " + SoloVecStr(c.GetOrigin()))
		UW(t, 2.0); break
	case 4:   // pick the cube nearest the floor-level area and walk next to it
		local best = null, bestD = 999999.0
		foreach (c in UCubes()) {
			local co = c.GetOrigin()
			if (fabs(co.z - Solo.bot.GetOrigin().z) > 60) continue   // skip cubes still inside droppers
			local d = (co - U.btn.GetOrigin()).Length(); if (d < bestD) { bestD = d; best = c }
		}
		U.cube = best
		if (best == null) { SoloTest(false, "use_cube_exists", ""); U.stage = 30; break }
		local s = USpotNear(best.GetOrigin(), 56, Solo.bot.GetOrigin())
		SoloLog("cube " + best + " at " + SoloVecStr(best.GetOrigin()) + " spot " + (s ? SoloVecStr(s) : "none"))
		if (s == null) { U.stage = 30; break }
		Solo.bot.SetOrigin(s + Vector(0, 0, 2)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		UW(t, 0.6); break
	case 5: UFace(U.cube.GetOrigin()); UW(t, 0.3); break
	case 6:
		if (U.method == 0) { SoloLog("pickup via Use input"); EntFireByHandle(U.cube, "Use", "", 0, Solo.bot, Solo.bot) }
		else { SoloLog("pickup via cmd2 +use"); SoloServerCmd("cmd2 +use"); SoloServerCmdDelayed("cmd2 -use", 0.1) }
		UW(t, 0.8); break
	case 7:   // teleport the bot ~96u away; a held cube follows it
		U.before <- U.cube.GetOrigin()
		U.botBefore <- Solo.bot.GetOrigin()
		local s2 = USpotNear(Solo.bot.GetOrigin(), 96, Solo.bot.GetOrigin() - SoloFlat(SoloEyeDir("bot")) * 96)
		if (s2 != null) Solo.bot.SetOrigin(s2 + Vector(0, 0, 2))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		UW(t, 1.0); break
	case 8:
		local d = (U.cube.GetOrigin() - Solo.bot.EyePosition()).Length(), moved = (U.cube.GetOrigin() - U.before).Length()
		local bm = (Solo.bot.GetOrigin() - U.botBefore).Length()
		local held = d < 110 && moved > 40
		SoloTest(held, "use_cube_pickup_m" + U.method, "cube-eye " + d + " cube moved " + moved + " bot moved " + bm)
		if (!held && U.method == 0) { U.method = 1; U.stage = 4; break }
		if (!held) { U.stage = 30; break }
		UW(t, 0.3); break
	case 9:   // drop
		U.dropTry <- 0
		UW(t, 0.0); break
	case 10:
		local m = ["ForceDropPhysObjects input", "cube Use again", "cmd2 +use"][U.dropTry]
		SoloLog("drop via " + m)
		if (U.dropTry == 0) EntFireByHandle(Solo.bot, "ForceDropPhysObjects", "", 0, null, null)
		else if (U.dropTry == 1) EntFireByHandle(U.cube, "Use", "", 0, Solo.bot, Solo.bot)
		else { SoloServerCmd("cmd2 +use"); SoloServerCmdDelayed("cmd2 -use", 0.1) }
		UW(t, 0.6); break
	case 11:
		U.before <- U.cube.GetOrigin()
		U.botBefore <- Solo.bot.GetOrigin()
		local s2 = USpotNear(Solo.bot.GetOrigin(), 96, Solo.bot.GetOrigin() - SoloFlat(SoloEyeDir("bot")) * 96)
		if (s2 != null) Solo.bot.SetOrigin(s2 + Vector(0, 0, 2))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		UW(t, 1.0); break
	case 12:
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		local d = (U.cube.GetOrigin() - Solo.bot.EyePosition()).Length()
		local dropped = d > 100
		SoloTest(dropped, "use_cube_drop_" + U.dropTry, "cube-eye " + d + " bot moved " + (Solo.bot.GetOrigin() - U.botBefore).Length())
		if (!dropped && U.dropTry < 2) { U.dropTry++; U.stage = 10; break }
		U.stage = 30; break
	case 30: SoloLog("spike_use done"); SoloServerCmdDelayed("quit", 0.5); SoloHud("스파이크 테스트 끝 - 이제 마음대로 하셔도 됩니다", 4.0); U.stage = 100; break
	}
}
::UOnPressed <- function() { ::UPressed = true; SoloLog("OnPressed fired") }
Solo.tickFns.append(UStep)
