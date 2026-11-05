// M0 spike 6: can we show P2's view fullscreen? Try PIP mode scaled to full screen, and splitmode variants.
::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, i = 0 }
::SC <- function(c) { SoloLog("sc: " + c); SoloServerCmd(c) }

// [label, commands]
::Shots <- [
	["base_full",   "ss_pipsplit 0; ss_force_primary_fullscreen 1"],
	["pip_default", "ss_force_primary_fullscreen 0; ss_pipsplit 1"],
	["pip_scale1",  "ss_pipsplit 1; ss_pipscale 1; ss_pip_right_offset 0; ss_pip_bottom_offset 0"],
	["pip_scale1_fs", "ss_pipsplit 1; ss_pipscale 1; ss_pip_right_offset 0; ss_pip_bottom_offset 0; ss_force_primary_fullscreen 1"],
	["pip_forceuser", "ss_force_primary_fullscreen 0; ss_pipsplit 1; ss_pipscale 1; in_forceuser 1"],
	["split_mode1", "in_forceuser 0; ss_pipsplit 0; ss_pipscale 0.3; ss_splitmode 1"],
	["split_mode2", "ss_splitmode 2"],
]

::SpikeStep <- function(t) {
	local S = Spike
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t
	switch (S.stage) {
	case 0:
		local ps = SoloPlayers()
		if (ps.len() >= 2 && ps[0].GetMoveParent() == null && ps[1].GetMoveParent() == null) {
			if (S.freeSince == 0.0) S.freeSince = t
			if (t - S.freeSince > 3.0) {
				SC("cmd1 setang 0 0 0; cmd2 setang 60 180 0")   // make views distinguishable (P2 looks at floor)
				S.until = t + 0.5; S.stage = 1
			}
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) S.stage = 99 }
		break
	case 1:
		if (S.i >= Shots.len()) { S.stage = 10; break }
		SC(Shots[S.i][1]); S.until = t + 1.5; S.stage = 2; break
	case 2:
		SC("jpeg spike6_" + S.i + "_" + Shots[S.i][0] + " 70"); S.i++; S.until = t + 0.6; S.stage = 1; break
	case 10:
		SC("ss_pipsplit 0; ss_pipscale 0.3; ss_splitmode 0; in_forceuser 0; ss_force_primary_fullscreen 0"); S.until = t + 1.0; S.stage = 11; break
	case 11: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
	}
}
Solo.tickFns.append(SpikeStep)
SoloLog("spike6 armed")
