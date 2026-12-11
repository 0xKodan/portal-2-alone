// A failed walk that is one step of a bigger order says nothing while the order goes on (bot.nut SoloBotMoveFail):
// only the order's own give-up line, or the walk's line when the order stops there without one.
::CF <- { stage = 0, until = 0.0, said = 0.0 }
::CFW <- function(t, s) { CF.until = t + s; CF.stage++ }
// a fake walk with `onDone`, failed at once ("blocked")
::CFFail <- function(onDone) {
	SoloBot.move = { target = Solo.bot.GetOrigin(), goal = null, onDone = onDone }
	CF.said = ::SoloChatAnyT
	SoloBotMoveFail("blocked", "")
}
::CFStep <- function(t) {
	if (!Solo.ready || t < CF.until) return
	if (CF.stage < 100 && Time() > 150) { SoloTest(false, "chat_fail_watchdog", "stage " + CF.stage); SoloServerCmd("quit"); CF.stage = 100; return }
	switch (CF.stage) {
	case 0:
		if (!SoloSettled()) return
		// the order stops without a line: the walk's line is said
		CFFail(function(ok) {})
		SoloTest(::SoloChatAnyT != CF.said, "chat_fail_order_stops", "")
		CFW(t, 1.5); break
	case 1:
		// the order goes on (a deferred walk): quiet
		CFFail(function(ok) { SoloBot.pending = { dest = Solo.bot.GetOrigin(), tail = null, onDone = null } })
		SoloTest(::SoloChatAnyT == CF.said, "chat_fail_order_goes_on", "")
		SoloBot.pending = null
		CFW(t, 1.5); break
	case 2:
		// the order gives up with its own line: that one only
		::CFOwn <- false
		CFFail(function(ok) { SoloBrief("no_fire_spot"); ::CFOwn = true })
		SoloTest(::CFOwn && ::SoloChatAnyT != CF.said, "chat_fail_order_own_line", "")
		CFW(t, 1.5); break
	case 3:
		// a plain walk (no order above it): said at once
		CFFail(null)
		SoloTest(::SoloChatAnyT != CF.said, "chat_fail_plain_walk", "")
		CFW(t, 1.5); break
	case 4:
		// the same line again right after the gap: said again (no per-line cooldown any more)
		CFFail(null)
		SoloTest(::SoloChatAnyT != CF.said, "chat_fail_same_line_again", "")
		CFW(t, 0.5); break
	case 5: SoloServerCmd("quit"); CF.stage = 100; break
	}
}
Solo.tickFns.append(CFStep)
