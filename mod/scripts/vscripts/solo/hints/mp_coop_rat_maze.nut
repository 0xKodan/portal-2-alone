// Hint data for mp_coop_rat_maze (format: solo/hint.nut). Draft from the map's entities and the Portal Wiki walkthrough,
// not played yet: the portal walls have no ping (no point known).
//
// One player goes into the maze (top left), the other steps on the two floor buttons that move the blocks in it
// (level_counter, RatCrusher). The reflection cube waits at the bottom left end of the maze; with it, the laser
// (new_laser) has to reach the catcher, which opens the exit door.
// Maze: the crush trigger (*8) spans it, x -928 .. -32, y 496 .. 592.

local MAZE = [Vector(-930, 480, -700), Vector(-30, 610, -250)]
local CUBE_END = [Vector(-930, 480, -660), Vector(-790, 610, -560)]
local BUTTONS = [
	{ at = { cls = "prop_floor_button", at = Vector(-448, 32, -640) } }
	{ at = { cls = "prop_floor_button", at = Vector(-640, 32, -640) } }
]
local CUBE = { at = { cls = "prop_weighted_cube", at = Vector(-864, 544, -624), r = 2000 } }
local ENTRY = { at = Vector(-864, 544, -320) }
local EMITTER = { at = { cls = "env_portal_laser", at = Vector(-160, -224, -272) } }
local CATCHER = { at = { cls = "prop_laser_catcher", at = Vector(368, -224, -448) } }
local BOT_IN_MAZE = { not = { ever = { area = MAZE, who = "human" } } }

::SOLO_HINT_DATA <- {
	steps = [
		{ id = "into", done = { ever = { area = MAZE, who = "any" } }, hints = [
			{ say = [["저 미로 안으로 들어가야 할 것 같아요.", "I think one of us has to get into that maze."]], ping = ENTRY }
			{ say = [["미로 입구 쪽 벽과 이쪽 패널에 포탈을 열면 들어갈 수 있어요.", "Open portals by the maze entrance and on a panel over here to get in."]], ping = ENTRY }
		] }
		{ id = "maze", done = { ever = { area = CUBE_END, who = "any" } }, hints = [
			{ say = [["미로 끝에 있는 큐브를 가져와야 할 것 같아요.", "I think we need the cube at the end of the maze."]], ping = CUBE }
			{ say = [["이 버튼 두 개가 미로 안의 블록을 움직여요.", "These two buttons move the blocks in the maze."]], ping = BUTTONS }
			{ say = [["제가 버튼을 밟아서 블록을 옮기면 아래층으로 내려갈 수 있어요.", "When I step on the buttons the blocks move, and you can drop to the next floor."]], ping = BUTTONS,
				alts = [{ when = BOT_IN_MAZE, say = [["버튼을 밟아서 블록을 옮겨 주시면 제가 아래층으로 내려갈게요.", "Step on the buttons to move the blocks and I'll drop to the next floor."]] }] }
		] }
		{ id = "laser", done = { fired = { cls = "prop_laser_catcher", at = Vector(368, -224, -448) }, output = "OnPowered" }, hints = [
			{ say = [["레이저를 저 수용기에 보내면 출구가 열릴 것 같아요.", "I think the exit opens once the laser reaches that catcher."]], ping = CATCHER }
			{ say = [["큐브를 레이저 아래에 두고 옆 패널 쪽으로 레이저를 보내 보세요.", "Put the cube under the laser and send it at the panels beside it."]], ping = EMITTER }
			{ say = [["레이저 옆 패널과 수용기 맞은편 벽에 포탈을 열어서 레이저를 이어 주세요.", "Open portals on the panels by the laser and on the wall facing the catcher to carry the laser over."]], ping = [EMITTER, CATCHER] }
		] }
	]
}
