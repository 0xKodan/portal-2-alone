// Course 3 (mp_coop_bridge_catch): the laser comes straight down from (288 320 1040) beside the vertical faith plate
// launch_arm (256 320). Riding it with the reflection cube and facing +X (ang 0 0 0) at the top bends the beam into
// the catcher (528 320 832, facing -X), which turns the light bridge on under the rider (z 785) - the map goes on.
// Two things stopped the bot doing that:
//  - it walked onto the plate from wherever it stood and was thrown where its box first touched the small trigger
//    (x 240..256, y 304..336): at (246 352) facing south. Held 72u in front, the cube went up under
//    bridge_laser_ledge (a func_clip_vphysics, x 288..320 z 776..785: cubes only) and could not come up past it.
//  - in the air it could not aim at all ("착지한 뒤에 레이저 조준 가능").
// So with the reflection cube in hand: walk onto that plate from its west side along y 320, the beam's own line
// (thrown at x ~225, as far back from the ledge as the trigger allows); in the air hold the cube up over the head
// (pitch SOLO_BC_LIFT_PITCH: 72u along the view is ~25u forward, clear of the ledge), and once the cube is above the
// ledge level out to ang 0 0 0 - the cube swings forward into the beam and sends it level along +X to the catcher.
// The map lights the bridge only with nobody in the box over the plate (trigger z 657..785), i.e. near the top of the
// throw; it then lands on the bridge still facing +X, cube held in the beam. Coming down with no bridge under it, the
// cube goes back up over the head (it would land on the ledge and be torn out of the grip) and the plate throws it
// again: the next throw tries again.
::SOLO_BC_PLATE <- Vector(256, 320, 16)
::SOLO_BC_RUNUP <- 72.0         // the walk onto the plate starts this far west of its centre
::SOLO_BC_LEDGE_TOP <- 785.0     // bridge_laser_ledge's top (and the bridge's height)
::SOLO_BC_CUBE_CLEAR <- 30.0     // the cube centre this far above the ledge top: its bottom is past it
::SOLO_BC_LIFT_PITCH <- -70.0
::SoloBridgeCatch <- { phase = "", sent = 0.0 }

::SoloBridgeCatchCube <- function() {
	local c = SoloUse.held
	return SoloIsReflectCube(c) ? c : null
}

// the light bridge from the projector at (256 0 785) is up
::SoloBridgeCatchBridgeOn <- function() {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local o = e.GetOrigin()
		if (fabs(o.x - 256) < 16 && fabs(o.z - SOLO_BC_LEDGE_TOP) < 16 && o.y < 64) return true
	}
	return false
}

// Onto the laser's plate with the reflection cube: from its west side, along the beam's line
local base = ::SoloBotOntoFaithPlate
::SoloBotOntoFaithPlate = function(plate) : (base) {
	local o = plate.pos
	if (SoloFlat(o - SOLO_BC_PLATE).Length() > 8 || SoloBridgeCatchCube() == null) return base(plate)
	SoloRefreshPlateZones()
	local entry = SoloFindFloor(o.x - SOLO_BC_RUNUP, o.y, o.z + 24, o.z - 24)
	if (entry == null || SoloInPlateZone(entry)) {
		SoloLog("bridge_catch: no floor west of the laser plate - the usual way on")
		return base(plate)
	}
	SoloLog("bridge_catch: onto the laser plate " + plate.ent + " with the reflection cube, from the west " + SoloVecStr(entry))
	SoloHud("봇: 발사대 위로 (레이저 굴절)", 1.0)
	::SoloReplanBudget = 1; SoloBot.ledgeTries <- 0
	SoloBotGoToThen(entry, [{ pos = Vector(o.x, o.y, entry.z), type = "walk", portal = null, plate = true }], null)
}

::SoloBridgeCatchTick <- function(t) {
	local s = SoloBridgeCatch
	local o0 = SoloBotThrow.org, cube = SoloBridgeCatchCube()
	if (!Solo.ready || ::SoloBotFlung == 0.0 || o0 == null || cube == null
		|| SoloFlat(o0 - SOLO_BC_PLATE).Length() > 48 || SoloFunnelInside(Solo.bot) != null) {
		if (s.phase != "") SoloLog("bridge_catch: throw over (" + s.phase + ")")
		s.phase = ""
		return
	}
	local v = Solo.bot.GetVelocity(), cz = cube.GetCenter().z
	local clear = cz > SOLO_BC_LEDGE_TOP + SOLO_BC_CUBE_CLEAR
	local bridge = clear && v.z <= 0.0 && SoloBridgeCatchBridgeOn()
	local phase = clear && (v.z > 0.0 || bridge) ? "aim" : "lift"
	local pitch = phase == "aim" ? 0.0 : SOLO_BC_LIFT_PITCH
	if (phase != s.phase) {
		SoloLog(format("bridge_catch: %s (bot z %.0f vz %.0f, cube z %.0f%s)", phase, Solo.bot.GetOrigin().z, v.z, cz,
			bridge ? ", bridge up" : ""))
		s.phase = phase
	}
	else {
		if (t - s.sent < 0.25) return
		local eye = SoloEyeAngles("bot"), yaw = eye.y
		while (yaw > 180) yaw -= 360
		while (yaw < -180) yaw += 360
		if (fabs(eye.x - pitch) < 2.0 && fabs(yaw) < 2.0) return
	}
	s.sent = t
	SoloBotCmd(format("setang %.2f 0 0", pitch))
}
Solo.tickFns.append(SoloBridgeCatchTick)
