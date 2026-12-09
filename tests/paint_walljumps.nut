// Rebuild the reported light bridges and use the map's sprayer to coat each wall.
::WallJumpTest <- { stage = 0, until = 0.0, goal = Vector(16.3, 505.6, 384.0), launched = false }
::WallJumpTestStep <- function(t) {
	local test = WallJumpTest
	if (test.stage == 100) return
	if (t > 90) {
		SoloTest(false, "paint_walljumps_watchdog", "stage " + test.stage)
		test.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < test.until || (test.stage == 0 && !SoloSettled())) return
	switch (test.stage) {
	case 0:
		Solo.human.SetOrigin(Vector(120.3, 393.4, 384.0))
		Solo.bot.SetOrigin(Vector(242.3, 59.1, 16.8))
		SoloTestPortal(Solo.bot, 0, Vector(256, 896, 64), Vector(0, -1, 0))
		break
	case 1:
		SoloTestPortal(Solo.human, 0, Vector(-384, 1112, 32), Vector(0, 0, 1))
		break
	case 2:
		SoloTestPortal(Solo.human, 1, Vector(777, 512, 274), Vector(-0.5, 0, 0.866))
		break
	case 3:
		EntFire("paint_sprayer1", "Start")
		EntFire("paint_sprayer1", "Stop", "", 3.0)
		test.until = t + 5.5
		break
	case 4:
		SoloTestPortal(Solo.bot, 1, Vector(480, 512, 824), Vector(0, 0, -1))
		break
	case 5:
		SoloTestPortal(Solo.human, 1, Vector(196, 513.7, 672), Vector(0.707, 0, -0.707))
		SoloPathStart(SoloBotFloor(), test.goal, function(path, partial) {
			local wallJump = false
			foreach (w in partial) if (w.type == "walljump") wallJump = true
			SoloTest(!wallJump, "paint_walljumps_one_wall", "wall jump offered: " + wallJump)
		}, null)
		break
	case 6:
		if (SoloPath.search != null) return
		EntFire("paint_sprayer1", "Start")
		EntFire("paint_sprayer1", "Stop", "", 2.0)
		test.until = t + 4.0
		break
	case 7:
		SoloOnRadial(-1, "signify move_here -1 0.00 -94.69 639.97 304.63 0.00 -1.00 0.00")
		break
	case 8:
	case 10:
	case 12:
		if (SoloBot.move != null && ("wallJump" in SoloBot.move) && SoloBot.move.wallJump.launched) test.launched = true
		if (SoloPath.search != null || SoloBot.move != null || ::SoloShotReq != null) return
		local o = Solo.bot.GetOrigin()
		local dest = test.stage == 8 ? test.goal : Vector(48, 512, 384)
		local label = test.stage == 8 ? "platform" : (test.stage == 10 ? "panel" : "bridge")
		local ok = test.launched && (o - dest).Length() < 32
		SoloTest(ok, "paint_walljumps_" + label, SoloVecStr(o))
		if (!ok || test.stage == 12) {
			test.stage = 100
			SoloServerCmd("quit")
			return
		}
		break
	case 9:
	case 11:
		Solo.bot.SetOrigin(Vector(242.3, 59.1, 16.8))
		test.launched = false
		local hit = test.stage == 9 ? "136 512 200 1 0 0" : "432.8 512 200 -1 0 0"
		SoloOnRadial(-1, "signify move_here -1 0.00 " + hit)
		break
	}
	if (test.until <= t) test.until = t + 0.7
	test.stage++
}
Solo.tickFns.append(WallJumpTestStep)
