// ss_force_primary_fullscreen stays 1: force it on (tests normally keep it off), kill the human, then print the value.
::FS <- { stage = 0, until = 0.0 }
::FSStep <- function(t) {
	if (!SoloSettled() || t < FS.until) return
	switch (FS.stage) {
	case 0: ::SoloFullscreen = true; SoloServerCmd("ss_force_primary_fullscreen"); FS.stage = 1; FS.until = t + 2.0; break
	case 1: SoloLog("value after start:"); SoloServerCmd("ss_force_primary_fullscreen"); SoloServerCmd("cmd1 kill"); FS.stage = 2; FS.until = t + 1.0; break
	case 2: SoloLog("value right after death:"); SoloServerCmd("ss_force_primary_fullscreen"); FS.stage = 3; FS.until = t + 8.0; break
	case 3: SoloLog("value 8 s after death:"); SoloServerCmd("ss_force_primary_fullscreen"); SoloServerCmd("screenshot"); FS.stage = 4; FS.until = t + 1.0; break
	case 4: SoloServerCmd("quit"); FS.stage = 9; break
	}
}
Solo.tickFns.append(FSStep)
