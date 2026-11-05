// Eye angle measurement. Player GetAngles() is not the view angle; logic_measure_movement in
// eye mode (MeasureType 1) copies the true eye angles onto an info_target we can read.
// One measurer per entity (human/bot). Targets are re-pointed after identity swaps (names swap).

::SoloEyesInit <- function() {
	foreach (role in ["human", "bot"]) {
		local tn = "solo_eye_" + role
		if (Entities.FindByName(null, tn) == null) {
			local e = Entities.CreateByClassname("info_target")
			e.__KeyValueFromString("targetname", tn)
			local mm = Entities.CreateByClassname("logic_measure_movement")
			mm.__KeyValueFromString("targetname", "solo_mm_" + role)
			mm.__KeyValueFromString("MeasureType", "1")
			EntFireByHandle(mm, "SetMeasureReference", "solo_mm_" + role, 0, null, null)
			EntFireByHandle(mm, "SetTargetReference", "solo_mm_" + role, 0, null, null)
			EntFireByHandle(mm, "SetTarget", tn, 0, null, null)
		}
	}
	SoloEyesRetarget()
}

// Players need a targetname for SetMeasureTarget; the game names them blue/red.
::SoloEyesRetarget <- function() {
	foreach (role in ["human", "bot"]) {
		local p = Solo[role]
		if (p.GetName() == "") p.__KeyValueFromString("targetname", p == Solo.human ? "blue" : "red")
		local mm = Entities.FindByName(null, "solo_mm_" + role)
		EntFireByHandle(mm, "SetMeasureTarget", p.GetName(), 0, null, null)
		EntFireByHandle(mm, "Enable", "", 0, null, null)
	}
}

// Eye angles of "human"/"bot" as a Vector(pitch, yaw, roll)
::SoloEyeAngles <- function(role) {
	local e = Entities.FindByName(null, "solo_eye_" + role)
	return e ? e.GetAngles() : Vector(0, 0, 0)
}
::SoloEyeDir <- function(role) {
	local a = SoloEyeAngles(role)
	return SoloAngVec(a.x, a.y)
}
