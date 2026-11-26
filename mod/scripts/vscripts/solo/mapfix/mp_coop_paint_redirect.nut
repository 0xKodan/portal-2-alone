// Seed the descent into the two deep islands, which are outside the ordinary leap grid.
// The search still checks the live paint, flight arcs, beam, exit and remaining walk.
::SoloMapGelDescent = function(from, goal) {
	if (from.x < -264 || from.x > 0 || from.y < -264 || from.y > 576 || fabs(from.z - 128) > 24) return null
	if (goal.x < 1250 || goal.y < 128 || goal.y > 640 || fabs(goal.z) > 24) return null
	return {
		lip = Vector(-12, 396, 128),
		landings = [Vector(244, 396, -384), Vector(796, 396, -578)],
		// Approach the beam past the folding ramps, then use the fixed end of the walk.
		boardNear = Vector(1216, 218, -67),
		exitHop = Vector(1316, 184, 0)
	}
}
