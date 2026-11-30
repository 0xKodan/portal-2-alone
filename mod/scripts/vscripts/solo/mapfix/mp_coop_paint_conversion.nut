// The broken disassemblers (disassembler_dropper_props: item_dropper.mdl hung upside down) open their trap doors
// 11 s after both breaker levers are pulled (disassembler_start_relay -> SetAnimation item_dropper_open). A move
// ping on one then means "drop down its hole". The plain "stand on it" went to the model's GetCenter - 20u off the
// hole's middle (the bounding box of the flipped model) - and the bot stopped there with its body over the rim.
::SoloDisassemblerOpen <- false
::SoloDisassemblerOpened <- function() {
	::SoloDisassemblerOpen = true
	SoloLog("disassembler trap doors open")
}
EntFire("disassembler_start_relay", "AddOutput", "OnTrigger !self:RunScriptCode:SoloDisassemblerOpened():12:1")

::SoloDisassemblerIsOpen <- function(e) {
	if (::SoloDisassemblerOpen) return true
	// (opened before this script was loaded, e.g. a script reload: ask the model what it plays)
	try { if (e.GetSequence() == e.LookupSequence("item_dropper_open")) return true } catch (x) {}
	return false
}

::SoloMapFloorButtonMove <- function(ent, goal) {
	if (ent.GetName() != "disassembler_dropper_props" || !SoloDisassemblerIsOpen(ent)) return false
	local o = ent.GetOrigin(), rimZ = goal.z
	// a floor beside the hole, then straight across the hole's middle: the drop waypoint walks on past it until the
	// body falls, and steers the fall onto the middle. The station around the hole (assembly_station_nofloor, a
	// prop our traces don't see) is open only toward +y, the way in from its doors - that side first
	local toBot = SoloNorm(SoloFlat(Solo.bot.GetOrigin() - o))
	if (toBot.Length() < 0.5) toBot = Vector(0, 1, 0)
	local entry = null
	foreach (dist in [64.0, 80.0, 96.0, 112.0]) {
		foreach (d in [Vector(0, 1, 0), toBot]) {
			local c = o + d * dist
			local f = SoloFindFloor(c.x, c.y, rimZ + 24, rimZ - 24)
			if (f != null && SoloClearBetween(f, Vector(o.x, o.y, f.z), 0)) { entry = f; break }
		}
		if (entry != null) break
	}
	if (entry == null) return false
	local bottom = SoloFindFloor(o.x, o.y, rimZ - 32, rimZ - 4000)
	if (bottom == null) bottom = Vector(o.x, o.y, rimZ - 400)
	SoloLog("move ping on open disassembler " + ent + " -> drop down its hole from " + SoloVecStr(entry) + " to " + SoloVecStr(bottom))
	::SoloReplanBudget = 1; SoloBot.ledgeTries <- 0
	SoloBotGoToThen(entry, [{ pos = bottom, type = "drop", portal = null }], null)
	SoloHud("봇: 분해기 구멍으로 내려가기", 1.0)
	return true
}
