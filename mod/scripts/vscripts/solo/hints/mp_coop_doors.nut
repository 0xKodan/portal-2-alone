// Hint data for mp_coop_doors (format: solo/hint.nut). From report 54: ping 1 = the first button, ping 2 = the
// button of the exit door, ping 3 = the portal wall in the narrow room past the exit door.
//
// Rooms (from the map's triggers):
//   past door 2 - the room behind the first door (trigger *10, the partner view hint)
//   past door 1 - the narrow room past the exit door, from its doorway trigger (*13) a bit into the room
//   lift        - the airlock team trigger (*5)
//
// Either one may go first through a door. A step is done once either one is past it; the next step's hints read
// differently (alts) when the bot went ahead and the human is still behind.

local B1 = { cls = "prop_floor_button", at = Vector(-9728, -864, 3) }
local B2 = { cls = "prop_floor_button", at = Vector(-10112, -960, 3) }
local ROOM2 = [Vector(-10176, -448, -32), Vector(-9608, -192, 200)]
local NARROW = [Vector(-10208, -700, -32), Vector(-10072, -548, 200)]
local LIFT = [Vector(-10401, -1032, -32), Vector(-10216, -840, 200)]
local BOT_AHEAD2 = { not = { ever = { area = ROOM2, who = "human" } } }
local HUMAN_PAST1 = { ever = { any = [{ area = NARROW, who = "human" }, { area = LIFT, who = "human" }] } }
local BOT_PAST1 = { ever = { any = [{ area = NARROW, who = "bot" }, { area = LIFT, who = "bot" }] } }

::SOLO_HINT_DATA <- {
	steps = [
		{ id = "door2", done = { ever = { area = ROOM2, who = "any" } }, hints = [
			{ say = [["이 버튼이 문을 열 수 있을 것 같아요.", "I think this button can open the door."]],
				ping = { at = B1 }, skip = { fired = B1, output = "OnPressed" } }
			{ say = [["제가 이 버튼을 누르고 있을 수 있어요.", "I can hold this button down."]], ping = { at = B1 } }
			{ say = [["제가 이 버튼을 누르면 반대쪽 방으로 이동하세요.", "When I press this button, go over to the other room."]], ping = { at = B1 } }
		] }
		{ id = "door1", done = { any = [HUMAN_PAST1, BOT_PAST1] }, hints = [
			{ say = [["이 버튼이 출구 쪽 문을 열 수 있을 것 같아요.", "I think this button can open the door to the exit."]],
				ping = { at = B2 }, skip = { fired = B2, output = "OnPressed" } }
			{ say = [["제가 이 버튼을 누르고 있을 수 있어요.", "I can hold this button down."]], ping = { at = B2 },
				alts = [{ when = BOT_AHEAD2, say = [["이 버튼을 누르고 계시면 제가 지나갈 수 있어요.", "If you hold this button down, I can get through."]] }] }
			{ say = [["제가 이 버튼을 누르면 출구 쪽으로 이동하세요.", "When I press this button, head over to the exit."]], ping = { at = B2 },
				alts = [{ when = BOT_AHEAD2, say = [["이 버튼을 누르고 계시면 제가 출구 쪽으로 갈게요.", "Hold this button down and I'll head over to the exit."]] }] }
		] }
		{ id = "portal", done = { all = [HUMAN_PAST1, BOT_PAST1] }, hints = [
			{ say = [["여기에 포탈을 열 수 있어요.", "You can open a portal here."]],
				ping = { at = Vector(-10273.3, -544, 62), normal = Vector(0, -1, 0) } }
			{ say = [["여기에 포탈을 열어서 저도 갈 수 있게 해주세요.", "Open a portal here so I can come too."]],
				ping = { at = Vector(-10273.3, -544, 62), normal = Vector(0, -1, 0) },
				alts = [{ when = { not = HUMAN_PAST1 }, say = [["여기에 포탈을 열어서 이쪽으로 오세요.", "Open a portal here and come over to me."]] }] }
		] }
	]
}
