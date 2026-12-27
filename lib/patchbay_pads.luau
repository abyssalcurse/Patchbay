-- PATCHBAY pads: the buttons of every controller, however it gets to the game, and the keys. This file belongs in scripts/lib. Original code.
--
-- Three ways lead here, and a button is down when any of them says so:
--   plugin  patchbay-panel.asi reads every Xbox controller, DualSense and DualShock 4 from Windows itself, and puts them together. It sends the state whenever it changes, and now and
--           then without that. One controller can be there twice, by cable and by Bluetooth.
--   game    its own menu actions, as VISE's menu kit reads them (scripts/lib/ui_kit_game.luau): any controller the game hears. Only asked as long as
--           the others have not brought a single press, and only believed once a button was held there that they knew nothing of. Has no sticks.
--   VISE    reads one controller, the first it finds: PlayStation and Nintendo ones through SDL, else Xbox ones, else what the game was given.
--
-- VISE is only asked where the plugin has seen one that it will find, because of that last "else": one question is enough, and it looks on every tick for the rest of the session.
-- Without a controller of SDL or Windows it takes readings from the game's own input, which are then missing in the game: VISE's own remark on it is in
-- core/include/vise/game_input_pad.hpp. Up to 0.71.0 it was asked all the time, and players reported that they could not walk or open the phone or the map any more, while the mod went
-- on hearing them (2026-12-25). 0.71.1 still asked where the plugin was missing and the game heard a controller. Now only the buttons work there, and the player is told why.
--
-- Used in place of vise.input, with the same names.

local Pads = { version = 5, NAMES = { "A", "B", "X", "Y", "LB", "RB", "LS", "RS", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }, by = nil, presses = 0, fell = {} }

local BIT = { DPAD_UP = 1, DPAD_DOWN = 2, DPAD_LEFT = 4, DPAD_RIGHT = 8, START = 16, BACK = 32, LS = 64, RS = 128, LB = 256, RB = 512, A = 4096, B = 8192, X = 16384, Y = 32768 }
local AXIS = { LT = 2, RT = 3, LX = 4, LY = 5, RX = 6, RY = 7 }
-- The game's actions for each button, in its three families for menus. From VISE's menu kit.
local ACTIONS = { DPAD_UP = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 }, DPAD_DOWN = { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 }, DPAD_LEFT = { 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4 },
	DPAD_RIGHT = { 0x65F9EC5B, 0x82A9B758, 0xDEB34313 }, A = { 0x43DBF61F, 0x37933367, 0xC7B5340A }, B = { 0x308588E6, 0x22A3B800, 0x156F7119 },
	X = { 0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F }, Y = { 0xD596CFB0, 0x771D6E13, 0x7C0162C0 }, LB = { 0xCBD5B26E, 0xE624C062, 0xE885EF16 }, RB = { 0x110AD1D2, 0x91E9231C, 0x17BEC168 } }
Pads.ACTIONS = ACTIONS

local KINDS = { [0] = "xbox", [1] = "dualsense", [2] = "dualshock" }
local all = nil -- from the plugin: buttons as one number, the triggers and sticks in thousandths, 1 if one of them can be touched, and which kind was used last
local game = { down = {}, up = {}, alone = {}, family = {}, turn = 0, trusted = false, off = false }
local kit, clock = nil, 0
-- heard: the plugin is there. sdl: SDL has a controller that the plugin does not read itself. alone: there is no plugin, and the player knows.
local known = { heard = false, sdl = false, alone = false, told = false }

pcall(function()
	vise.events.on("patchbay.pads", function(text)
		all, known.sdl = nil, false
		if type(text) ~= "string" then return end
		known.heard, known.sdl = true, text == "sdl"
		local list = {}
		for word in string.gmatch(text, "%S+") do
			local n = tonumber(word)
			if n ~= nil then table.insert(list, n) end
		end
		if #list >= 7 and #list <= 10 then all, known.sdl = list, list[10] == 1 end -- 7 from a plugin before 2.8, 8 from 2.8, 9 from 2.9, 10 from 2.15
	end)
end)

-- given: call, log, and busy, which says whether the scanner, the app or a lock is open.
Pads.start = function(given) kit = given end

-- Whether VISE finds a controller without reaching for the game's input.
local function may_ask()
	if not known.sdl then return false end
	if not known.told and kit ~= nil then
		known.told = true
		kit.log("controller: VISE is asked for it too, as SDL has one that the plugin does not read")
	end
	return true
end

local function ask(name, ...)
	if not may_ask() then return nil end
	local f = vise.input[name]
	if type(f) ~= "function" then return nil end
	return f(...)
end

-- A PlayStation controller the plugin hears, while VISE only has the launcher's mix of it and the keyboard: that would make buttons of keys.
local function mixed() return all ~= nil and (all[9] or 0) > 0 and ask("pad_type") == "generic" end
local function by_vise(name) return not mixed() and ask("pad_is_down", name) == true end
local function by_plugin(name) return all ~= nil and BIT[name] ~= nil and math.floor(all[1] / BIT[name]) % 2 == 1 end

Pads.pad_connected = function() return all ~= nil or game.trusted or ask("pad_connected") == true end

Pads.pad_type = function()
	local kind = ask("pad_type")
	if Pads.by == "game" then return "generic" end
	if all ~= nil and all[9] ~= nil and kind ~= "nintendo" then return KINDS[all[9]] or "generic" end
	if Pads.by == "plugin" then return "xbox" end
	if type(kind) == "string" and kind ~= "none" and kind ~= "generic" then return kind end
	if all ~= nil then return "xbox" end
	return "generic"
end

-- Whether this is a controller one can hold, and not a keyboard that plays one: VISE's own keyboard plugin steps back as soon as there is a real one.
Pads.real = function()
	if all ~= nil and all[8] == 1 then return true end
	local kind = ask("pad_type")
	if kind ~= "dualsense" and kind ~= "dualshock" and kind ~= "nintendo" then return false end
	local name = ask("pad_name")
	return type(name) ~= "string" or string.find(name, "Virtual") == nil
end

Pads.pad_is_down = function(name) return by_vise(name) or by_plugin(name) or game.trusted and game.down[name] == true end

Pads.pad_axis = function(name)
	local v = not mixed() and ask("pad_axis", name) or 0
	if type(v) ~= "number" then v = 0 end
	local other = all ~= nil and AXIS[name] ~= nil and all[AXIS[name]] / 1000 or 0
	return math.abs(other) > math.abs(v) and other or v
end

-- A press that did not come from a key. From then on it is known which way the controller comes.
Pads.count = function(name)
	Pads.presses = Pads.presses + 1
	local by = by_vise(name) and "VISE" or by_plugin(name) and "plugin" or "game"
	if by ~= "game" then game.off, game.trusted = true, false end
	if by == Pads.by then return end
	Pads.by, Pads.told = by, (Pads.told or 0) + 1
	if kit == nil or Pads.told > 4 then return end
	if by == "game" then
		kit.log("controller: only the game hears it. Buttons work, sticks do not")
	else
		kit.log("controller: first press, " .. name .. ", heard by " .. (by == "VISE" and "VISE (" .. tostring(ask("pad_backend")) .. ", " .. tostring(ask("pad_type")) .. ")" or "the plugin (" .. Pads.pad_type() .. ")"))
	end
end

local function held(name, family)
	if ACTIONS[name] == nil then return false end
	local ok, down = kit.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, ACTIONS[name][family])
	return ok and down == true
end

---------------------------------------------------------------- keys

-- held: those that are down. own: the same for the mod's own, by their names. at: when one went down last.
local keys = { held = {}, own = nil, at = -9, whole = false, done = false }

local function is_down(vk) return type(vise.input.is_key_down) == "function" and vise.input.is_key_down(vk) == true end

-- All of them, once a tick at most. since: whether what is found down went down just now. The first time nobody knows.
local function scan(since)
	if keys.done then return end
	keys.done = true
	for vk = 1, 254 do
		-- 0xC3 to 0xDA are Windows' own codes for controller buttons.
		if (vk < 0xC3 or vk > 0xDA) and is_down(vk) then
			if keys.held[vk] == nil then
				keys.held[vk] = true
				if since then
					keys.at = clock
					table.insert(Pads.fell, vk)
				end
			end
		else
			keys.held[vk] = nil
		end
	end
end

-- Every tick, first of all. Whether a key went down just now: one of own, a list of names, or with whole any there is, which are then in Pads.fell. As few as possible: Windows
-- tells "pressed since the last time" only to the first who asks, and other mods and launchers wait for that.
Pads.look = function(now, own, whole)
	Pads.fell, clock, keys.done = {}, now, false
	local new = false
	if whole then
		scan(keys.whole)
		new = #Pads.fell > 0
	else
		for vk in pairs(keys.held) do
			if not is_down(vk) then keys.held[vk] = nil end
		end
	end
	keys.whole = whole
	if own == nil or whole then
		keys.own = nil
		return new
	end
	local first = keys.own == nil
	if first then keys.own = {} end
	for _, name in pairs(own) do
		local down = vise.input.is_down(name) == true
		if down and not first and not keys.own[name] then keys.at, new = now, true end
		keys.own[name] = down
	end
	return new
end

-- Whether a key or mouse button went down a moment ago. Only asked when a button did, as a keyboard can play a controller.
Pads.keyed = function()
	scan(true)
	return clock - keys.at < 0.25
end

---------------------------------------------------------------- the way through the game

-- Every tick, before anything is read. Where a keyboard plays the controller, the game's actions come from that.
Pads.tick = function(dt)
	if not known.heard and not known.alone and game.trusted and clock > 10 and kit ~= nil then -- the plugin speaks up within two seconds
		known.alone = true
		kit.log("controller: buttons only, as the plugin is not there. Copy plugins\\patchbay-panel.asi and start the game again")
		pcall(vise.gameui.notice, "tip", "Patchbay", "Your controller's sticks do not work in Patchbay: its plugin is missing. Copy patchbay-panel.asi into the plugins folder and start the game again.", nil, 12)
	end
	if game.off or kit == nil then return end
	game.turn = game.turn % 6 + 1
	local family, whole = (game.turn - 1) % 3 + 1, game.trusted or kit.busy()
	for i, name in ipairs(Pads.NAMES) do
		-- Which of the families answers depends on what the game shows. The one that did last is asked first, the others take turns. While nothing of the mod
		-- is open and no such controller is known, only half of the buttons are asked each time: 5 calls instead of 30.
		if whole or i % 2 == game.turn % 2 or game.down[name] ~= nil then
			local last, down = game.family[name], false
			if last ~= nil then down = held(name, last) end
			if not down and last ~= family and held(name, family) then down, game.family[name] = true, family end
			if down then
				if game.down[name] == nil then game.down[name] = not Pads.keyed() end -- false: it came with a key, until it is let go
				game.up[name] = 0
				-- Held for a moment, and the others know nothing of it.
				if game.down[name] and not by_vise(name) and not by_plugin(name) then
					game.alone[name] = (game.alone[name] or 0) + 1
					if game.alone[name] >= 3 then game.trusted = true end
				end
			elseif game.down[name] ~= nil then
				-- Not let go before it is up for a moment: a second tick in one frame of the game may see nothing, as the mod holds these actions back while the app is open.
				game.up[name] = game.up[name] + dt
				if game.up[name] > 0.06 then game.down[name], game.alone[name] = nil, nil end
			end
		end
	end
end

return Pads
