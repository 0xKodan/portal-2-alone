// Bot chat briefings: the bot (always split-screen slot 2) says short status lines in the chat.
// "cmd2 say" makes the second split-screen player speak, so the line carries its name and team colour.

// Chat name of the bot. The trailing space is deliberate: the game drops the last character of a
// Korean name ("동행 봇" showed as "동행 "), so the space is what gets cut.
::SOLO_CHAT_NAME <- "동행 봇 "
// Seconds before the same message key may be said again (a replanning loop must not flood the chat).
::SOLO_CHAT_COOLDOWN <- 4.0

::SoloChatLast <- {}

::SoloChatSetName <- function() {
	SoloServerCmd("name2 \"" + SOLO_CHAT_NAME + "\"")
}

// Quotes and semicolons would break out of the console command, so they are replaced.
// (find/slice keep the UTF-8 bytes of Korean text intact.)
::SoloChatReplace <- function(text, from, to) {
	local out = ""
	local i = 0
	local j
	while ((j = text.find(from, i)) != null) {
		out += text.slice(i, j) + to
		i = j + from.len()
	}
	return out + text.slice(i)
}

::SoloChatClean <- function(text) {
	return SoloChatReplace(SoloChatReplace(text, "\"", "'"), ";", ",")
}

// Say a line now, no cooldown.
::SoloSay <- function(text) {
	text = SoloChatClean(text)
	SoloLog("chat: " + text)
	SoloServerCmd("cmd2 say \"" + text + "\"")
}

// Say a line under a key; the same key is quiet for SOLO_CHAT_COOLDOWN seconds.
::SoloBrief <- function(key, text) {
	local t = Time()
	if (key in SoloChatLast && t - SoloChatLast[key] < SOLO_CHAT_COOLDOWN) return
	SoloChatLast[key] <- t
	SoloSay(text)
}

SoloChatSetName()
