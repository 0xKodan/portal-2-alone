// Hint data for mp_coop_laser_crusher (format: solo/hint.nut). Draft from the map's entities and the Portal Wiki
// walkthrough, not played yet: the portal walls have no ping (no point known).
//
// The button drops a reflection cube. The laser (turretLaser_laser_1) drives three catchers: (2720,-592) raises
// crusher 1, (3056,-1152) lifts the platforms out of the goo, (2496,-1680) raises crusher 2. One player gets through
// the crusher corridor behind the glass (x 2880 .. 3008) and opens a portal back for the other.
// The exit hall: the airlock team trigger (*1), x 1792 .. 2048, y -1376 .. -1008.

local BUTTON = { cls = "prop_button", at = Vector(1904, -848, 0) }
local CATCH1 = { at = { cls = "prop_laser_catcher", at = Vector(2720, -592, 32) } }
local CATCHP = { at = { cls = "prop_laser_catcher", at = Vector(3056, -1152, 32) } }
local CATCH2 = { at = { cls = "prop_laser_catcher", at = Vector(2496, -1680, 32) } }
local EMITTER = { at = { cls = "env_portal_laser", at = Vector(2448, -1136, -48) } }
local CRUSH1 = { at = Vector(2944, -736, 0) }
local CRUSH2 = { at = Vector(2944, -1536, 0) }
local PAST1 = [Vector(2870, -1470, -40), Vector(3020, -805, 300)]
local PAST2 = [Vector(2870, -1900, -40), Vector(3020, -1605, 300)]
local EXIT = [Vector(1790, -1380, -40), Vector(2100, -1000, 300)]
local EXIT_PING = { at = Vector(1808, -1216, 64) }

::SOLO_HINT_DATA <- {
	steps = [
		{ id = "cube", done = { fired = BUTTON, output = "OnPressed" }, hints = [
			{ say = [["이 버튼을 누르면 큐브가 나올 것 같아요.", "I think pressing this button gives us a cube."]], ping = { at = BUTTON, off = Vector(0, 0, 64) } }
		] }
		{ id = "crusher1", done = { ever = { any = [{ area = PAST1, who = "any" }, { area = PAST2, who = "any" }, { area = EXIT, who = "any" }] } }, hints = [
			{ say = [["이 수용기에 레이저를 보내면 첫 번째 분쇄기가 올라가요.", "Sending the laser into this catcher raises the first crusher."]], ping = CATCH1 }
			{ say = [["큐브를 레이저 위에 두고 이 수용기를 향하게 해 보세요.", "Put the cube on the laser and turn it toward this catcher."]], ping = [EMITTER, CATCH1] }
			{ say = [["분쇄기가 올라가 있는 동안 그 밑으로 지나가세요.", "Go under the crusher while it's up."]], ping = CRUSH1 }
		] }
		{ id = "crusher2", done = { ever = { any = [{ area = PAST2, who = "any" }, { area = EXIT, who = "any" }] } }, hints = [
			{ say = [["이 수용기에 레이저를 보내면 산성 물에서 발판이 올라와요.", "Sending the laser into this catcher lifts platforms out of the goo."]], ping = CATCHP }
			{ say = [["발판이 분쇄기보다 높이 올라오면 레이저를 이 수용기로 돌려 주세요.", "Once a platform is higher than the crusher, turn the laser to this catcher."]], ping = CATCH2 }
			{ say = [["두 번째 분쇄기가 올라가면 바로 지나가세요.", "Go through as soon as the second crusher is up."]], ping = CRUSH2 }
		] }
		{ id = "together", done = { all = [{ ever = { area = EXIT, who = "human" } }, { ever = { area = EXIT, who = "bot" } }] }, hints = [
			{ say = [["출구 문 옆 패널에 포탈을 열 수 있어요.", "You can open a portal on the panels by the exit door."]], ping = EXIT_PING }
			{ say = [["여기에 포탈을 열어서 저도 갈 수 있게 해주세요.", "Open a portal here so I can come too."]], ping = EXIT_PING,
				alts = [{ when = { not = { ever = { any = [{ area = PAST2, who = "human" }, { area = EXIT, who = "human" }] } } },
					say = [["여기에 포탈을 열어서 이쪽으로 오세요.", "Open a portal here and come over to me."]] }] }
		] }
	]
}
