// Hint data for mp_coop_laser_2 (format: solo/hint.nut). Draft from the map's entities and the Portal Wiki walkthrough,
// not played yet: the portal walls have no ping (no point known), the hints only name the targets.
//
// Room 1: the ceiling laser has to pass both floor relays (lgrid_laser_counter -> lgrid_door_open opens the airlock).
// Room 2: button_1 drops a reflection cube; the second laser has to reach the floor relay and the wall catcher
// (lgrid_laser_counter_2 -> ramp_up_relay1, the stairs to the exit); turrets stand in the way; the floor button
// button_arms moves the arm panels.

local UP = Vector(0, 0, 32)
local RELAYS1 = [
	{ at = { cls = "prop_laser_relay", at = Vector(-1408, -192, -576) }, off = UP }
	{ at = { cls = "prop_laser_relay", at = Vector(-1024, -192, -576) }, off = UP }
]
local CUBE1 = { at = { cls = "prop_weighted_cube", at = Vector(-1408, 0, -557), r = 1200 } }
local ROOM2 = [Vector(-240, -800, -800), Vector(2000, 800, 200)]
local BUTTON1 = { cls = "prop_button", at = Vector(48, -300, -568) }
local TARGETS2 = [
	{ at = { cls = "prop_laser_relay", at = Vector(480, -416, -576) }, off = UP }
	{ at = { cls = "prop_laser_catcher", at = Vector(608, 239, -416) } }
]
local TURRETS = [
	{ at = Vector(568, 192, -560) }
	{ at = Vector(632, 184, -560) }
	{ at = Vector(880, 0, -560) }
	{ at = Vector(880, 56, -560) }
]

::SOLO_HINT_DATA <- {
	steps = [
		{ id = "relays", done = { any = [{ fired = "lgrid_door_open", output = "OnTrigger" }, { ever = { area = ROOM2, who = "any" } }] }, hints = [
			{ say = [["레이저를 이 노드 두 개에 모두 통과시켜야 할 것 같아요.", "I think the laser has to pass through both of these nodes."]], ping = RELAYS1 }
			{ say = [["이 큐브로 레이저 방향을 바꿀 수 있어요.", "This cube can turn the laser."]], ping = CUBE1 }
			{ say = [["벽 양쪽에 포탈을 열어서 레이저가 노드 두 개를 지나가게 해 보세요.", "Open portals on both sides of the wall so the laser goes through both nodes."]], ping = RELAYS1 }
		] }
		{ id = "cube", done = { fired = BUTTON1, output = "OnPressed" }, hints = [
			{ say = [["이 버튼을 누르면 큐브가 나올 것 같아요.", "I think pressing this button gives us a cube."]], ping = { at = BUTTON1, off = Vector(0, 0, 64) } }
		] }
		{ id = "laser", done = { fired = "ramp_up_relay1", output = "OnTrigger" }, hints = [
			{ say = [["레이저를 이 두 곳에 모두 보내야 할 것 같아요.", "I think the laser has to reach both of these."]], ping = TARGETS2 }
			{ say = [["먼저 큐브로 레이저를 꺾어서 터렛부터 치워 보세요.", "Turn the laser with the cube and clear the turrets first."]], ping = TURRETS,
				skip = { fn = function() { return Entities.FindByClassname(null, "npc_portal_turret_floor") == null } } }
			{ say = [["이 바닥 버튼을 밟고 있어야 할 것 같아요. 제가 밟고 있을 수 있어요.", "I think someone has to stand on this floor button. I can stand on it."]],
				ping = { at = { cls = "prop_floor_button", at = Vector(256, 160, -568) } } }
			{ say = [["큐브로 레이저를 앞쪽 흰 패널로 보내고, 그 패널과 노드 가까운 벽에 포탈을 열어 레이저를 이어 보세요.", "Send the laser with the cube onto the white panels ahead, then open portals there and on the wall near the node."]], ping = TARGETS2 }
		] }
	]
}
