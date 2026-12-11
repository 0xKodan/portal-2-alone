// Hint data for mp_coop_teambts (format: solo/hint.nut). Draft from the map's entities and the Portal Wiki walkthrough,
// not played yet: the portal walls have no ping (no point known).
//
// From the catwalk, portal into the bright room. Two circuit breakers pulled together (coopman_turret_door1) open the
// disc door for a moment; a portal through it reaches the disc; the disc goes into the player (loader_door).
// Inside: west of the catwalk area (trigger_respawn_disk *5 starts at x 1088).

local INSIDE = [Vector(540, -3460, 5600), Vector(1088, -2900, 5900)]
local PLAYER = { at = Vector(1163, -3051, 5700) }
local LEVERS = [{ at = Vector(914, -3208, 5700) }, { at = Vector(911, -3000, 5700) }]
local DOOR = { at = Vector(561, -3132, 5700) }
local DISC = { at = Vector(651, -3349, 5680) }

::SOLO_HINT_DATA <- {
	steps = [
		{ id = "inside", done = { ever = { area = INSIDE, who = "any" } }, hints = [
			{ say = [["벽 너머 밝은 방으로 들어가야 할 것 같아요.", "I think we need to get into the bright room past the wall."]], ping = PLAYER }
			{ say = [["앞쪽 벽에 포탈을 열고, 다른 포탈은 저 밝은 방 안에 열어 보세요.", "Open a portal on the wall ahead and the other one inside that bright room."]], ping = PLAYER }
		] }
		{ id = "breakers", done = { fired = "coopman_turret_door1", output = "OnChangeToAllTrue" }, hints = [
			{ say = [["이 차단기 두 개를 동시에 당겨야 할 것 같아요.", "I think both of these breakers have to be pulled at the same time."]], ping = LEVERS }
			{ say = [["행동 쌓기 기능을 이용해보세요.", "Try stacking actions."]], ping = LEVERS }
			{ say = [["행동 쌓기를 켠 후, 차단기 두 개를 모두 쌓아주세요.", "Turn on action stacking, then stack both breakers."]], ping = LEVERS }
		] }
		{ id = "disc", done = { fired = "loader_door", output = "OnFullyOpen" }, hints = [
			{ say = [["문이 열려 있는 동안 문 너머에 포탈을 열어 보세요.", "While the door is open, open a portal past it."]], ping = DOOR }
			{ say = [["문 너머 포탈로 들어가서 디스크를 가져오세요.", "Go through that portal and get the disc."]], ping = DISC }
			{ say = [["디스크를 이 기계에 넣어 주세요.", "Put the disc into this machine."]], ping = PLAYER }
		] }
	]
}
