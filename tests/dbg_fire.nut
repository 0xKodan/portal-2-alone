// Debug: which hook sees portal gun shots? (AddOutput RunScriptCode vs ConnectOutput; FirePortal input vs real +attack)
::D <- { stage = 0, until = 0.0, helpers = [] }
::DW <- function(t, s) { D.until = t + s; D.stage++ }
::DbgFired <- function(tag) { SoloLog("DBG fired: " + tag) }

::DStep <- function(t) {
	if (!Solo.ready || t < D.until) return
	switch (D.stage) {
	case 0:
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) D.helpers.append(h.GetOrigin())
		Solo.human.SetOrigin(Vector(-10241, -705, 0)); Solo.bot.SetOrigin(Vector(-10305, -705, 0))
		local g = null
		while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null) {
			local tag = g.tostring()
			EntFireByHandle(g, "AddOutput", "OnFiredPortal1 !self:RunScriptCode:DbgFired(\"addoutput1\"):0:-1", 0, null, null)
			EntFireByHandle(g, "AddOutput", "OnFiredPortal1 !self:RunScriptCode:printl(\"DBG-ADDOUT-PRINT\"):0:-1", 0, null, null)
			g.ValidateScriptScope()
			local sc = g.GetScriptScope()
			sc.DbgP1 <- function() { printl("[SOLO] DBG fired: connect1 gun=" + self) }
			sc.DbgP2 <- function() { printl("[SOLO] DBG fired: connect2 gun=" + self) }
			sc.DbgAny <- function() { printl("[SOLO] DBG fired: OnFired gun=" + self) }
			g.ConnectOutput("OnFiredPortal1", "DbgP1")
			g.ConnectOutput("OnFiredPortal2", "DbgP2")
			g.ConnectOutput("OnFired", "DbgAny")
			SoloLog("hooked " + g + " owner=" + g.GetOwner())
		}
		DW(t, 0.6); break
	case 1:
		local a = SoloVecAng(D.helpers[0] - Solo.bot.EyePosition())
		SoloServerCmd(format("cmd2 setang %.2f %.2f 0", a[0], a[1]))
		local b = SoloVecAng(D.helpers[1] - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", b[0], b[1]))
		DW(t, 0.4); break
	case 2: SoloLog("DBG -> bot FirePortal1 input"); EntFireByHandle(SoloGunOf(Solo.bot), "FirePortal1", "", 0, null, null); DW(t, 1.0); break
	case 3: SoloLog("DBG -> human +attack"); SoloServerCmd("+attack"); DW(t, 0.1); break
	case 4: SoloServerCmd("-attack"); DW(t, 1.0); break
	case 5: SoloLog("DBG -> human FirePortal2 input"); EntFireByHandle(SoloGunOf(Solo.human), "FirePortal2", "", 0, null, null); DW(t, 1.0); break
	case 6: SoloServerCmd("quit"); D.stage = 100; break
	}
}
Solo.tickFns.append(DStep)
