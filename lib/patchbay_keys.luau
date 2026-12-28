-- PATCHBAY keys: which key and which button does what, and what they are called on the screen. This file belongs in scripts/lib. Original code.
--
-- How loud the mod's sounds are is on that page too, but only on the one in the pause menu: see the end of this file.
--
-- They are changed in the pause menu, on the page behind the line "Patchbay", or in the app: SETTINGS, Controls. No script runs while the game is paused, so the
-- page in the pause menu belongs to patchbay-panel.asi (2.12, panel/keys_page.hpp): it gets the list below as patchbay.list and sends back what was changed as
-- patchbay.binds, which arrives as soon as the game goes on. The page of the app is all in here, and it also comes up, once the pause menu is closed, where the
-- plugin cannot show its own. What is set is kept in the saved settings as "id|key|buttons", with a space between them. A key that is taken already changes
-- places with the old one, so that every action always has one.
--
-- The rest of the mod keeps talking of A, B, X, Y, LB and RB, meaning what these do by default: ctl.hit("A") is "run", whichever button that is by now.
-- LB + D-pad left opens the scanner in any case, so that nobody locks themselves out.

local Keys = { version = 5, page = nil, ROWS = 8 }
local kit, S, KEY, ctl, save = nil, nil, nil, nil, nil

-- id: also the name in KEY. group: keys get into each other's way within one, and g is always in use: a app, f flying and driving, l locks.
-- kind: b one button, c one held and one pressed, - cannot be changed, and what does it in words.
local LIST = {
	{ "scan", "Open the scanner", "g", "c", "LB+DPAD_LEFT" }, { "deck", "Open the app", "g", "c", "LB+DPAD_UP" },
	{ "run", "Run a hack", "g", "b", "A" }, { "leave", "Close, let go", "g", "b", "B" }, { "next_target", "Next target", "g", "-", "D-pad right" },
	{ "page_prev", "App: page back", "a", "b", "LB" }, { "page_next", "App: next page", "a", "b", "RB" },
	{ "kite", "Kite: launch", "g", "b", "Y" }, { "jam", "Kite: jammer", "g", "b", "X" }, { "picture", "Kite: picture", "f", "-", "as jammer" },
	{ "spider", "Spider: launch", "g", "b", "RS" }, { "jump", "Spider: jump", "f", "-", "as run" }, { "jab", "Spider: needle", "f", "-", "as jammer" }, { "fast", "Spider: faster", "f", "-", "right trigger" },
	{ "fwd", "Fly, drive: ahead", "f", "-", "left stick" }, { "back", "Fly, drive: back", "f", "-", "left stick" }, { "left", "Fly, drive: left", "f", "-", "left stick" },
	{ "right", "Fly, drive: right", "f", "-", "left stick" }, { "up", "Fly: higher", "f", "-", "right trigger" }, { "down", "Fly: lower", "f", "-", "left trigger" },
	{ "look_up", "Look up", "g", "-", "right stick" }, { "look_down", "Look down", "g", "-", "right stick" }, { "look_left", "Look left", "g", "-", "right stick" },
	{ "look_right", "Look right", "g", "-", "right stick" }, { "rotate", "Locks: turn", "l", "-", "as run" }, { "abort", "Locks: give up", "l", "-", "as close" },
}
local NEWER = { spider = true, jump = true, jab = true, fast = true } -- since 0.72.0
-- Windows' numbers of the keys that can be used besides the letters and F1 to F24. Numbers, arrows, Escape and the main mouse buttons are not among them:
-- they pick lines, move and close things.
local CODES = { [0x20] = "SPACE", [0x09] = "TAB", [0x0D] = "ENTER", [0x08] = "BACKSPACE", [0x14] = "CAPSLOCK", [0xA0] = "LSHIFT", [0xA1] = "RSHIFT", [0xA2] = "LCTRL", [0xA3] = "RCTRL",
	[0xA4] = "LALT", [0xA5] = "RALT", [0x21] = "PAGEUP", [0x22] = "PAGEDOWN", [0x23] = "END", [0x24] = "HOME", [0x2D] = "INSERT", [0x2E] = "DELETE", [0x04] = "MMB", [0x05] = "XBUTTON1",
	[0x06] = "XBUTTON2", [0x60] = "NUMPAD0", [0x61] = "NUMPAD1", [0x62] = "NUMPAD2", [0x63] = "NUMPAD3", [0x64] = "NUMPAD4", [0x65] = "NUMPAD5", [0x66] = "NUMPAD6", [0x67] = "NUMPAD7",
	[0x68] = "NUMPAD8", [0x69] = "NUMPAD9", [0x6A] = "MULTIPLY", [0x6B] = "ADD", [0x6D] = "SUBTRACT", [0x6E] = "DECIMAL", [0x6F] = "DIVIDE" }
local SHOWN = { SPACE = "Space", TAB = "Tab", ENTER = "Enter", BACKSPACE = "Backspace", CAPSLOCK = "Caps Lock", LSHIFT = "Left Shift", RSHIFT = "Right Shift", LCTRL = "Left Ctrl",
	RCTRL = "Right Ctrl", LALT = "Left Alt", RALT = "Right Alt", PAGEUP = "Page Up", PAGEDOWN = "Page Down", END = "End", HOME = "Home", INSERT = "Insert", DELETE = "Delete",
	NUMPAD0 = "Num 0", NUMPAD1 = "Num 1", NUMPAD2 = "Num 2", NUMPAD3 = "Num 3", NUMPAD4 = "Num 4", NUMPAD5 = "Num 5", NUMPAD6 = "Num 6", NUMPAD7 = "Num 7", NUMPAD8 = "Num 8",
	NUMPAD9 = "Num 9", MULTIPLY = "Num *", ADD = "Num +", SUBTRACT = "Num -", DECIMAL = "Num .", DIVIDE = "Num /", MMB = "Middle mouse", XBUTTON1 = "Mouse 4", XBUTTON2 = "Mouse 5" }
local PAD = { DPAD_UP = "D-pad up", DPAD_DOWN = "D-pad down", DPAD_LEFT = "D-pad left", DPAD_RIGHT = "D-pad right" }

-- What other mods open with, as they come, so that one press does not open two things. From their own instructions and source.
local TAKEN = { ["RB+DPAD_LEFT"] = "VISE's menu and Kerosene", ["RB+DPAD_RIGHT"] = "ViceMenu and Modmee", ["LS+RS"] = "Homestead", ["LB+DPAD_DOWN"] = "Leonida Dispatch",
	F4 = "VISE's menu", F5 = "Modmee", F6 = "Leonida Dispatch", H = "Homestead" }
-- Where else one may be typing: VISE's own menu, counted by its pictures, and an app of phone-kit.
local other = { now = 0, seen = 0, at = -9, app = false }

local usual, map, both = {}, {}, {} -- the keys as they come, button -> button in its place, and the pairs that were set

-- The part of a text before a sign, and what is behind it.
local function split(text, sign)
	local at = string.find(text, sign, 1, true)
	if at == nil then return text, nil end
	return string.sub(text, 1, at - 1), string.sub(text, at + 1, #text)
end

local function known(button)
	for _, b in ipairs(ctl.BUTTONS) do
		if b == button then return true end
	end
	return false
end

local function pair_of(text)
	local first, second = split(text, "+")
	if second == nil then return { nil, first } end
	return { first, second }
end

---------------------------------------------------------------- asking and naming

local function real(button) return map[button] or button end

-- What a button is called on the controller in use.
local function called(button)
	if PAD[button] ~= nil then return PAD[button] end
	if ctl.sony then return ctl.PS[button] or button end
	return button
end

local function install()
	-- Nothing is for Patchbay while Keys.away: neither what is typed nor what is pressed.
	local key = ctl.key
	ctl.key = function(name) return not Keys.away and key(name) end
	ctl.hit = function(button) return not Keys.away and ctl.edge[real(button)] == true end
	ctl.down = function(button) return not Keys.away and ctl.now[real(button)] == true end
	-- Like hit, and again and again while the button is held.
	ctl.again = function(button)
		local b = real(button)
		if Keys.away then return false end
		if ctl.edge[b] then return true end
		local t = ctl.long[b]
		if t == nil or not ctl.pad or t < 0.4 then return false end
		ctl.long[b] = t - 0.13
		return true
	end
	ctl.name = function(button) return called(real(button)) end

	-- How the scanner is opened besides LB + D-pad left: as set in the pause menu, or else in the app.
	ctl.way = function() return both.scan or ctl.WAYS[save.pad_scan] or ctl.WAYS[1] end
	local function pressed(way)
		if way[1] == nil then
			-- One alone. The D-pad also moves through the scanner, and belongs to other pairs.
			if PAD[way[2]] == nil then return ctl.edge[way[2]] == true end
			return ctl.edge[way[2]] == true and not ctl.now.LB and not ctl.now.RB and not ctl.scan
		end
		if way[1] == "LS" and way[2] == "RS" then return ctl.now.LS and ctl.now.RS and (ctl.edge.LS or ctl.edge.RS) == true end
		return ctl.now[way[1]] == true and ctl.edge[way[2]] == true
	end
	ctl.scan_pressed = function() return not Keys.away and (ctl.now.LB == true and ctl.edge.DPAD_LEFT == true or pressed(ctl.way())) end
	ctl.app_pressed = function()
		if Keys.away then return false end
		if both.deck ~= nil then return pressed(both.deck) end
		return (ctl.now.LB or (ctl.now.RB and ctl.way()[1] == "RB")) and ctl.edge.DPAD_UP == true
	end
	-- Whether a button is held that waits for its second: the game must not act on that one then.
	ctl.waiting = function()
		if Keys.away then return false end
		return ctl.now.LB or both.scan ~= nil and ctl.now[both.scan[1] or ""] or both.deck ~= nil and ctl.now[both.deck[1] or ""] or false
	end

	ctl.scan_name = function(way) return (way[1] ~= nil and called(way[1]) .. " + " or "") .. called(way[2]) end
	-- All the buttons that open it, for messages.
	ctl.scan_names = function()
		local first, way = ctl.scan_name(ctl.WAYS[1]), ctl.scan_name(ctl.way())
		return way == first and first or way .. " or " .. first
	end
	-- A key as one says it, and four of them in a row: WASD.
	ctl.say = function(id) return SHOWN[KEY[id]] or KEY[id] end
	ctl.four = function(a, b, c, d)
		local one, two, three, four = ctl.say(a), ctl.say(b), ctl.say(c), ctl.say(d)
		if #one + #two + #three + #four == 4 then return one .. two .. three .. four end
		return one .. " " .. two .. " " .. three .. " " .. four
	end
	-- The whole of the scanner in one line, for the keyboard or the controller, whichever is in use.
	ctl.help = function()
		if ctl.pad then
			return "Scan: " .. ctl.scan_names() .. ". Aim, D-pad picks, " .. ctl.name("A") .. " runs, " .. ctl.name("B") .. " closes."
		end
		return "Scan: " .. (save.tap_scan and "tap " or "hold ") .. ctl.say("scan") .. ". Aim, arrows pick, " .. ctl.say("run") .. " or a number runs, " .. ctl.say("next_target") .. " next."
	end
end

---------------------------------------------------------------- changing them

-- What the settings say. Whatever makes no sense stays as it is.
Keys.apply = function(text)
	map, both = {}, {}
	for id, key in pairs(usual) do KEY[id] = key end
	local given = {}
	for word in string.gmatch(text, "%S+") do
		local id, rest = split(word, "|")
		if rest ~= nil then
			local key, pad = split(rest, "|")
			given[id] = { key, pad or "" }
		end
	end
	for _, a in ipairs(LIST) do
		local id, kind, button, new = a[1], a[4], a[5], given[a[1]]
		if new ~= nil then
			local key, pad = new[1], new[2]
			if key ~= "" and #key <= 12 then KEY[id] = key end
			if kind == "b" and pad ~= button and known(pad) then
				map[button] = pad
			elseif kind == "c" and pad ~= button then
				local way = pair_of(pad)
				if known(way[2]) and (way[1] == nil or known(way[1])) then both[id] = way end
			end
		end
	end
	-- An action that is newer than what was saved makes room: if its key or its button has been given to another, it takes what that one had as it came.
	for _, a in ipairs(LIST) do
		if NEWER[a[1]] and given[a[1]] == nil and text ~= "" then
			for _ = 1, 6 do
				for _, b in ipairs(LIST) do
					if given[b[1]] ~= nil and KEY[b[1]] == KEY[a[1]] and (a[3] == b[3] or a[3] == "g" or b[3] == "g") then KEY[a[1]] = usual[b[1]] end
					if given[b[1]] ~= nil and a[4] == "b" and b[4] == "b" and real(b[5]) == real(a[5]) then map[a[5]] = b[5] end
				end
			end
		end
	end
	-- No button may do two things: then none of them is changed.
	local taken = {}
	for _, a in ipairs(LIST) do
		if a[4] == "b" then
			if taken[real(a[5])] then map = {} end
			taken[real(a[5])] = true
		end
	end
	kit.changed()
end

-- What does it now on the controller, as it is kept.
local function pad_of(a)
	if a[4] == "b" then return real(a[5]) end
	if a[4] == "c" and both[a[1]] ~= nil then return (both[a[1]][1] ~= nil and both[a[1]][1] .. "+" or "") .. both[a[1]][2] end
	return a[4] == "c" and a[5] or ""
end

Keys.saved = function()
	local out = ""
	for _, a in ipairs(LIST) do out = out .. (out == "" and "" or " ") .. a[1] .. "|" .. KEY[a[1]] .. "|" .. pad_of(a) end
	return out
end

-- What is not as usual, for vise.log.
local function others()
	local out = ""
	for _, a in ipairs(LIST) do
		if KEY[a[1]] ~= usual[a[1]] then out = out .. " " .. a[1] .. " " .. KEY[a[1]] end
		if a[4] ~= "-" and pad_of(a) ~= a[5] then out = out .. " " .. a[1] .. " " .. pad_of(a) end
	end
	return out == "" and " all as usual" or string.sub(out, 1, 200)
end

local function keep()
	save.binds = Keys.saved()
	kit.changed()
	kit.write()
	Keys.show()
end

local function shown_key(key) return SHOWN[key] or key end
local function shown_pad(text)
	local way = pair_of(text)
	return (way[1] ~= nil and called(way[1]) .. " + " or "") .. called(way[2])
end

-- Another key (column 1) or button (column 2) for the line at. Says what has moved.
Keys.set = function(at, column, value)
	local a, said = LIST[at], ""
	local old = column == 1 and KEY[a[1]] or pad_of(a)
	if old == value then return "" end
	for i, b in ipairs(LIST) do
		if i ~= at then
			if column == 1 and KEY[b[1]] == value and (a[3] == b[3] or a[3] == "g" or b[3] == "g") then
				KEY[b[1]] = old
				said = b[2] .. " is now " .. shown_key(old)
			elseif column == 2 and a[4] == b[4] and pad_of(b) == value then
				if b[4] == "b" then map[b[5]] = old else both[b[1]] = old ~= b[5] and pair_of(old) or nil end
				said = b[2] .. " is now " .. shown_pad(old)
			end
		end
	end
	if column == 1 then KEY[a[1]] = value elseif a[4] == "b" then map[a[5]] = value else both[a[1]] = value ~= a[5] and pair_of(value) or nil end
	keep()
	return said
end

-- The way in the app's own settings goes on from the ones it has.
Keys.forget_scan = function()
	if both.scan == nil then return end
	both.scan = nil
	keep()
end

---------------------------------------------------------------- the page

-- door: opened from the pause menu, and closed with the app then.
Keys.open = function(door)
	if ctl.plain ~= nil and ctl.plain() then return end -- nothing can be drawn
	Keys.page = { row = 1, first = 1, top = 1, column = ctl.pad and 2 or 1, at = S.clock, door = door == true, said = "", was = others() }
	if Keys.full ~= nil and not S.from_phone and kit.call("MISC::SET_TIME_SCALE", "f32->", 0.05) then Keys.slow = true end -- the page covers everything
	kit.sound("app_page", 0.4)
end

local function close()
	local page, now = Keys.page, others()
	Keys.page = nil
	if now ~= page.was then kit.log("keys and buttons:" .. now) end
	if page.door then kit.close() end
end

local function name_of(vk)
	if vk >= 65 and vk <= 90 then return string.char(vk) end
	if vk >= 0x70 and vk <= 0x87 then return "F" .. tostring(vk - 0x6F) end
	return CODES[vk]
end

-- Waits for the new one.
local function listen(page)
	local a = LIST[page.row]
	local stop = S.clock > page.waits
	for _, vk in ipairs(ctl.fell) do
		if vk == 0x1B then stop = true end
	end
	if stop then
		page.waits, page.said = nil, "Left as it is"
		return
	end
	if page.column == 1 then
		for _, vk in ipairs(ctl.fell) do
			local key = name_of(vk)
			if key ~= nil then
				page.waits, page.said = nil, Keys.set(page.row, 1, key)
				kit.sound("app_on", 0.4)
				return
			elseif vk < 0x10 or vk > 0x12 then -- Shift, Ctrl and Alt come with the left or the right one
				page.said = "Not that one. Numbers, arrows and Esc stay"
				kit.sound("app_no", 0.4)
			end
		end
		return
	end
	local held = false
	for _, b in ipairs(ctl.BUTTONS) do held = held or ctl.now[b] == true end
	if not page.armed then
		page.armed = not held -- the press that got us here has to be let go first
		return
	end
	for _, b in ipairs(ctl.BUTTONS) do
		if ctl.edge[b] and #page.taken < 2 then table.insert(page.taken, b) end
	end
	local first, second = page.taken[1], page.taken[2]
	if first == nil or (held and (a[4] ~= "c" or second == nil)) then return end
	local cross, new = PAD[first] ~= nil, nil
	if a[4] == "b" then
		if not cross then new = first end
	elseif second ~= nil then
		new = first .. "+" .. second
	elseif cross or first == "LS" or first == "RS" then
		new = first
	end
	page.taken = {}
	if new == nil then
		page.armed, page.said = not held, a[4] == "c" and "Hold one button and press another" or "The D-pad moves through lists. Another one"
		kit.sound("app_no", 0.4)
		return
	end
	page.waits, page.said = nil, Keys.set(page.row, 2, new)
	kit.sound("app_on", 0.4)
end

-- Every tick while it is open, in place of the app's own buttons. LB and RB, or Q and E, change the side as they do in the game's own settings.
Keys.run = function()
	local page = Keys.page
	if S.clock - page.at < 0.3 then return end
	if page.waits ~= nil then return listen(page) end
	if ctl.key(KEY.leave) or ctl.key("BACKSPACE") or ctl.hit("B") then return close() end
	local last = #LIST + 1 -- the last line puts everything back
	local function moved(key, button) return ctl.key(key) or ctl.again(button) end
	local row, column = page.row, page.column
	if moved("UP", "DPAD_UP") then row = (row - 2) % last + 1 end
	if moved("DOWN", "DPAD_DOWN") then row = row % last + 1 end
	if moved("LEFT", "DPAD_LEFT") or ctl.edge.LB or ctl.key("Q") then column = 1 end
	if moved("RIGHT", "DPAD_RIGHT") or ctl.edge.RB or ctl.key("E") then column = 2 end
	if row ~= page.row or column ~= page.column then
		page.row, page.column, page.said = row, column, ""
		kit.sound("app_move", 0.3)
	end
	if row < page.first then page.first = row end
	if row >= page.first + Keys.ROWS then page.first = row - Keys.ROWS + 1 end
	local go, back = ctl.key("ENTER") or ctl.key(KEY.run) or ctl.hit("A"), ctl.key("R") or ctl.hit("X")
	if row == last then
		if not go then return end
		Keys.apply("")
		keep()
		page.said = "Everything is as usual"
		kit.sound("app_on", 0.4)
		return
	end
	if not go and not back then return end
	local a = LIST[row]
	if column == 2 and a[4] == "-" then
		page.said = "On a controller this one stays"
		kit.sound("app_no", 0.4)
	elseif back then
		page.said = Keys.set(row, column, column == 1 and usual[a[1]] or a[5])
		kit.sound("app_off", 0.4)
	else
		page.waits, page.armed, page.taken, page.said = S.clock + 8, false, {}, ""
		kit.sound("app_move", 0.35)
	end
end

-- 330 wide and 578 high, like every page of the app. b: rect, text, wide, C, and time.
Keys.draw = function(b, x, y)
	local page, C, W = Keys.page, b.C, 330
	local function right(px, py, value, c, a, size) b.text(px - b.wide(value, size), py, value, c, a, size) end
	b.rect(x, y, W, 578, C.back)
	b.text(x + 14, y + 12, b.time(), C.text, 0.8, 15)
	b.rect(x, y + 32, W, 30, C.hot)
	b.text(x + 14, y + 41, "patchbay:~/keys$", C.back, 1, 18)
	right(x + W - 14, y + 41, page.row .. "/" .. #LIST + 1, C.back, 1, 18)
	for i, name in ipairs({ "KEYBOARD", "CONTROLLER" }) do
		local cx, on = x + 14 + (i - 1) * 151, page.column == i
		b.rect(cx, y + 72, 151, 28, C.hot, on and 0.16 or 0.05)
		b.rect(cx, y + 98, 151, 2, C.hot, on and 1 or 0.25)
		b.text(cx + (151 - b.wide(name, 14)) / 2, y + 80, name, on and C.text or C.hot, on and 1 or 0.6, 14)
	end
	for n = 0, Keys.ROWS - 1 do
		local i = page.first + n
		local a, on, ty = LIST[i], i == page.row, y + 108 + n * 40
		if i <= #LIST + 1 then
			b.rect(x + 14, ty, W - 28, 36, C.hot, on and 0.92 or 0.08)
			local ink = on and C.back or C.text
			if a == nil then
				b.text(x + 24, ty + 13, "Everything as usual", ink, 1, 15)
			else
				b.text(x + 24, ty + 13, a[2], ink, 1, 14)
				local value, new, still = shown_key(KEY[a[1]]), KEY[a[1]] ~= usual[a[1]], false
				if page.column == 2 then
					still, new = a[4] == "-", a[4] ~= "-" and pad_of(a) ~= a[5]
					value = still and a[5] or shown_pad(pad_of(a))
				end
				if on and page.waits ~= nil then value = "..." end
				right(x + W - 24, ty + 13, value, ink, still and 0.5 or 1, 14)
				if new then b.rect(x + 14, ty, 3, 36, on and C.back or C.text, 1) end
			end
		end
	end
	-- Where one is in the list.
	b.rect(x + W - 8, y + 108, 2, 316, C.hot, 0.15)
	b.rect(x + W - 8, y + 108 + 316 * (page.first - 1) / (#LIST + 1), 2, 316 * Keys.ROWS / (#LIST + 1), C.hot, 0.8)
	local a, label = LIST[page.row], "Change"
	if page.waits ~= nil then
		label = page.column == 1 and "PRESS A KEY" or a[4] == "c" and "HOLD ONE, PRESS ONE" or "PRESS A BUTTON"
		b.rect(x + 14, y + 442, W - 28, 34, C.text, 0.75 + 0.2 * math.sin(S.clock * 6))
	else
		label = (ctl.pad and ctl.name("A") or "Enter") .. (a == nil and ": reset" or ": change")
		b.rect(x + 14, y + 442, W - 28, 34, C.hot, 0.92)
	end
	b.text(x + (W - b.wide(label, 18)) / 2, y + 453, label, C.back, 1, 18)
	local line = page.waits ~= nil and page.said == "" and "Esc or waiting leaves it as it is" or page.said
	if line == "" and (a == nil or a[1] == "scan") then line = (ctl.sony and "L1" or "LB") .. " + D-pad left always opens the scanner" end
	if line ~= "" then b.text(x + 14, y + 490, line, C.text, 0.9, 14, W - 28) end
	b.text(x + 14, y + 540, (ctl.pad and ctl.name("X") or "R") .. " resets it   " .. (ctl.pad and ctl.name("B") or ctl.say("leave")) .. " back", C.hot, 0.8, 14)
end

---------------------------------------------------------------- the same in the look of the game's settings

-- As a page of its own over the whole screen, drawn with VISE's UI kit: the game's backdrop, letters, rows and button pictures. Without the kit, and on the
-- phone, it is the page above. The game shows 360 pieces at a time and every letter is one, so the words are short.
local can_look, Parts = pcall(require, "ui_kit_parts")
local can_measure, Look = pcall(require, "ui_kit_look")
local SECTION = { scan = "Scanner and app", kite = "Kite", spider = "Spider", fwd = "Flying and driving", rotate = "Locks" } -- above which line a heading stands
local SHORT = { scan = "Open Scanner", deck = "Open App", run = "Run Hack", leave = "Close", next_target = "Next Target", page_prev = "Page Back", page_next = "Next Page", kite = "Launch",
	jam = "Jammer", picture = "Picture", spider = "Launch", jump = "Jump", jab = "Needle", fast = "Faster", fwd = "Forward", back = "Back", left = "Left", right = "Right", up = "Higher", down = "Lower", look_up = "Look Up", look_down = "Look Down",
	look_left = "Look Left", look_right = "Look Right", rotate = "Turn or Stop", abort = "Give Up" }
local ABOUT = { scan = "Scans the cars and people you aim at.", deck = "While your phone is out.", run = "Runs the picked hack.", leave = "Closes, leaves a camera, lets a car go.",
	next_target = "Aims at the next one. From the Kite it tags whoever is in the cross.", page_prev = "Turns the pages of the app.", page_next = "Turns the pages of the app.", kite = "Sends up your drone or packs it up.",
	jam = "Nobody near the Kite can call the police.", picture = "The drone's picture, with or without its effect.", spider = "Sends out your walking drone, or takes you back to it. It climbs walls and ceilings.",
	jump = "The Spider jumps, off a wall or a ceiling too.", jab = "The Spider's needle knocks out whoever is right in front of it.", fast = "The Spider runs while you hold it.", up = "For the Kite.", down = "For the Kite.",
	rotate = "Turns a wire, stops a row.", abort = "Leaves a lock. The hack fails." }

local function about(a)
	return ABOUT[a[1]] or string.sub(a[1], 1, 4) == "look" and "For the Kite, the Spider and cameras." or "For the Kite, the Spider and remote driving."
end

if can_look and can_measure then Keys.full = function(Draw)
	local page, G, inks = Keys.page, Look.page, Look.colors
	if Draw.backend() == "overlay" then return false end
	local last = #LIST + 1
	Draw.set_alpha(math.max(0.05, math.min(1, (S.clock - page.at) / 0.12)))
	Parts.backdrop(true)
	local title, tab = Draw.cap_size(G.title_cap, "condensed"), Draw.cap_size(G.tab_cap, "condensed")
	Draw.text("PATCHBAY", G.title_x, G.title_cap_top, { size = title, face = "condensed", color = inks.text, capline = true, tracking = G.title_tracking })
	-- The two sides, in the slanted boxes of the game.
	local x = G.tabs_left
	for i, name in ipairs({ "KEYBOARD", "CONTROLLER" }) do
		local w, on = Draw.measure(name, tab, "condensed", G.tab_tracking) + G.tab_pad, i == page.column
		for k = 0, 3 do Draw.rect(x - G.tab_skew * (k + 0.5) / 4, G.tab_y + G.tab_h * k / 4, w, G.tab_h / 4, on and inks.text or inks.tab_fill) end
		Draw.text(name, x + G.tab_text_x, G.tab_cap_top, { size = tab, face = "condensed", color = on and inks.ink or inks.text, capline = true, tracking = G.tab_tracking })
		x = x + w + G.tab_gap
	end
	for i, button in ipairs({ "LB", "RB" }) do
		local bx = i == 1 and G.lb_x or x + 6
		if ctl.pad and not ctl.sony then
			Draw.icon("btn_" .. string.lower(button), bx, G.pill_y, G.pill_w, G.pill_h)
		else
			Draw.text(ctl.pad and called(button) or i == 1 and "Q" or "E", bx + 4, G.tab_cap_top, { size = tab, face = "condensed", color = inks.text, capline = true })
		end
	end
	-- The lines with their headings; as many as fit, moved so that the picked one is among them.
	local shown = {}
	for i = 1, last do
		local head = LIST[i] ~= nil and SECTION[LIST[i][1]] or nil
		if head ~= nil then table.insert(shown, { head = head, h = G.head_h }) end
		table.insert(shown, { at = i, h = G.pitch })
		if i == page.row then shown.at = #shown end
	end
	local room, first = G.list_bottom - G.list_top, page.top
	if shown.at <= first then first = shown.at end
	if first == shown.at and first > 1 and shown[first - 1].head ~= nil then first = first - 1 end
	local function height(a, b)
		local h = 0
		for n = a, b do h = h + shown[n].h end
		return h
	end
	while first < shown.at and height(first, shown.at) > room do first = first + 1 end
	page.top = first
	local y, n = G.list_top, first
	while shown[n] ~= nil and y + shown[n].h <= G.list_bottom + 0.5 do
		local line = shown[n]
		if line.head ~= nil then
			if y + line.h + G.pitch > G.list_bottom + 0.5 then break end -- not without a line under it
			Parts.page_heading(line.head, G.list_x, y)
		else
			local a, on = LIST[line.at], line.at == page.row
			local row = { label = a ~= nil and SHORT[a[1]] or "Restore Defaults" }
			Draw.rect(G.list_x, y + G.bar_h, G.list_w, G.line_h, inks.list_line)
			if a ~= nil then
				local new = page.column == 1 and KEY[a[1]] ~= usual[a[1]] or page.column == 2 and a[4] ~= "-" and pad_of(a) ~= a[5]
				row.badge = page.column == 1 and shown_key(KEY[a[1]]) or a[4] == "-" and a[5] or shown_pad(pad_of(a))
				row.disabled = page.column == 2 and a[4] == "-"
				if on and page.waits ~= nil then row.badge = page.column == 1 and "Press a key" or a[4] == "c" and "Hold one, press one" or "Press a button" end
				if new then Draw.rect(G.list_x - 8, y, 4, G.bar_h, inks.pink) end
			end
			Parts.page_row(row, G.list_x, G.list_w, y, on)
		end
		y, n = y + line.h, n + 1
	end
	Parts.thumb(G.list_x + G.list_w + G.thumb_gap, G.thumb_top, G.thumb_bottom, first > 1 and height(1, first - 1) or 0, room, height(1, #shown))
	-- What it is for, and what has just happened.
	local a = LIST[page.row]
	local body = a == nil and "Every key and button as it was." or about(a)
	if page.waits ~= nil and page.said == "" then body = "Esc or waiting leaves it as it is."
	elseif page.said ~= "" then body = page.said
	elseif a ~= nil and a[1] == "scan" and page.column == 2 then body = (ctl.sony and "L1" or "LB") .. " + D-pad left always works too." end
	Parts.page_detail({ title = a ~= nil and SHORT[a[1]] or "Restore Defaults", body = body }, G.list_x + G.list_w + G.detail_gap)
	-- What the buttons do, at the bottom right.
	local size, right = Draw.cap_size(Look.hints.cap, "heavy"), Draw.width() - Look.hints.right
	local function hint(word, button, key)
		local h, w = Look.hints.button, Look.hints.button
		if not ctl.pad then
			w = Draw.measure(key, size, "heavy") + 16
			Draw.rect(right - w, Look.hints.button_top, w, h, inks.text)
			Draw.text(key, right - w + 8, Look.hints.cap_top, { size = size, face = "heavy", color = inks.ink, capline = true })
		elseif ctl.sony then
			Draw.shape("circle", right - w, Look.hints.button_top, w, h, inks.ink)
			kit.text(right - w / 2 - 6, Look.hints.button_top + h / 2 - 8, ctl.name(button), inks.text, 1, 20)
		else
			Draw.icon("btn_" .. string.lower(real(button)), right - w, Look.hints.button_top, w, h)
		end
		right = right - w - Look.hints.word_gap
		Draw.text(word, right, Look.hints.cap_top, { size = size, face = "heavy", color = inks.text, align = "right", capline = true, tracking = Look.hints.tracking })
		right = right - Draw.measure(word, size, "heavy", Look.hints.tracking) - Look.hints.pair_gap
	end
	if page.waits == nil then
		hint("BACK", "B", ctl.say("leave"))
		if a ~= nil then hint("RESET", "X", "R") end
		hint(a ~= nil and "CHANGE" or "RESTORE", "A", "Enter")
	end
	Draw.set_alpha(1)
	return true
end end

-- Every tick: time goes on again once the page is gone, however that came.
Keys.tend = function()
	if other.now ~= other.seen then other.seen, other.at = other.now, S.clock end
	if other.app then
		local ok, open = pcall(function() return vise.gameui.phone.is_open() end)
		other.app = not ok or open == true -- gone with the phone, also when it did not say so
	end
	Keys.away = S.clock - other.at < 0.3 or other.app
	if Keys.told ~= nil and Keys.told ~= save.radio then Keys.show() end -- switched in the app
	if not Keys.slow or Keys.page ~= nil then return end
	Keys.slow = nil
	kit.call("MISC::SET_TIME_SCALE", "f32->", 1)
end

---------------------------------------------------------------- the line in the pause menu

-- All there is to change, as it is now: id|label|group|key|usual key|kind|buttons|usual buttons|section|about, with ; between the lines.
Keys.list = function()
	local out = ""
	for _, a in ipairs(LIST) do
		local id = a[1]
		out = out .. (out == "" and "" or ";") .. id .. "|" .. SHORT[id] .. "|" .. a[3] .. "|" .. KEY[id] .. "|" .. usual[id] .. "|" .. a[4]
			.. "|" .. (a[4] == "-" and a[5] or pad_of(a)) .. "|" .. a[5] .. "|" .. (SECTION[id] or "") .. "|" .. about(a)
	end
	return out
end

-- What is on the page under SOUND: the name in the saved settings, what it is called, its kind (s a switch, v a volume, w one with a voice, which is only heard
-- once you are done), as it comes, the most, what is played to hear it and how loud the mod plays that, in hundredths, and what it is.
local SOUNDS = {
	{ "radio", "Radio Calls", "s", 1, 1, "", 0, "You hear dispatch and two units, with subtitles, when you send the police." },
	{ "vol_radio", "Dispatch", "w", 100, 150, "radio_check", 100, "The voices on the police radio. At 0 only the subtitles are left. A call that is on the air already stays as loud as it is." },
	{ "vol_hacks", "Hacks", "v", 100, 150, "lock_note_3", 60, "Locks, cash machines, safes, cameras and the jammer." },
	{ "vol_app", "App", "v", 100, 150, "app_page", 40, "The clicks of the app on your phone." },
}

local function value_of(a)
	local now = save[a[1]]
	if a[3] == "s" then return now and 1 or 0 end
	return math.max(0, math.min(a[5], math.floor(now + 0.5)))
end

-- id|label|kind|value|usual value|most|sound|how loud that is|about, with ; between the lines.
Keys.sounds = function()
	local out = ""
	for _, a in ipairs(SOUNDS) do
		out = out .. (out == "" and "" or ";") .. a[1] .. "|" .. a[2] .. "|" .. a[3] .. "|" .. value_of(a) .. "|" .. a[4] .. "|" .. a[5] .. "|" .. a[6] .. "|" .. a[7] .. "|" .. a[8]
	end
	return out
end

-- What the plugin sends back: "id|value", with a space between them.
local function hear(text)
	if type(text) ~= "string" or #text > 500 then return end
	local said = ""
	for word in string.gmatch(text, "%S+") do
		local id, value = split(word, "|")
		if value == "" then value = nil end
		value = value ~= nil and tonumber(value) or nil
		for _, a in ipairs(SOUNDS) do
			if a[1] == id and value ~= nil and value >= 0 and value <= a[5] and value ~= value_of(a) then
				if a[3] == "s" then save[id] = value >= 1 else save[id] = math.floor(value) end
				said = said .. " " .. id .. " " .. value_of(a)
			end
		end
	end
	if said == "" then return end
	if ctl.hush ~= nil and (save.vol_radio <= 0 or not save.radio) then ctl.hush() end
	kit.write()
	Keys.show()
	kit.log("sound, changed in the pause menu:" .. said)
end

local function tell(event, text) pcall(function() vise.events.emit(event, text) end) end
-- The list comes first: with it the plugin shows the page by itself when the line is picked.
Keys.show = function()
	Keys.told = save.radio
	tell("patchbay.sounds", Keys.sounds())
	tell("patchbay.list", Keys.list())
	tell("patchbay.menu", "on")
end
Keys.leave = function()
	tell("patchbay.menu", "")
	Keys.page, Keys.told = nil, nil
	Keys.tend()
end

-- given: S, KEY, ctl, save, call, write, log, sound, text, close (the app), and changed, which is called when something is another key now.
-- Says so when what opens the scanner or the app also opens something of another mod. Returns the text.
Keys.warn = function()
	local said = nil
	for _, way in ipairs({ ctl.way(), both.deck or {} }) do
		local with = way[2] ~= nil and TAKEN[(way[1] ~= nil and way[1] .. "+" or "") .. way[2]] or nil
		if with ~= nil then said = ctl.scan_name(way) .. " opens " .. with .. " too, if you have it" end
	end
	for _, a in ipairs(LIST) do
		if a[3] == "g" and KEY[a[1]] ~= usual[a[1]] and TAKEN[KEY[a[1]]] ~= nil then said = ctl.say(a[1]) .. " opens " .. TAKEN[KEY[a[1]]] .. " too, if you have it" end
	end
	if said ~= nil then table.insert(S.toasts, { text = said, bad = true, left = 7 }) end
	return said
end

Keys.start = function(given)
	kit, S, KEY, ctl, save = given, given.S, given.KEY, given.ctl, given.save
	for _, a in ipairs(LIST) do usual[a[1]] = KEY[a[1]] end
	ctl.waits = function() return Keys.page ~= nil and Keys.page.waits ~= nil end
	install()
	pcall(function()
		vise.events.on("patchbay.page", function(what)
			if what == "open" then Keys.door = true end
		end)
		vise.events.on("patchbay.binds", function(text)
			if type(text) ~= "string" or #text > 2000 or text == Keys.saved() then return end
			Keys.apply(text)
			keep()
			kit.log("keys and buttons, changed in the pause menu:" .. others())
			Keys.warn()
		end)
		vise.events.on("patchbay.volumes", hear)
		-- phone-kit tells its helper program, and with it everybody.
		vise.events.on("phone_kit.to_host", function(what)
			if type(what) == "table" and (what.t == "open" or what.t == "close") then other.app = what.t == "open" end
		end)
	end)
	-- Called with every picture as long as VISE's menu is open.
	if type(vise.ui) == "table" and type(vise.ui.on_menu) == "function" then pcall(vise.ui.on_menu, function() other.now = other.now + 1 end) end
end

-- Once the saved settings are there.
Keys.load = function()
	if save.binds == "" then return end
	Keys.apply(save.binds)
	local now = others()
	if now ~= " all as usual" then kit.log("keys and buttons:" .. now) end
end

return Keys
