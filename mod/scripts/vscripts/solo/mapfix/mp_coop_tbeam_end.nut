// The ledge below the western catwalk leads into an upright turret's line of fire.
// The ordinary floor probes saw a walkable shortcut down this ledge and into the shaft.
::SoloPathMapHazards = function(hazards) {
	local turret = Entities.FindByName(null, "turretbox_shaft5-turret")
	if (turret == null || turret.GetUpVector().z < 0.65 || turret.GetHealth() <= 0) return
	hazards.append({ mins = Vector(350, 1360, -160), maxs = Vector(520, 1512, 320) })
}
