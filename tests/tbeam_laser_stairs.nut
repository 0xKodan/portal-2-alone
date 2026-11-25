// Course 4-4: the bot should reach the upper landing from the reported side of the stairs.
::TLS <- { stage = 0, until = 0.0 }
::TLSStep <- function(t) {
	if (TLS.stage == 100) return
	if (Time() > 95) {
		SoloTest(false, "tbeam_laser_stairs_watchdog", "stage " + TLS.stage)
		SoloServerCmd("quit")
		TLS.stage = 100
		return
	}
	if (t < TLS.until || (TLS.stage == 0 && !SoloSettled())) return
	switch (TLS.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		EntFire("ramp_up_relay", "Trigger")
		Solo.bot.SetOrigin(Vector(-2476.6, 108.7, 868))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		TLS.until = t + 2
		TLS.stage = 1
		break
	case 1:
		SoloBotCommandMove(Vector(-2952.1, 33.1, 992), null)
		TLS.deadline <- t + 20
		TLS.stage = 2
		break
	case 2:
		local pos = Solo.bot.GetOrigin()
		local up = pos.x < -2830 && fabs(pos.z - 992) < 24
		if (!up && t < TLS.deadline) return
		SoloTest(up, "tbeam_laser_stairs_climbed", SoloVecStr(pos))
		if (!up) SoloServerCmd("jpeg tbeam_laser_stairs 85")
		SoloServerCmdDelayed("quit", 0.6)
		TLS.stage = 100
		break
	}
}
Solo.tickFns.append(TLSStep)
