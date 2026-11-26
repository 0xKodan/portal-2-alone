// Replay the portal and bridge geometry from the move report with the stock gel sprayer.
::GelBridgeTest <- { stage = 0, until = 0.0, bounced = false, goal = Vector(643.0, -1043.8, 544.0) }
::GelBridgeProbeDone <- SoloGelProbeDone
::SoloGelProbeDone <- function(id, mask) {
	if (id == 900001) SoloTest(mask == 0, "gel_bridge_dry", "mask " + mask)
	else if (id == 900002) SoloTest((mask & 1) != 0, "gel_bridge_painted", "mask " + mask)
	else GelBridgeProbeDone(id, mask)
}
::GelBridgeStep <- function(t) {
	local test = GelBridgeTest
	if (test.stage >= 100) return
	if (t > 60) {
		SoloTest(false, "gel_bridge_watchdog", "stage " + test.stage)
		test.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < test.until || (test.stage == 0 && !SoloSettled())) return
	switch (test.stage) {
	case 0:
		Solo.human.SetOrigin(Vector(645.5, -1152.2, 544.0))
		Solo.bot.SetOrigin(Vector(1845.7, -806.9, 384.0))
		SoloTestPortal(Solo.human, 0, Vector(1984.0, -1728.0, 448.8), Vector(-1, 0, 0))
		test.until = t + 0.5
		break
	case 1:
		SoloTestPortal(Solo.human, 1, Vector(680.0, -574.6, 453.1), Vector(1, 0, 0))
		test.until = t + 0.5
		break
	case 2:
		SoloTestPortal(Solo.bot, 0, Vector(1984.0, -580.0, 440.0), Vector(-1, 0, 0))
		test.until = t + 0.5
		break
	case 3:
		SoloTestPortal(Solo.bot, 1, Vector(906.7, -1432.0, 447.7), Vector(0, 1, 0))
		test.until = t + 1.0
		break
	case 4:
		SoloServerCmd("cmd1 solo_gel_probe 900001 896 -1024 428.8 885.7 -1046.9 428.8 896 -1080 428.8")
		EntFire("paintdropper_1_trigger_to_start", "Trigger", "", 0, Solo.human)
		EntFire("paintdropper_1_trigger_to_stop", "Trigger", "", 0.5, Solo.human)
		test.until = t + 3.0
		break
	case 5:
		SoloServerCmd("cmd1 solo_gel_probe 900002 896 -1024 428.8 885.7 -1046.9 428.8 896 -1080 428.8")
		SoloBotCommandGoTo(test.goal)
		test.until = t + 0.5
		break
	case 6:
		local move = SoloBot.move
		if (move != null) {
			if ("gelMove" in move && move.gelMove.launched != null) test.bounced = true
			return
		}
		if (SoloPath.search != null) return
		local o = Solo.bot.GetOrigin()
		local arrived = test.bounced && (o - test.goal).Length() < 32
		SoloTest(arrived, "gel_bridge_arrival", SoloVecStr(o))
		if (!arrived) SoloCmd_Report()
		SoloServerCmd("quit")
		test.stage = 100
		return
	}
	test.stage++
}
Solo.tickFns.append(GelBridgeStep)
