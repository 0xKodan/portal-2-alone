// The top catwalk's side rail is a solid static prop, invisible to VScript TraceLine.
// Leave the opening to the stairs at x=128 clear and let a bot already touching
// the rail at x=150.5 move back toward the center.
::SoloPathMapObstacles = function(boxes) {
	boxes.append({ o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
		mins = Vector(152, -784, 1024), maxs = Vector(184, -704, 1080) })
}

// From the lower floor, the straight line to the first upper shelf runs into its front wall.
// Prioritize the approach behind the ramp. The normal search still samples the paint and checks
// the run, the flight and the landing before adding a propulsion edge.
::SoloMapPathGuide = function(from, goal) {
	if (fabs(from.z - 896) > 32 || fabs(goal.z - 1024) > 32) return null
	if (goal.x < -32 || goal.x > 288 || goal.y < -640 || goal.y > -320) return null
	local runway = Vector(128, 900, 896)
	local lip = Vector(128, 452, 1022)
	local cost = (runway - lip).Length() * 0.65 + (goal - lip).Length() * SOLO_WALK_SPEED / SOLO_PROPULSION_MAX + 60.0
	return { pos = runway, cost = cost }
}

// The lower crusher lanes start above the floor under the angled panels. The normal walking
// portal edge lands on that lower floor; take the angled exit at speed and use the real landing.
::SoloMapFloorButtonMove <- function(button, goal) {
	local name = button.GetName()
	if (name != "button_1" && name != "button_2") return false
	if (Solo.bot.GetOrigin().x > -450) return false
	foreach (exit, info in SoloPortal.info) {
		if (!info.open || !exit.IsValid()) continue
		local p = exit.GetOrigin(), n = exit.GetForwardVector()
		if (p.x > -700 || fabs(p.y - goal.y) > 60 || n.x < 0.7 || n.z < 0.35 || n.z > 0.75) continue
		local entry = SoloPortalOfGroup(info.group, 1 - info.idx)
		if (entry == null || !entry.IsValid() || !SoloPortalOpen(entry) || fabs(entry.GetForwardVector().z) >= 0.5) continue
		SoloBotStop()
		SoloLog("propulsion: button route via " + entry + " -> " + exit)
		SoloBotEnterPortal(entry, function(ok) : (goal) {
			if (ok) SoloFling.s = { phase = "coast", t0 = Time(), goal = goal }
		})
		return true
	}
	return false
}
