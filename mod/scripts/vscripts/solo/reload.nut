// Reload the mod's scripts in place, without reloading the map (debugging):  script_execute solo/reload
//
// Every file runs again, then the root table is put back the way the running game needs it:
//  - functions take the new code (the point of a reload); a map fix's hook (::SoloMapStraight = function...) too
//  - SOLO_* constants take the new values (tuning numbers)
//  - every other global is running state (::SoloBot, ::Solo, ::SoloSwapCount, ...): the old value is kept, and a
//    table only gains the fields the new code added
//  - Solo.tickFns is the new list: the old one holds the old tick functions, and appending again would run each
//    tick twice
// main.nut skips its one-off start-up (the tick timer, the view commands, a test script) while ::SoloReloading.
// Callbacks already stored inside running state (a move's onDone, a pending SoloLater) still run their old code.
if (!("Solo" in getroottable()) || !("tickFns" in Solo)) {
	printl("[SOLO] reload: the mod is not running on this map - nothing to reload")
} else {
	local root = getroottable(), before = {}
	foreach (k, v in root) before[k] <- v
	::SoloReloading <- true
	local failed = null
	try { IncludeScript("solo/main") } catch (e) { failed = e }
	::SoloReloading = false

	local isFn = function(v) { local ty = typeof v; return ty == "function" || ty == "native function" }
	local newTicks = Solo.tickFns
	local fns = 0, kept = 0, added = 0, restore = []
	foreach (k, v in root) {
		if (!(k in before)) { added++; continue }
		local old = before[k]
		if (old == v) continue
		if (isFn(v) && (old == null || isFn(old))) { fns++; continue }
		if (typeof k == "string" && k.find("SOLO_") == 0) continue
		restore.append([k, old, v])
	}
	foreach (r in restore) {
		local k = r[0], old = r[1], v = r[2]
		if (typeof old == "table" && typeof v == "table")
			foreach (f, fv in v) if (!(f in old)) old[f] <- fv
		root[k] = old
		kept++
	}
	Solo.tickFns = newTicks
	if (Solo.ready) {
		try { SoloEntFloorFresh() } catch (e) {}
		try { SoloRefreshHazards() } catch (e) {}
	}
	if (failed != null) printl("[SOLO] reload: main.nut threw: " + failed)
	SoloLog(format("reload: %d functions replaced, %d running states kept, %d new globals, %d ticks, build %d", fns, kept, added, newTicks.len(), SOLO_BUILD))
	SoloHud("스크립트 다시 불러옴", 1.5)
}
