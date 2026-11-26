// The return catwalk and stairs are solid static models, outside VScript's world-brush floor trace.
::SoloPaintRedirectFloor <- function(minX, maxX, minY, maxY, lowZ, highZ) {
	local c = Vector((minX + maxX) * 0.5, (minY + maxY) * 0.5, (lowZ + highZ) * 0.5)
	local pts = [Vector(minX, minY, lowZ), Vector(maxX, minY, lowZ),
		Vector(maxX, maxY, highZ), Vector(minX, maxY, highZ)]
	return { c = c, n = SoloNorm(Vector(0, lowZ - highZ, maxY - minY)), pts = pts,
		minx = minX, maxx = maxX, miny = minY, maxy = maxY, zmin = lowZ, zmax = highZ }
}

SoloEntFloor.mapFaces.append(SoloPaintRedirectFloor(1186, 1374, -358, -298, -132, -132))
SoloEntFloor.mapFaces.append(SoloPaintRedirectFloor(1314, 1374, -328, -128, -132, -132))
SoloEntFloor.mapFaces.append(SoloPaintRedirectFloor(1314, 1374, -128, 128, -132, -4))

// Seed the descent into the two deep islands, which are outside the ordinary leap grid.
// The search still checks the live paint, flight arcs, beam, exit and remaining walk.
::SoloMapGelDescent = function(from, goal) {
	if (from.x < -264 || from.x > 0 || from.y < -264 || from.y > 576 || fabs(from.z - 128) > 24) return null
	if (goal.x < 1250 || goal.y < 128 || goal.y > 640 || fabs(goal.z) > 24) return null
	return {
		lip = Vector(-12, 396, 128),
		landings = [Vector(244, 396, -384), Vector(796, 396, -578)],
		// Approach the beam past the folding ramps, then ride it to the lower catwalk.
		boardNear = Vector(1216, 218, -67),
		catwalk = { exit = Vector(1344, -328, -132), centre = Vector(1216, -328, -132) }
	}
}
