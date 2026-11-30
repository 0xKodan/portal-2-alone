// Native bot movement: instead of setting the bot's velocity (SetVelocity), the plugin writes into the bot's usercmd
// what held keys would send (solo_botdrive, plugin HookSetupMove): forward/side move, jump/duck buttons and - when
// asked - the view angles the move is taken in. From there the engine's own movement code moves the body exactly as
// for a player: ground acceleration and friction, air control, speed paint, funnels, ramps.
//
// One owner per tick: whoever moves the bot this tick calls SoloBotDrive* (the last call wins); a tick without a call
// lets go. The command goes out when the input changes and is refreshed every SOLO_DRIVE_REFRESH s; the plugin holds
// it for SOLO_DRIVE_HOLD ticks so a stalled script cannot leave a key held.

::SOLO_DRIVE_KEY <- 175.0        // forward/side value of a held key (cl_forwardspeed)
::SOLO_DRIVE_REFRESH <- 0.1
::SOLO_DRIVE_HOLD <- 15          // ticks (1/60 s)
::SOLO_IN_JUMP <- 2
::SOLO_IN_DUCK <- 4

::SoloDrive <- { fwd = 0.0, side = 0.0, buttons = 0, pitch = 999.0, yaw = 0.0, asked = false, sent = null, sentT = -100.0, jumpT = -100.0, brakeUntil = -100.0 }

// Raw input for this tick. pitch 999: leave the view angles alone (forward/side are then taken along the bot's own view).
::SoloBotDrive <- function(fwd, side, buttons, pitch, yaw) {
	local d = SoloDrive
	d.fwd = fwd; d.side = side; d.buttons = buttons; d.pitch = pitch; d.yaw = yaw; d.asked = true
	SoloDriveSend(false)
}

// Walk toward world-frame horizontal velocity `wish` (its length is the wanted speed, up to a held key's 175), taken
// along the bot's current view so the head is not turned: forward/side are the parts of `wish` along and across it.
// The plugin splits it along the usercmd's own view yaw (pitch arg 998), so the frame is exact and the head stays.
::SoloBotDriveWish <- function(wish, buttons) {
	local w = Vector(wish.x, wish.y, 0), len = w.Length()
	if (len > SOLO_DRIVE_KEY) w = w * (SOLO_DRIVE_KEY / len)
	SoloBotDrive(w.x, w.y, buttons, 998.0, 0.0)
}

// Look along `dir` (world vector, pitch included) for the move and hold forward at `speed`: the only input that moves
// a body inside a funnel.
::SoloBotDriveLook <- function(dir, speed, buttons) {
	local d = SoloNorm(dir), flat = sqrt(d.x * d.x + d.y * d.y)
	local yaw = atan2(d.y, d.x) * 180.0 / PI, pitch = -atan2(d.z, flat) * 180.0 / PI
	SoloBotDrive(speed, 0.0, buttons, pitch, yaw)
}

// A single jump: the engine jumps on the press (old buttons without IN_JUMP), so the button is held for a few ticks
// and then let go before the next one can register.
::SoloBotDriveJump <- function(wish) {
	SoloDrive.jumpT = Time()
	SoloBotDriveWish(wish, SOLO_IN_JUMP)
}

::SoloBotDriveStop <- function() { SoloBotDrive(0.0, 0.0, 0, 999.0, 0.0) }

// ---- velocity-style front end (what the SetVelocity callers asked for) ----
// Measured (tests/drive_measure, tests/funnel_measure):
//  - ground: 0 -> 175 in ~0.15 s (9 ticks), a held key tops out at its own value (80 -> 80 u/s); let go at 175 the body
//    slides ~32u over 0.4 s; full reverse 175 -> -175 in ~0.25 s
//  - jump: leaves at 217 u/s up (not the old scripted 240), feet ~43u up at the top, 0.72 s back to the same height
//  - air: a key changes the velocity by ~875 u/s^2 but only until the velocity along it reaches 60 u/s - braking a
//    run to 0 takes ~0.35 s, sideways it adds at most 60 u/s
//  - funnel: the same as the air (60 u/s across, holding against the flow cancels it), nothing up/down; the view's
//    pitch does nothing, so the world-frame wish works there too
::SOLO_NATIVE_MOVE <- true          // false: the old SetVelocity movement (A/B while converting)
::SOLO_NATIVE_JUMP_SPEED <- 217.0
::SOLO_AIR_WISH_CAP <- 60.0
::SOLO_AIR_ACCEL <- 875.0

// Move the bot toward horizontal velocity `want` (want.z > 100 from the ground = jump). On the ground the engine's
// acceleration gets there within a few ticks; in the air its air control does what it can.
::SoloBotVel <- function(want) {
	local bot = Solo.bot
	if (!SOLO_NATIVE_MOVE) { bot.SetVelocity(want); return }
	local v = bot.GetVelocity(), hv = Vector(v.x, v.y, 0), d = Vector(want.x, want.y, 0)
	local buttons = 0
	if (want.z > 100 && v.z < 100 && SoloOnGround(bot)) { buttons = SOLO_IN_JUMP; SoloDrive.jumpT = Time() }
	if (d.Length() < 1.0) { SoloBotDriveWish(SoloBrakeWish(hv), buttons); return }
	// lead on the error so a turn or a slow-down happens in a tick or two (the engine clamps to the key's 175)
	SoloBotDriveWish(d + (d - hv) * 0.5, buttons)
}
// Against the motion, scaled to it; let go near rest (friction ends it - pushing on would overshoot by the command's
// 1-2 tick delay)
::SoloBrakeWish <- function(hv) {
	local s = hv.Length()
	if (s < 25.0) return Vector(0, 0, 0)
	return hv * (-(s > SOLO_DRIVE_KEY ? SOLO_DRIVE_KEY / s : 1.0))
}
// Stop: brake for a moment even when nobody drives afterwards (a move that just ended)
::SoloBotBrake <- function() {
	local bot = Solo.bot
	if (!SOLO_NATIVE_MOVE) { local v = bot.GetVelocity(); bot.SetVelocity(Vector(0, 0, v.z)); return }
	SoloDrive.brakeUntil = Time() + 0.4
	local v = bot.GetVelocity()
	SoloBotDriveWish(SoloBrakeWish(Vector(v.x, v.y, 0)), 0)
}
// A jump from the ground keeping the current horizontal speed (the walking tick after it may steer on)
::SoloBotNativeJump <- function(duck) {
	local bot = Solo.bot, v = bot.GetVelocity()
	if (!SOLO_NATIVE_MOVE) { bot.SetVelocity(Vector(v.x, v.y, SOLO_JUMP_SPEED)); return }
	SoloBotDriveJump(Vector(v.x, v.y, 0))
}

::SoloDriveSend <- function(force) {
	local d = SoloDrive, bot = Solo.bot
	if (bot == null || !bot.IsValid()) return
	local b = d.buttons
	// keep a jump pressed for 4 ticks after it was asked, whatever else is driving
	if (Time() - d.jumpT < 0.07) b = b | SOLO_IN_JUMP
	local on = d.fwd != 0 || d.side != 0 || b != 0 || d.pitch < 900
	local key = on ? format("%d %.1f %.1f %d %.2f %.2f", bot.entindex(), d.fwd, d.side, b, d.pitch, d.yaw) : "off"
	local t = Time()
	if (!force && key == d.sent && (key == "off" || t - d.sentT < SOLO_DRIVE_REFRESH)) return
	d.sent = key; d.sentT = t
	if (key == "off") SoloServerCmd("cmd1 solo_botdrive " + bot.entindex() + " 0 0 0 999 0 0")
	else SoloServerCmd("cmd1 solo_botdrive " + key + " " + SOLO_DRIVE_HOLD)
}

// First in the tick list: a tick that did not drive lets go (the previous tick's request is cleared here).
::SoloDriveTick <- function(t) {
	local d = SoloDrive
	if (!d.asked && t < d.brakeUntil && Solo.bot != null && Solo.bot.IsValid()) {
		local v = Solo.bot.GetVelocity(), w = SoloBrakeWish(Vector(v.x, v.y, 0))
		d.fwd = w.x; d.side = w.y; d.buttons = 0; d.pitch = 998.0; SoloDriveSend(false)
	}
	else if (!d.asked) { d.fwd = 0.0; d.side = 0.0; d.buttons = 0; d.pitch = 999.0; SoloDriveSend(false) }
	d.asked = false
}
Solo.tickFns.append(SoloDriveTick)
