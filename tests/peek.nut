// TAB peek: fullscreen -> SoloPeek(1) shows the partner as a picture-in-picture -> SoloPeek(0) fullscreen again
::PK <- { stage = 0, until = 0.0 }
::PKStep <- function(t) {
	if (!SoloSettled() || t < PK.until) return
	switch (PK.stage) {
	case 0: SoloServerCmd("bind TAB"); ::SoloFullscreen = true; ::SoloFullscreenT = 0.0; PK.stage = 1; PK.until = t + 2.0; break
	case 1: SoloPeek(1); PK.stage = 2; PK.until = t + 1.5; break
	case 2: SoloServerCmd("screenshot"); SoloServerCmd("ss_pipsplit"); PK.stage = 3; PK.until = t + 1.0; break
	case 3: ::SoloFullscreen = true; SoloPeek(0); ::SoloFullscreen = true; PK.stage = 4; PK.until = t + 2.5; break
	case 4: SoloServerCmd("screenshot"); SoloServerCmd("ss_force_primary_fullscreen"); PK.stage = 5; PK.until = t + 1.0; break
	case 5: SoloServerCmd("quit"); PK.stage = 9; break
	}
}
Solo.tickFns.append(PKStep)
