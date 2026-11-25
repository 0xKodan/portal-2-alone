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
