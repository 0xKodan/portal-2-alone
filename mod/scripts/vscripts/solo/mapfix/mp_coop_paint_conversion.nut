// The broken disassemblers (disassembler_dropper_props: item_dropper.mdl hung upside down) open their trap doors
// 11 s after both breaker levers are pulled (disassembler_start_relay -> SetAnimation item_dropper_open). A move
// ping on one then means "drop down its hole". The plain "stand on it" went to the model's GetCenter - 20u off the
// hole's middle (the bounding box of the flipped model) - and the bot stopped there with its body over the rim.
::SoloDisassemblerOpen <- false
::SoloDisassemblerOpened <- function() {
	::SoloDisassemblerOpen = true
	SoloLog("disassembler trap doors open")
	// standing on one when it opened, waiting to go down (pinged during the 11 s): go down now
	if (Solo.bot == null || SoloBot.move != null) return
	local b = Solo.bot.GetOrigin(), e = null
	while ((e = Entities.FindByName(e, "disassembler_dropper_props")) != null) {
		local o = e.GetOrigin()
		if (SoloFlat(b - o).Length() < 56 && b.z > o.z && b.z - o.z < 96) { SoloDisassemblerGo(e, b.z); return }
	}
}
EntFire("disassembler_start_relay", "AddOutput", "OnTrigger !self:RunScriptCode:SoloDisassemblerOpened():12:1")

::SoloDisassemblerIsOpen <- function(e) {
	if (::SoloDisassemblerOpen) return true
	// (opened before this script was loaded, e.g. a script reload: ask the model what it plays)
	try { if (e.GetSequence() == e.LookupSequence("item_dropper_open")) return true } catch (x) {}
	return false
}

::SoloMapFloorButtonMove <- function(ent, goal) {
	if (ent.GetName() != "disassembler_dropper_props") return false
	return SoloDisassemblerGo(ent, goal.z)
}

// Closed: stand right on the hole's middle (it drops the body when it opens - a body 16u off the middle hung on the
// rim). Open: down the hole. The middle is the model's origin, not its GetCenter (20u off: the flipped model's box).
::SoloDisassemblerGo <- function(ent, rimZ) {
	local o = ent.GetOrigin(), open = SoloDisassemblerIsOpen(ent)
	local mid = Vector(o.x, o.y, rimZ)
	local last = open ? { pos = SoloFindFloor(o.x, o.y, rimZ - 32, rimZ - 4000), type = "drop", portal = null }
		: { pos = mid, type = "walk", portal = null, arrive = 3.0 }
	if (last.pos == null) last.pos = Vector(o.x, o.y, rimZ - 400)
	local b = Solo.bot.GetOrigin()
	::SoloReplanBudget = 1; SoloBot.ledgeTries <- 0
	SoloHud(open ? "봇: 분해기 구멍으로 내려가기" : "봇: 분해기 가운데에 서기", 1.0)
	// already on it: straight there
	if (SoloFlat(b - o).Length() < 56 && fabs(b.z - rimZ) < 24) {
		SoloLog("disassembler " + ent + (open ? " open" : " closed") + ": from on top to " + SoloVecStr(last.pos))
		SoloPathCancel()
		SoloBot.pending = null
		SoloBotFollow([{ pos = b, type = "walk", portal = null }, last], last.pos, null)
		return true
	}
	// a floor beside the hole, then straight to its middle (open: the drop waypoint walks on past it until the body
	// falls, and steers the fall onto the middle). The station around the hole (assembly_station_nofloor, a prop our
	// traces don't see) is open only toward +y, the way in from its doors - that side first
	local toBot = SoloNorm(SoloFlat(b - o))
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
	SoloLog("disassembler " + ent + (open ? " open" : " closed") + ": via " + SoloVecStr(entry) + " to " + SoloVecStr(last.pos))
	SoloBotGoToThen(entry, [last], null)
	return true
}
