// Hint data for mp_coop_race_2 (format: solo/hint.nut). From report 55: ping 1 = the button of the panel door, ping 4 =
// the portal wall past the door, pings 5-8 = the four timer buttons (race_buttons). Pings 2-3 (walls on the start side)
// are left out on purpose.
//
// Past the door: everything east of the partner view trigger (*9, x -1216 .. -1104), on to the exit.

local B1 = { cls = "prop_button", at = Vector(-1792, 64, -56) }
local UP = Vector(0, 0, 64)
local EAST = [Vector(-1216, -1000, -100), Vector(1000, 300, 400)]
local WALL = { at = Vector(-1230, -411.5, -3), normal = Vector(1, 0, 0) }
local BUTTONS = [
	{ at = { cls = "prop_button", at = Vector(64, -224, -56) }, off = UP }
	{ at = { cls = "prop_button", at = Vector(64, -544, -56) }, off = UP }
	{ at = { cls = "prop_button", at = Vector(704, -545, 200) }, off = UP }
	{ at = { cls = "prop_button", at = Vector(704, -224, 200) }, off = UP }
]

::SOLO_HINT_DATA <- {
	steps = [
		// done once either one is past the door (the one who went first decides how the next step reads)
		{ id = "door", done = { ever = { area = EAST, who = "any" } }, hints = [
			{ say = [["이 버튼을 누르면 문이 열릴 것 같아요.", "I think pressing this button will open the door."]],
				ping = { at = B1, off = UP }, skip = { fired = B1, output = "OnPressed" } }
			{ say = [["제가 이 버튼을 누를 수 있어요.", "I can press this button."]], ping = { at = B1, off = UP } }
			{ say = [["제가 이 버튼을 누르면 저 문 너머로 지나가세요.", "When I press this button, go through that door."]], ping = { at = B1, off = UP } }
		] }
		{ id = "portal", done = { all = [{ ever = { area = EAST, who = "human" } }, { ever = { area = EAST, who = "bot" } }] }, hints = [
			{ say = [["여기 포탈을 열 수 있어요.", "You can open a portal here."]], ping = WALL }
			{ say = [["여기 포탈을 열어서 저도 갈 수 있게 해주세요.", "Open a portal here so I can come too."]], ping = WALL,
				alts = [{ when = { not = { ever = { area = EAST, who = "human" } } },
					say = [["여기 포탈을 열어서 이쪽으로 오세요.", "Open a portal here and come over to me."]] }] }
		] }
		{ id = "buttons", done = { fired = "@exit_door", output = "OnOpen" }, hints = [
			{ say = [["버튼 4개를 동시에 눌러야 해요.", "All four buttons have to be pressed at the same time."]], ping = BUTTONS }
			{ say = [["행동 쌓기 기능을 이용해보세요.", "Try stacking actions."]], ping = BUTTONS }
			{ say = [["행동 쌓기를 켠 후, 눌러야 하는 버튼들을 모두 쌓아주세요.", "Turn on action stacking, then stack every button that needs pressing."]], ping = BUTTONS }
		] }
	]
}
