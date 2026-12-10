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

::SoloDrive <- { fwd = 0.0, side = 0.0, buttons = 0, pitch = 999.0, yaw = 0.0, asked = false, sent = null, sentT = -100.0, jumpT = -100.0, brakeUntil = -100.0, holdOver = null, holdUntil = -100.0, lookYaw = 9999.0, lookPitch = 0.0, lookT = -100.0, holdFwd = false }

// Raw input for this tick. pitch 999: leave the view angles alone (forward/side are then taken along the bot's own view).
::SoloBotDrive <- function(fwd, side, buttons, pitch, yaw) {
	local d = SoloDrive
	d.fwd = fwd; d.side = side; d.buttons = buttons; d.pitch = pitch; d.yaw = yaw; d.asked = true
	SoloDriveSend(false)
}

// Walk toward world-frame horizontal velocity `wish` (its length is the wanted speed, up to a held key's 175), taken
// along the bot's current view so the head is not turned: forward/side are the parts of `wish` along and across it.
// The plugin splits it along the usercmd's own view yaw (pitch arg 998), so the frame is exact and the head stays.
// Inside a funnel the beam moves the body along the bot's REAL view (not the usercmd's angles), keeping only the part
// across the flow (tests/funnel_measure: ~130 u/s across at a full key; side keys do nothing - tests/funnel_pin_probe).
// So there the head is really turned that way ("cmd2 setang", only on a change of a few degrees) and forward is held -
// unless the bot is aiming a shot (SoloBot.act), which owns the view.
::SoloBotDriveWish <- function(wish, buttons) {
	local w = Vector(wish.x, wish.y, 0), len = w.Length()
	if (len > SOLO_DRIVE_KEY) { w = w * (SOLO_DRIVE_KEY / len); len = SOLO_DRIVE_KEY }
	if (len > 0.5 && SoloBot.act == null && SoloBotInFunnel()) {
		local yaw = atan2(w.y, w.x) * 180.0 / PI, d = SoloDrive, t = Time()
		local dy = fabs(yaw - d.lookYaw); if (dy > 180.0) dy = 360.0 - dy
		local lp = "lookPitch" in d ? d.lookPitch : 0.0
		if (dy > 3.0 || lp != 0.0 || t - d.lookT > 1.0) { d.lookYaw = yaw; d.lookPitch = 0.0; d.lookT = t; SoloBotCmd(format("setang 0 %.1f 0", yaw)) }
		SoloBotDrive(len, 0.0, buttons, 999.0, 0.0)
		return
	}
	SoloBotDrive(w.x, w.y, buttons, 998.0, 0.0)
}
::SoloBotInFunnel <- function() {
	try { return SoloFunnelHolding(Solo.bot) != null } catch (e) { return false }   // (the hull, not only the centre)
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
//  - funnel: the beam takes the forward key along the bot's real view and keeps the part across the flow (~130 u/s);
//    side keys and the usercmd's angles do nothing there (tests/funnel_pin_probe), see SoloBotDriveWish
::SOLO_NATIVE_JUMP_SPEED <- 217.0
::SOLO_AIR_WISH_CAP <- 60.0
::SOLO_AIR_ACCEL <- 875.0

// Move the bot toward horizontal velocity `want` (want.z > 100 from the ground = jump). On the ground the engine's
// acceleration gets there within a few ticks; in the air its air control does what it can.
::SoloBotVel <- function(want) {
	local bot = Solo.bot
	local v = bot.GetVelocity(), hv = Vector(v.x, v.y, 0), d = Vector(want.x, want.y, 0)
	local buttons = 0
	if (want.z > 100 && v.z < 100 && SoloOnGround(bot)) { buttons = SOLO_IN_JUMP; SoloDrive.jumpT = Time() }
	// in the air: the key that moves the velocity toward `want` despite the air cap (SoloAirWish); no key keeps it
	if (buttons == 0 && !SoloOnGround(bot)) { SoloBotDriveWish(SoloAirWish(hv, d), 0); return }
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
	SoloDrive.brakeUntil = Time() + 0.4
	local v = bot.GetVelocity()
	SoloBotDriveWish(SoloBrakeWish(Vector(v.x, v.y, 0)), 0)
}
// ---- air steering ----
// The air cap is on the velocity ALONG the key's direction (dot(v, wishdir) < 60), not on the speed: a key held at an
// angle to the motion keeps adding ~875 u/s^2 (tests/hop_measure: 150+ u/s sideways out of a standing pop). So the
// key is turned just far enough off the motion that the engine still accelerates, toward where the velocity should go.
::SOLO_AIR_DOT_MAX <- 55.0

// Seconds until a body at height z rising at vz is back down at height zT (at least 0.05)
::SoloFallTimeTo <- function(z, vz, zT) {
	local disc = vz * vz + 2.0 * SOLO_GRAVITY * (z - zT)
	if (disc < 0) return 0.05
	local tt = (vz + sqrt(disc)) / SOLO_GRAVITY
	return tt < 0.05 ? 0.05 : tt
}
// Key (world, length 175) that moves horizontal velocity hv toward vdes in the air; zero when close enough (no key =
// no change in the air)
::SoloAirWish <- function(hv, vdes) {
	local d = vdes - hv
	if (d.Length() < 6.0) return Vector(0, 0, 0)
	local w = SoloNorm(d), s = hv.Length()
	if (s > SOLO_AIR_DOT_MAX && SoloDot(hv, w) > SOLO_AIR_DOT_MAX) {
		// turn the key off the motion until its component along the motion is just under the cap, on d's side
		local vh = hv * (1.0 / s), perp = Vector(-vh.y, vh.x, 0)
		if (SoloDot(perp, d) < 0) perp = perp * -1
		local c = SOLO_AIR_DOT_MAX / s
		w = vh * c + perp * sqrt(1.0 - c * c)
	}
	return w * SOLO_DRIVE_KEY
}
// In the air: steer so the body comes down at `to` (its z = the landing height)
::SoloBotAirSteer <- function(to, buttons) {
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	local tl = SoloFallTimeTo(o.z, v.z, to.z)
	local vdes = SoloFlat(to - o) * (1.0 / tl)
	SoloBotDriveWish(SoloAirWish(SoloFlat(v), vdes), buttons)
}

// Falling through a floor portal under a ceiling portal (an infinite fall): stay over `pos` (the portal's axis) for
// `secs` when nobody else drives - the old code zeroed the sideways speed on every pass; natively the air control has
// to hold the body there, or it drifts a little per pass until it falls out of the loop (tests/ift_jump)
::SOLO_HOLD_FUNNEL_NEAR <- 10.0   // u off a funnel's axis: near enough, let go (SoloDriveTick)
::SOLO_HOLD_FUNNEL_MIN <- 40.0    // u/s: a smaller push toward a funnel's axis is not pressed
::SoloBotHoldOver <- function(pos, secs) {
	SoloDrive.holdOver = pos; SoloDrive.holdUntil = Time() + secs
}

// A jump from the ground keeping the current horizontal speed (the walking tick after it may steer on)
::SoloBotNativeJump <- function(duck) {
	local bot = Solo.bot, v = bot.GetVelocity()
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

// Hold +duck for `secs`, then let go. The release is not a SoloLater: a new order (SoloBotStop -> SoloUseCancel) clears
// those, and a crouch-jump interrupted by a move ping left the bot crouching for good.
::SoloBotDuckUntil <- 0.0
// A step up to this far above the feet is cleared by a plain native jump (feet ~43u up at the top, tests/drive_measure);
// only a higher one needs the crouch-jump (feet ~60u). Was 30 by guess - mp_coop_catapult_1's 34u floor-portal step,
// an easy plain jump, got a crouch-jump.
::SOLO_DUCKJUMP_ABOVE <- 38.0
// A new order from the human (move ping, stop): stand up at once instead of waiting out the crouch-jump's timer
// (always sent: a duck left held some other way - before this fix, a move ping cancelled the release - is let go too)
::SoloBotDuckRelease <- function() {
	::SoloBotDuckUntil = 0.0
	SoloBotCmd("-duck")
}
::SoloBotDuckFor <- function(secs) {
	SoloBotCmd("+duck")
	local until = Time() + secs
	if (until > ::SoloBotDuckUntil) ::SoloBotDuckUntil = until
}

// First in the tick list: a tick that did not drive lets go (the previous tick's request is cleared here).
::SoloDriveTick <- function(t) {
	if (::SoloBotDuckUntil > 0.0 && t >= ::SoloBotDuckUntil) { ::SoloBotDuckUntil = 0.0; SoloBotCmd("-duck") }
	local d = SoloDrive
	if (!d.asked && t < d.holdUntil && d.holdOver != null && Solo.bot != null && Solo.bot.IsValid()) {
		local o = Solo.bot.GetOrigin(), v = Solo.bot.GetVelocity()
		local hold = null
		try { hold = SoloFunnelHolding(Solo.bot) } catch (e) {}
		if (hold == null) {
			local vdes = SoloFlat(d.holdOver - o) * 5.0
			if (vdes.Length() > SOLO_DRIVE_KEY) vdes = SoloNorm(vdes) * SOLO_DRIVE_KEY
			SoloBotDriveWish(SoloAirWish(Vector(v.x, v.y, 0), vdes), 0)
		}
		else {
			// In a funnel: onto the axis of the beam holding the body now, across the flow only, and let go once
			// nearly there. The beam itself takes the body the rest of the way. Holding the fixed point the old way
			// pressed W at full beam speed in a new direction every tick around the axis, against the flow too on a
			// level beam. The head spun and the body shook right after a change of funnels (mp_coop_tbeam_polarity2).
			local sg = hold.seg, f = sg.f, c = o + Vector(0, 0, 36)
			local off = sg.s + f * SoloDot(c - sg.s, f) - c
			off = SoloFlat(off - f * SoloDot(off, f))
			local vp = SoloFlat(v - f * SoloDot(v, f))
			local w = off * 5.0 - vp
			if (w.Length() > SOLO_DRIVE_KEY) w = SoloNorm(w) * SOLO_DRIVE_KEY
			if ((off.Length() < SOLO_HOLD_FUNNEL_NEAR && vp.Length() < 60.0) || w.Length() < SOLO_HOLD_FUNNEL_MIN) {
				d.fwd = 0.0; d.side = 0.0; d.buttons = 0; d.pitch = 999.0; SoloDriveSend(false)
			}
			else SoloBotDriveWish(w, 0)
		}
	}
	else if (!d.asked && t < d.brakeUntil && Solo.bot != null && Solo.bot.IsValid()) {
		local v = Solo.bot.GetVelocity()
		SoloBotDriveWish(SoloBrakeWish(Vector(v.x, v.y, 0)), 0)
	}
	// a held forward key (SoloBotHoldForward: runs where the view steers - long jumps, propulsion flings)
	else if (!d.asked && d.holdFwd) SoloBotDrive(SOLO_DRIVE_KEY, 0.0, 0, 999.0, 0.0)
	else if (!d.asked) { d.fwd = 0.0; d.side = 0.0; d.buttons = 0; d.pitch = 999.0; SoloDriveSend(false) }
	d.asked = false
}
Solo.tickFns.append(SoloDriveTick)

// ---- facing while walking ----
// The walk input is split along the usercmd's own view (SoloBotDriveWish, pitch 998), so where the head looks does not
// change the move: turning it is only for looks. A single "setang" every 0.3 s turned it in visible snaps, so the walk
// only names the yaw it wants (SoloBotFaceYaw, every tick) and this tick turns the head there a little per tick - eased
// toward the end, capped at SOLO_LOOK_RATE. Not inside a funnel (the beam moves the body along the real view, so that
// one turns at once, SoloBotDriveWish) nor while a shot or a laser owns the view. A turn made at once somewhere else
// (an aim, the face-off before a jump, a swap) is picked up from the real eye angles, so the head never turns back.
::SOLO_LOOK_RATE <- 540.0     // deg/s at most
::SOLO_LOOK_EASE <- 14.0      // 1/s: the part of the remaining turn taken per second, before the cap
::SOLO_LOOK_HOLD <- 0.25      // s: a wanted yaw not renewed for this long is dropped (the walk is over)
::SoloLook <- { want = null, wantT = -100.0, cur = null, sentT = -100.0, lastT = -100.0 }

::SoloBotFaceYaw <- function(yaw) {
	local l = SoloLook
	l.want = yaw; l.wantT = Time()
}
// b - a in (-180, 180]
::SoloYawDiff <- function(a, b) {
	local d = b - a
	while (d > 180.0) d -= 360.0
	while (d <= -180.0) d += 360.0
	return d
}
::SoloLookTick <- function(t) {
	local l = SoloLook, dt = t - l.lastT
	l.lastT = t
	if (l.want == null) return
	local bot = Solo.bot
	if (!Solo.ready || bot == null || !bot.IsValid() || t - l.wantT > SOLO_LOOK_HOLD || SoloBot.act != null ||
		SoloLaserHoldsView() || SoloBotInFunnel()) { l.want = null; l.cur = null; return }
	if (dt <= 0.0 || dt > 0.1) dt = 0.015
	// start from the real view after a pause or when something else turned the head (the eye tracker lags a tick or
	// two behind a setang: at most ~16 deg at the cap)
	local eye = SoloEyeAngles("bot").y
	if (l.cur == null || t - l.sentT > 0.1 || fabs(SoloYawDiff(l.cur, eye)) > 25.0) l.cur = eye
	local diff = SoloYawDiff(l.cur, l.want)
	if (fabs(diff) < 0.5) return
	local k = SOLO_LOOK_EASE * dt
	local step = diff * (k > 1.0 ? 1.0 : k), cap = SOLO_LOOK_RATE * dt
	if (step > cap) step = cap
	else if (step < -cap) step = -cap
	if (fabs(step) < 0.5) step = diff > 0 ? (diff < 0.5 ? diff : 0.5) : (diff > -0.5 ? diff : -0.5)
	l.cur += step
	l.sentT = t
	SoloServerCmd(format("cmd2 setang 0 %.2f 0", l.cur))   // (not SoloBotCmd: that ends this turn)
}
Solo.tickFns.append(SoloLookTick)
