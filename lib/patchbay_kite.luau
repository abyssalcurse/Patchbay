-- PATCHBAY Kite: what the drone is put together from, and how its parts are turned. Original code. Nothing in here touches the game: patchbay.luau does that.

local kite = { version = 1 }

-- What each part may be made of: the first model that is there and has the right shape. lie: "flat" turns it so that it
-- lies on its broadest side with its length ahead, "stand" puts it on end, neither leaves it as it is, longer side ahead.
-- long: the least and most of its length (standing: its height); thin: the most across; high: the most upwards.
kite.SLOTS = {
	{ name = "arm", lie = "flat", long = { 0.12, 0.5 }, thin = 0.06, high = 0.06, from = { "prop_am_drum_stick_01a", "prop_am_pencil_01a", "prop_am_tool_screwdriver_02a", "prop_am_stirrers_bar_01a" } },
	{ name = "hull", lie = "flat", long = { 0.1, 0.24 }, thin = 0.15, high = 0.075, from = { "prop_am_modem_01a", "prop_am_voltmeter_01a", "prop_am_radio_comms_01a", "prop_am_pc_mouse_01a", "prop_am_pc_mouse_03a", "prop_am_smartphone_01a" } },
	{ name = "battery", lie = "flat", long = { 0.05, 0.17 }, thin = 0.12, high = 0.06, from = { "prop_am_ammo_box_handgun_01a", "prop_am_card_tarot_deck_01a", "prop_am_cigarettes_redwood_01a", "prop_am_wallet_mens_01a" } },
	{ name = "eye", long = { 0.03, 0.16 }, thin = 0.14, high = 0.12, from = { "prop_am_camera_action_01a", "prop_am_camera_digital_01a" } },
	{ name = "rotor", long = { 0.07, 0.22 }, thin = 0.22, high = 0.035, from = { "prop_am_cd_disc_01a", "prop_am_coaster_bar_01a", "prop_am_coaster_bar_02a", "prop_am_plate_saucer_02a" } },
	{ name = "motor", lie = "stand", long = { 0.03, 0.095 }, thin = 0.06, from = { "prop_am_com_pills_bottle_02a", "prop_am_medicine_bottle_01a", "prop_am_medicine_bottle_02a", "prop_am_medicine_bottle_03a", "prop_am_medicine_bottle_04a", "prop_am_lighter_01a" } },
	{ name = "foot", lie = "stand", long = { 0.05, 0.17 }, thin = 0.035, from = { "prop_am_marker_01a", "prop_am_ped_pen_01a", "prop_am_lighter_02a", "prop_am_vape_02a" } },
	{ name = "screen", lie = "flat", long = { 0.1, 0.2 }, thin = 0.1, high = 0.025, from = { "prop_am_smartphone_02a", "prop_am_smartphone_03a", "prop_am_smartphone_01a" } },
	{ name = "keypad", lie = "flat", long = { 0.03, 0.12 }, thin = 0.09, high = 0.05, from = { "prop_am_keypad_01a", "prop_am_keypad_02a", "prop_am_cigarette_packet_open_01a" } },
	{ name = "radio", lie = "flat", long = { 0.1, 0.34 }, thin = 0.09, high = 0.07, from = { "prop_am_walkie_talkie_01a", "prop_am_radio_comms_01a", "prop_am_tv_remote_01a" } },
	{ name = "lamp", lie = "flat", long = { 0.07, 0.26 }, thin = 0.07, high = 0.07, from = { "prop_am_torch_01a", "prop_am_torch_02a", "prop_am_vape_02b" } },
	{ name = "can", lie = "flat", long = { 0.08, 0.2 }, thin = 0.08, high = 0.08, from = { "prop_am_energy_junkenergy_can_01a", "prop_am_energy_berserker_can_01a", "prop_am_soda_sprunk_can_01a", "prop_am_spraypaint_01a" } },
	{ name = "whip", lie = "stand", long = { 0.1, 0.32 }, thin = 0.03, from = { "prop_am_antenna_omni_01a", "prop_am_tool_screwdriver_02a", "prop_am_ped_pen_01a", "prop_am_pencil_01a" } },
}

-- Its own model: a body, two kinds of rotor, one turning each way, and what is strapped on its back. Made by tools/fit_model.js, which also says where
-- the hubs are. own: its origin is where it belongs, not its middle.
kite.HUBS = { { 0.1545, 0.1217, 0.0295, 1 }, { -0.1544, 0.1216, 0.0293, -1 }, { 0.1501, -0.1251, 0.0281, -1 }, { -0.1499, -0.1251, 0.0279, 1 } }
kite.OWN = {
	{ name = "body", own = true, long = { 0.2, 0.8 }, thin = 0.8, high = 0.6, from = { "patchbay_kite_body" } },
	{ name = "left rotor", own = true, long = { 0.07, 0.4 }, thin = 0.4, high = 0.1, from = { "patchbay_kite_rotor_l", "prop_am_cd_disc_01a" } },
	{ name = "right rotor", own = true, long = { 0.07, 0.4 }, thin = 0.4, high = 0.1, from = { "patchbay_kite_rotor_r", "prop_am_cd_disc_01a" } },
	{ name = "computer", own = true, long = { 0.1, 0.6 }, thin = 0.6, high = 0.6, from = { "patchbay_kite_computer" } }, -- it flies without
	{ name = "rig", own = true, long = { 0.1, 0.6 }, thin = 0.6, high = 0.6, from = { "patchbay_kite_rig" } }, -- aerials, straps, cables
}

-- Names the game's drone might have, put together from the way its props are named. Asking whether a model exists is
-- harmless, and is done a few at a time once after the start. The answer is kept.
kite.FRONT = { "prop_am_", "prop_", "prop_am_ld_", "prop_am_rob_", "prop_am_racing_", "prop_am_toy_", "prop_am_ap_heist_", "prop_am_ped_", "prop_am_topfun_", "veh_", "" }
kite.CORE = { "drone", "drone_racing", "drone_race", "drone_fpv", "drone_toy", "drone_police", "drone_camera", "drone_topfun", "drone_heist", "drone_quad", "fpv_drone",
	"racing_drone", "race_drone", "toy_drone", "police_drone", "quadcopter", "quadcopter_drone", "topfun_drone", "rc_drone", "minidrone" }
kite.BACK = { "_01a", "_01b", "_02a", "_01", "", "_03a", "_anim_01a", "_01a_anim" }

-- The pictures on its own model, by the names drone/convert/build_drone.py gives them. The game loads a prop's pictures from
-- a list in its archives, and a model put in from outside is on no list. VISE's texture plugin asks for them instead, but
-- not under VODKA: it compares some code of the game first that VODKA has rewritten. VISE's own call for pictures knows
-- about that, so they are asked for and held here.
kite.PICTURES = {
	"patchbay_kite_body_17303", "patchbay_kite_rotor_89635", "patchbay_kite_computer_56443", "patchbay_kite_rig_37811",
	"patchbay_kite_even_26947", "patchbay_kite_white_104217",
}

-- How things are turned: nine numbers, row by row, that take a direction of the part to one of the drone.
kite.mul = function(a, b)
	local out = {}
	for i = 0, 2 do
		for j = 1, 3 do out[i * 3 + j] = a[i * 3 + 1] * b[j] + a[i * 3 + 2] * b[3 + j] + a[i * 3 + 3] * b[6 + j] end
	end
	return out
end

-- Leaning to the right first, then the nose up, then turned to the left: the order the game takes its angles in.
kite.turned = function(pitch, roll, yaw)
	local ca, sa, cb, sb, c, s = math.cos(pitch), math.sin(pitch), math.cos(roll), math.sin(roll), math.cos(yaw), math.sin(yaw)
	return { c * cb - s * sa * sb, -s * ca, c * sb + s * sa * cb, s * cb + c * sa * sb, c * ca, s * sb - c * sa * cb, -ca * sb, sa, ca * cb }
end

-- Lays a part down, stands it up or leaves it: how it is turned for that, and its size across, ahead and up afterwards.
kite.lay = function(size, lie)
	local go = { 1, 2, 3 } -- where the part's own three directions end up: 1 across, 2 ahead, 3 up
	if lie == nil then
		if size[1] > size[2] * 1.05 then go = { 2, 1, 3 } end
	else
		local long, thin = 3, 3
		for _, i in ipairs({ 2, 1 }) do
			if size[i] > size[long] * 1.02 then long = i end
		end
		if long == 3 then thin = 2 end
		for _, i in ipairs({ 2, 1 }) do
			if i ~= long and size[i] < size[thin] * 0.98 then thin = i end
		end
		local mid = 6 - long - thin
		if lie == "flat" then
			go[long], go[mid], go[thin] = 2, 1, 3
		elseif long ~= 3 then
			go[long], go[3], go[6 - long - 3] = 3, 2, 1
		end
	end
	local m, out = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }, {}
	for i = 1, 3 do
		m[(go[i] - 1) * 3 + i] = 1
		out[go[i]] = size[i]
	end
	-- Two swapped directions would show it in a mirror: one is turned round, not the one that would put it on its head.
	local swaps = (go[1] ~= 1 and 1 or 0) + (go[2] ~= 2 and 1 or 0) + (go[3] ~= 3 and 1 or 0)
	if swaps == 2 then
		local row = go[3] == 3 and 1 or lie == "flat" and 3 or 2
		for j = 1, 3 do m[(row - 1) * 3 + j] = -m[(row - 1) * 3 + j] end
	end
	return m, out
end

return kite
