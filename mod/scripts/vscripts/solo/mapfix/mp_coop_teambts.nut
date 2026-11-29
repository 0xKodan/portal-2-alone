// The hanging walkway at x=1920 (static props, invisible to VScript TraceLine) has a 70u gap in its west railing at
// y=-3520 (hanging_walkway_128c, rotated 180: rail at x=1878..1880, gap y=-3555..-3485, read from its .phy), facing
// the pillar whose east side takes portals (centre y=-3504). Centred on that portal the body clears the gap's north
// post by only 3u, and the bot scraped it walking in. The two posts as obstacles - grown by the body plus a margin
// across the lane, by a little less along it (the walkway itself stays open) - make the portal lane
// (SoloPathPortalLanes) keep a few units off the post.
::SoloPathMapObstacles = function(boxes) {
	foreach (y in [[-3485, -3456], [-3584, -3555]])
		boxes.append({ o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
			mins = Vector(1878 - 14, y[0] - 20, 5860), maxs = Vector(1880 + 14, y[1] + 20, 5940) })
}
