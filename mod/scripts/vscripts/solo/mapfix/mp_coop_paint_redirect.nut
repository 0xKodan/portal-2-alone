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
		// Try the usual landing first, then look farther along each platform for live paint.
		landings = [
			[Vector(244, 396, -384), Vector(244, 368, -384), Vector(244, 424, -384),
				Vector(244, 328, -384), Vector(244, 456, -384), Vector(244, 288, -384),
				Vector(244, 248, -384), Vector(244, 520, -384), Vector(244, 568, -384),
				Vector(284, 328, -384), Vector(224, 328, -384), Vector(284, 424, -384)],
			[Vector(796, 396, -578), Vector(760, 396, -578), Vector(796, 348, -578),
				Vector(760, 348, -578), Vector(796, 444, -578), Vector(760, 444, -578),
				Vector(796, 300, -578), Vector(760, 300, -578), Vector(796, 252, -578),
				Vector(760, 252, -578), Vector(796, 544, -578), Vector(760, 588, -578)]
		],
		// Approach the beam past the folding ramps, then ride it to the lower catwalk.
		boardNear = Vector(1216, 218, -67),
		catwalk = { exit = Vector(1344, -328, -132), centre = Vector(1216, -328, -132) }
	}
}
