-- The app on the phone, for Patchbay. This file belongs in scripts/lib. Original art, no game files.
--
-- Three pages. NEARBY is a radar of the cars and people around you: left and right pick a hack, up and down set how far it
-- reaches. TOOLS are tiles that show how things stand, SETTINGS are switches. What the hacks do is in patchbay.luau; here is what
-- is on the pages, how the buttons move through them, and how it all looks.

local App = { version = 1, key = nil, name = "patchbay_icons", line = 0, fails = 0, W = 330, H = 578, PAGES = { "NEARBY", "TOOLS", "SETTINGS" },
	WAVE = 60 } -- metres a second: how fast a hack spreads out from you

local kit, near, S = nil, nil, nil
local floor, max, min, abs, sin, cos = math.floor, math.max, math.min, math.abs, math.sin, math.cos

local function clamp(v, low, high) return max(low, min(high, v)) end

App.start = function(given) kit, near, S = given, given.near, given.S end

---------------------------------------------------------------- the picture with the icons

-- 16 by 16 dots each, like the letters.
local ART = {
	near = "................" .. ".....######....." .. "...##......##..." .. "..#..........#.." .. "..#...####...#.." .. ".#...#....#...#." .. ".#..#......#..#." .. ".#..#..##..#..#."
		.. ".#..#..##..#..#." .. ".#..#......#..#." .. ".#...#....#...#." .. "..#...####...#.." .. "..#..........#.." .. "...##......##..." .. ".....######....." .. "................",
	tools = "................" .. ".........###...." .. "........###...#." .. "........###..##." .. "........#######." .. "........#######." .. ".......######..." .. "......#####....."
		.. ".....#####......" .. "....#####......." .. "...#####........" .. "..#####........." .. ".##.##.........." .. ".####..........." .. "..##............" .. "................",
	gear = "................" .. "......####......" .. "......####......" .. "..##.######.##.." .. "..############.." .. "...##########..." .. "..####....####.." .. ".####......####."
		.. ".####......####." .. "..####....####.." .. "...##########..." .. "..############.." .. "..##.######.##.." .. "......####......" .. "......####......" .. "................",
	stall = "................" .. "................" .. "....########...." .. "...#........#..." .. "..#..........#.." .. "..#..........#.." .. ".##############." .. ".##############."
		.. ".#..########..#." .. ".#..########..#." .. ".##############." .. ".##############." .. "..##........##.." .. "..##........##.." .. "................" .. "................",
	gas = "................" .. "................" .. ".....######....." .. "...##......##..." .. "..#..........#.." .. ".#...........##." .. ".#.........##.#." .. "#........##....#"
		.. "#.......##.....#" .. "#......##......#" .. "#......##......#" .. ".#............#." .. ".#..########..#." .. "..#..........#.." .. "................" .. "................",
	alarm = "................" .. ".......##......." .. "......####......" .. ".#...######...#." .. "#...########...#" .. "#...########...#" .. "#...########...#" .. "#...########...#"
		.. ".#..########..#." .. "...##########..." .. "..############.." .. "..############.." .. "................" .. "......####......" .. ".......##......." .. "................",
	unlock = "................" .. "....#####......." .. "...##...##......" .. "...##...##......" .. "...##..........." .. "...##..........." .. "..############.." .. "..############.."
		.. "..#####..#####.." .. "..#####..#####.." .. "..######.#####.." .. "..######.#####.." .. "..############.." .. "..############.." .. "................" .. "................",
	siphon = "................" .. ".......##......." .. ".......##......." .. "....########...." .. "...##..##..##..." .. "...##..##......." .. "...##..##......." .. "....########...."
		.. ".......##..##..." .. ".......##..##..." .. "...##..##..##..." .. "....########...." .. ".......##......." .. ".......##......." .. "................" .. "................",
	distract = "................" .. ".....######....." .. ".....#....#....." .. ".#...#.##.#...#." .. "#..#.#.##.#.#..#" .. "#.#..#.##.#..#.#" .. "#.#..#.##.#..#.#" .. "#.#..#....#..#.#"
		.. "#.#..#.##.#..#.#" .. "#..#.#....#.#..#" .. ".#...#....#...#." .. ".....######....." .. ".....##..##....." .. ".....######....." .. "................" .. "................",
	police = "................" .. ".......##......." .. ".......##......." .. "......####......" .. "......####......" .. ".##############." .. "..############.." .. "...##########..."
		.. "....########...." .. "....########...." .. "...##########..." .. "...####..####..." .. "..###......###.." .. "..##........##.." .. "................" .. "................",
	dark = "................" .. ".....######....." .. "....########...." .. "...##########..." .. "...##########..." .. "...##########..." .. "...##########..." .. "....########...."
		.. ".....######....." .. ".....######....." .. "................" .. ".....######....." .. "................" .. "......####......" .. "................" .. "................",
	power = "................" .. "......####......" .. "....########...." .. "....#......#...." .. "....#...##.#...." .. "....#..##..#...." .. "....#.##...#...." .. "....#.####.#...."
		.. "....#...##.#...." .. "....#..##..#...." .. "....#.##...#...." .. "....#......#...." .. "....########...." .. "....########...." .. "................" .. "................",
	camera = "................" .. ".##............." .. ".#####.........." .. ".########......." .. "..##########...." .. "..#############." .. "...############." .. "....#########..."
		.. "......#####....." .. ".......##......." .. ".#.....##......." .. ".#....##........" .. ".######........." .. ".#####.........." .. ".#.............." .. "................",
	kite = "................" .. ".####......####." .. "#....#....#....#" .. "#....#....#....#" .. "#....##..##....#" .. ".####.####.####." .. ".....######....." .. "......####......"
		.. "......####......" .. ".....######....." .. ".####.####.####." .. "#....##..##....#" .. "#....#....#....#" .. "#....#....#....#" .. ".####......####." .. "................",
	spider = "................" .. ".#....#..#....#." .. "#.#...#..#...#.#" .. "#..#..#..#..#..#" .. "#...#.####.#...#" .. ".....######....." .. ".##.########.##." .. "#..##########..#"
		.. "#...########...#" .. "..##.######.##.." .. ".#....####....#." .. "#...#..##..#...#" .. "...#..#..#..#..." .. "..#..........#.." .. ".#............#." .. "................",
	jammer = "................" .. "..#..........#.." .. ".#..#......#..#." .. "#..#..####..#..#" .. "#..#..####..#..#" .. "#..#..####..#..#" .. ".#..#..##..#..#." .. "..#....##....#.."
		.. ".......##......." .. ".......##......." .. "......####......" .. "......#..#......" .. ".....##..##....." .. ".....#....#....." .. "....##....##...." .. "................",
}
local ORDER = { "near", "tools", "gear", "stall", "gas", "alarm", "unlock", "siphon", "distract", "police", "dark", "power", "camera", "kite", "spider", "jammer" }
local CROSSED = { stall = true, dark = true } -- with a line through it

App.lit = function(name, column, line)
	if name == nil then return false end
	if CROSSED[name] and line > 0 and line < 15 then -- not up to the edge, where it would show beside its neighbour
		if column == line then return true end
		if abs(column - line) == 1 then return false end
	end
	return string.sub(ART[name], line * 16 + column + 1, line * 16 + column + 1) == "#"
end

-- Where the pieces are in the picture: x, y, width, height, in pixels.
local WIDE, HIGH = 512, 448
local AT = { ring = { 0, 0, 256, 256 }, face = { 256, 0, 256, 256 }, disc = { 0, 384, 64, 64 }, full = { 64, 384, 64, 64 }, edge = { 128, 384, 64, 64 },
	pill = { 192, 384, 128, 64 }, arrow = { 320, 384, 32, 32 }, dot = { 352, 384, 16, 16 } }
for i, name in ipairs(ORDER) do AT[name] = { (i - 1) % 8 * 64, 256 + floor((i - 1) / 8) * 64, 64, 64 } end

-- How far a place is from the edge of a box with round corners: below 0 inside.
local function box(x, y, half_w, half_h, r)
	local dx, dy = abs(x) - half_w + r, abs(y) - half_h + r
	local ox, oy = max(dx, 0), max(dy, 0)
	return math.sqrt(ox * ox + oy * oy) + min(max(dx, dy), 0) - r
end

-- How solid the picture is at a pixel, 0 to 1.
App.solid = function(px, py)
	if py < 256 then
		local x, y = px % 256 - 127.5, py - 127.5
		local d = math.sqrt(x * x + y * y)
		if d > 126 then return 0 end
		local rim = clamp(2.6 - abs(d - 122), 0, 1)
		if px < 256 then
			-- The circle a hack reaches, and its wave: a rim with a glow behind it.
			local glow = d < 122 and d / 122 or 0
			return max(rim, 0.04 + 0.34 * glow * glow * glow * glow * glow)
		end
		-- The face of the radar: two rings, a cross, marks all around.
		local a = d < 122 and 0.05 or 0
		a = max(a, 0.7 * rim, 0.28 * clamp(1.6 - abs(d - 81), 0, 1), 0.28 * clamp(1.6 - abs(d - 40.5), 0, 1))
		if d < 122 and (abs(x) < 1 or abs(y) < 1) then a = max(a, 0.2) end
		if d > 110 and d < 122 then
			for k = 0, 5 do
				if abs(x * sin(k * math.pi / 6) + y * cos(k * math.pi / 6)) < 1.2 then a = max(a, 0.55) end
			end
		end
		return a
	elseif py < 384 then
		local name = ORDER[floor((py - 256) / 64) * 8 + floor(px / 64) + 1]
		return App.lit(name, floor(px % 64 / 4), floor(py % 64 / 4)) and 1 or 0
	end
	local y = py - 384
	if px < 64 then return clamp(30.5 - math.sqrt((px - 31.5) * (px - 31.5) + (y - 31.5) * (y - 31.5)), 0, 1) end
	if px < 128 then return clamp(0.5 - box(px - 95.5, y - 31.5, 30.5, 30.5, 13), 0, 1) end
	if px < 192 then return clamp(2.2 - abs(box(px - 159.5, y - 31.5, 30.5, 30.5, 13) + 2), 0, 1) end
	if px < 320 then return clamp(0.5 - box(px - 255.5, y - 31.5, 62, 30.5, 30.5), 0, 1) end
	if px < 352 then
		-- An arrow head, with a notch at the bottom.
		local x, v = abs(px - 335.5), y - 3
		if y > 31 or v < 0 or v > 25 then return 0 end
		return clamp(min(v * 0.46 - x, 6 + x * 1.5 - (v - 16)), 0, 1)
	end
	if px < 368 and y < 16 then return clamp(7 - math.sqrt((px - 359.5) * (px - 359.5) + (y - 7.5) * (y - 7.5)), 0, 1) end
	return 0
end

-- Called every tick until the picture is there: a few rows each time, to stay well inside VISE's time limit for scripts.
App.make = function(clock, log)
	if App.key ~= nil or App.fails >= 3 or type(vise.gameui) ~= "table" or type(vise.gameui.picture_rgba) ~= "function" then return end
	App.pixels = App.pixels or buffer.create(WIDE * HIGH * 4)
	if App.line < HIGH then
		local most = App.line >= 256 and App.line < 384 and 8 or 3
		if App.line < 256 then most = min(most, 256 - App.line) end
		for y = App.line, min(App.line + most, HIGH) - 1 do
			for x = 0, WIDE - 1 do
				buffer.writeu32(App.pixels, (y * WIDE + x) * 4, floor(App.solid(x, y) * 255 + 0.5) * 16777216 + 16777215)
			end
		end
		App.line = App.line + most
		return
	end
	if clock < (App.wait or 0) then return end
	local ok, key, why = pcall(vise.gameui.picture_rgba, App.name, WIDE, HIGH, App.pixels)
	if ok and type(key) == "string" then
		App.key, App.pixels = key, nil
		log("the app's icons are ready")
	else
		App.fails, App.wait = App.fails + 1, clock + 5
		if App.fails >= 3 then log("the app does without icons: " .. tostring(why or key)) end
	end
end

---------------------------------------------------------------- what is on the pages

-- flip: shown the other way round. FIXES are behind "More", for when something does not work.
local SETTINGS = {
	{ key = "trace_on", name = "Police trace", note = "hacks can get you wanted" },
	{ key = "radio", name = "Radio calls", note = "police voices" },
	{ key = "panel", name = "App on the phone", flip = true, note = "off: on the screen instead" },
	{ key = "experimental", name = "Experimental", note = "untested, may close the game" },
}
local FIXES = {
	{ key = "cars", name = "Car search", note = "off: only cars with a driver" },
	{ key = "cuffs", name = "Handcuffs", note = "off by itself if it fails" },
	{ key = "phone_screen", name = "Phone's own screen", note = "off: the app is drawn over the phone" },
	{ key = "text_mode", name = "Text mode", note = "subtitles only" },
}

local function nearby(rows)
	for i, h in ipairs(near.HACKS) do
		local list, wait = near.lists[i] or {}, kit.cool.left(h)
		table.insert(rows, { name = h.name, icon = h.icon, cost = near.price(h), none = #list == 0 or wait > 0, wait = wait, share = kit.cool.share(h), count = #list,
			note = wait > 0 and "Ready in " .. wait .. " s" or #list > 0 and h.text(#list, list) or near.nothing(h),
			act = function() kit.run(h, i) end })
	end
end

local function tools(rows)
	local cool, kite, save = kit.cool, kit.kite, kit.save
	for _, h in ipairs(kit.TOOLS) do
		local why, wait = h.off ~= nil and h.off() or nil, cool.left(h)
		if why == nil and wait > 0 then why = "Ready in " .. wait .. " s" end
		local state, live = h.state()
		table.insert(rows, { name = h.name, icon = h.icon, note = why or h.text, none = why ~= nil, wait = wait, share = cool.share(h), cost = h.cost, state = state, live = live, alert = string.sub(state, 1, 1) == "*",
			verb = h.verb or "HACK IT", act = function() kit.run(h) end })
	end
	if kit.can_see then
		local h, many, first = near.CAMERAS, near.first_cam()
		local idle = cool.left(h)
		table.insert(rows, { name = h.name, icon = "camera", cost = h.cost, wait = idle, share = cool.share(h), none = idle > 0 or first == nil, verb = "LOOK THROUGH",
			state = many > 0 and many .. " SEEN" or first ~= nil and "DASHCAM" or "NONE",
			note = idle > 0 and "Ready in " .. idle .. " s" or many > 0 and near.count(many, "camera", "cameras") .. " around you. From one you can jump to the next"
				or first ~= nil and "none seen yet: scan for one. Starts in the nearest car" or "No camera or car within " .. tostring(kit.RADIUS) .. " m",
			act = function() kit.look(h, first) end })
	end
	local wait, hangs = max(0, math.ceil(kite.ready_at - S.clock)), kite.state == "hover"
	table.insert(rows, { name = "Kite", icon = "kite", none = wait > 0, wait = wait, verb = hangs and "GO BACK TO IT" or "LAUNCH",
		state = wait > 0 and wait .. " S" or hangs and floor(kite.off()) .. " M OFF" or nil, -- "ready" goes without saying: the phone shows so many letters and no more
		note = wait > 0 and "Ready in " .. wait .. " s" or "a drone: fly it, leave it hanging, hack from the air", act = kit.launch })
	if kite.spider ~= nil and kite.spider.row ~= nil then table.insert(rows, kite.spider.row(kit.launch_spider)) end
	if kite.jammer ~= nil then
		local row = kite.jammer.row(cool.left(kite.jammer.hack))
		row.title, row.icon, row.on, row.share = "Cell jammer", "jammer", kite.jammer.on == true, cool.share(kite.jammer.hack)
		table.insert(rows, row)
	end
end

local function settings(rows)
	local save, ctl = kit.save, kit.ctl
	if not S.more then
		table.insert(rows, { name = "Controls", verb = "KEYS AND BUTTONS", note = ctl.help(), act = function()
			if kit.plain() then kit.tip(ctl.help(), 9) else kit.Keys.open(false) end
		end })
	end
	for _, o in ipairs(S.more and FIXES or SETTINGS) do
		local on = save[o.key]
		if o.flip then on = not on end
		table.insert(rows, { name = o.name .. " " .. (on and "ON" or "off"), title = o.name, on = on, note = o.note, act = function()
			save[o.key] = not save[o.key]
			if o.key == "cuffs" then save.cuff_state = "" end -- switched on again: a fresh try
			kit.write_save()
		end })
	end
	if not S.more then
		-- One line for both ways to play: it is about whichever you hold.
		local key = (save.tap_scan and "tap " or "hold ") .. ctl.say("scan")
		local way = key
		if ctl.pad then way = ctl.scan_name(ctl.way()) end
		local also = "LB + D-pad left always works"
		if ctl.sony then also = "L1 + D-pad left always works" end
		table.insert(rows, { name = "Scan: " .. way, verb = "CHANGE", note = ctl.pad and also or "how to open the scanner", act = function()
			if ctl.pad then
				kit.Keys.forget_scan()
				save.pad_scan = save.pad_scan % #ctl.WAYS + 1
			else save.tap_scan = not save.tap_scan end
			kit.write_save()
			local now = ctl.pad and ctl.scan_names() or (save.tap_scan and "tap " or "hold ") .. ctl.say("scan")
			kit.toast("Scanner: " .. now)
			if ctl.pad and kit.Keys.warn ~= nil then kit.Keys.warn() end
			ctl.note("the scanner is now opened with " .. now)
		end })
	end
	table.insert(rows, { name = S.more and "Back" or "More", verb = "OPEN", note = S.more and "to the settings" or "if something does not work", act = function()
		S.more, S.row = not S.more, 1
	end })
end

App.rows = function()
	local rows = {}
	if S.page == 1 then nearby(rows) elseif S.page == 2 then tools(rows) else settings(rows) end
	for _, row in ipairs(rows) do
		row.short = row.cost ~= nil and S.charge < row.cost
		row.ready = not row.none and not row.short
		if row.short and not row.none then row.note = row.note .. ". Needs " .. row.cost .. " charge" end
	end
	return rows
end

-- What the app shows this tick.
App.view = function()
	local d = { page = App.PAGES[S.page], at = S.page, row = S.row, phone = S.from_phone, rows = App.rows(), reach = near.reach }
	if S.page == 1 then d.page = d.page .. " " .. near.reach .. " m" end
	return d
end

---------------------------------------------------------------- the buttons

local mem = { blips = {}, hits = {}, knobs = {} } -- what moves on the screen, and where it was a moment ago

-- A hack went off: its wave leaves you now, and reaches everybody on the list in turn.
App.fired = function(list, reach)
	mem.fire, mem.reaches, mem.said = S.clock, reach, nil
	for _, it in ipairs(list or {}) do mem.hits[it.ent] = S.clock + it.dist / App.WAVE end
	kit.sound("app_run", 0.5)
end

App.say = function(what) mem.said, mem.said_at = what, S.clock end

local function refuse()
	mem.shake = S.clock
	kit.sound("app_no", 0.4)
end

-- One step in the list of the page, round and round. Tiles are two in a row.
App.step = function(page, row, count, dx, dy)
	if page == 1 then return (row - 1 + dx) % count + 1 end
	if page == 3 then return (row - 1 + dy) % count + 1 end
	if dx ~= 0 then return (row - 1 + dx) % count + 1 end
	local to = row + dy * 2
	if to > count then return (row - 1) % 2 + 1 end
	if to < 1 then
		to = row + 2 * floor((count - row) / 2)
	end
	return to
end

-- also: the key the phone itself uses for the same thing (Shift selects, R leaves).
local function pressed(key, button) return kit.ctl.key(key) or kit.ctl.again(button) end

local function press(row)
	if not row.ready then refuse() elseif row.on ~= nil then kit.sound(row.on and "app_off" or "app_on", 0.4) end
	row.act()
end

App.run = function()
	-- The press that opened it must not also pick the first row, hence the short wait.
	local phone, ctl, KEY = S.from_phone, kit.ctl, kit.KEY
	if (phone or S.by_pad) and S.clock - S.deck_at < 0.35 then return end
	if kit.Keys.page ~= nil and (not phone or kit.phone_open()) then return kit.Keys.run() end
	if (phone and not kit.phone_open()) or ctl.key(KEY.leave) or ctl.hit("B") or (phone and ctl.key("R")) then
		kit.close()
		return
	end
	local turn = 0
	if ctl.key(KEY.page_prev) or ctl.hit("LB") then turn = -1 end
	if ctl.key(KEY.page_next) or ctl.hit("RB") then turn = 1 end
	if turn ~= 0 then
		S.page, S.row, S.more = (S.page - 1 + turn) % #App.PAGES + 1, 1, false
		kit.sound("app_page", 0.4)
	end
	local dx, dy = 0, 0
	if pressed("LEFT", "DPAD_LEFT") then dx = -1 elseif pressed("RIGHT", "DPAD_RIGHT") then dx = 1 end
	if pressed("UP", "DPAD_UP") then dy = -1 elseif pressed("DOWN", "DPAD_DOWN") then dy = 1 end
	if S.page == 1 and dy ~= 0 then
		local at = 1
		for i, r in ipairs(near.REACHES) do
			if r == near.reach then at = i end
		end
		local to = clamp(at - dy, 1, #near.REACHES)
		if to ~= at then
			near.reach = near.REACHES[to]
			near.look()
			kit.sound("app_move", 0.35)
		end
	end
	-- Often while the people are still being gone through, then now and then.
	if S.page == 1 and S.clock - near.at >= (kit.counting() and 0.05 or 0.2) then near.look() end
	if S.page == 2 then near.cams() end
	local rows = App.rows()
	S.row = clamp(S.row, 1, #rows)
	if dx ~= 0 or dy ~= 0 then
		local to = App.step(S.page, S.row, #rows, dx, dy)
		if to ~= S.row then
			S.row = to
			kit.sound("app_move", 0.3)
		end
	end
	for i, row in ipairs(rows) do
		if ctl.key(kit.DIGITS[i]) then
			S.row = i
			press(row)
			return
		end
	end
	if ctl.key(KEY.run) or ctl.hit("A") or (phone and ctl.key("SHIFT")) then press(rows[S.row]) end
end

---------------------------------------------------------------- how it looks

local C = nil

-- A piece of the picture, its middle at x, y. Where the picture is not to be had, says so.
local function image(name, x, y, w, h, c, a)
	if not kit.pictures(App) then return false end
	local p = AT[name]
	kit.image(App, x - w / 2, y - h / 2, w, h, { c[1], c[2], c[3], a or 1 }, { (p[1] + 0.6) / WIDE, (p[2] + 0.6) / HIGH, (p[1] + p[3] - 0.6) / WIDE, (p[2] + p[4] - 0.6) / HIGH }) -- not quite to its edge, or its neighbour shows
	return true
end

local function frame(x, y, w, h, c, a)
	kit.rect(x, y, w, 2, c, a)
	kit.rect(x, y + h - 2, w, 2, c, a)
	kit.rect(x, y + 2, 2, h - 4, c, a)
	kit.rect(x + w - 2, y + 2, 2, h - 4, c, a)
end

local function icon(name, x, y, size, c, a)
	if name == nil or image(name, x, y, size, size, c, a) then return end
	kit.text(x - 6, y - 6, string.sub(name, 1, 1), c, a, 18) -- without the picture a letter has to do
end

local function right(x, y, value, c, a, size) kit.text(x - kit.wide(value, size), y, value, c, a, size) end
local function middle(x, y, value, c, a, size) kit.text(x - kit.wide(value, size) / 2, y, value, c, a, size) end

-- Things come up one after the other when a page opens.
local function pop(k) return clamp((S.clock - mem.page_at - k * 0.035) / 0.14, 0, 1) end

-- A number that glides to where it should be.
local function glide(from, to, pace) return from == nil and to or from + (to - from) * clamp(mem.dt * pace, 0, 1) end

-- Your power in blocks. Those the picked hack would take glow, those it has just taken burn away.
local function power(x, y, v, row)
	local many, all = v.charge_max, App.W - 28
	local w = (all - (many - 1) * 3) / many
	local cost = row ~= nil and row.ready and row.cost or 0
	for i = 1, many do
		local at, full = x + (i - 1) * (w + 3), clamp(v.charge - i + 1, 0, 1)
		if full < 1 then kit.rect(at, y, w, 8, C.text, 0.14) end
		if full > 0 then
			local taken = i > v.charge - cost and full == 1
			kit.rect(at, y, w * full, 8, taken and C.text or C.hot, taken and 0.6 + 0.35 * sin(S.clock * 7) or full < 1 and 0.45 or 1)
		end
	end
	mem.charge = max(v.charge, (mem.charge or 0) - mem.dt * 9)
	if mem.charge > v.charge + 0.05 then
		local from, to = v.charge * (w + 3), min(all, mem.charge * (w + 3))
		kit.rect(x + from, y - 1, max(0, to - from), 10, C.bad, 0.75)
	end
	if v.trace_on and v.trace > 0 then kit.rect(x, y + 13, all * clamp(v.trace / 100, 0, 1), 3, C.bad, v.trace > 60 and 0.65 + 0.35 * sin(S.clock * 9) or 0.8) end
end

local R, SHOWN = 86, 22 -- the radar's size, and how many cars and how many people it shows

local function radar(x, y, d)
	local cx, cy, far, now = x + App.W / 2, y + 194, kit.RADIUS, S.clock
	local grown = clamp((now - mem.page_at) / 0.25, 0, 1)
	grown = grown * (2 - grown)
	local size = 2 * R * 128 / 122
	if not image("face", cx, cy, size * grown, size * grown, C.hot, 0.8) then
		kit.rect(cx - R, cy - 1, 2 * R, 1, C.hot, 0.25)
		kit.rect(cx, cy - R, 1, 2 * R, C.hot, 0.25)
		for k = 0, 23 do kit.rect(cx + sin(k * math.pi / 12) * R - 1, cy + cos(k * math.pi / 12) * R - 1, 3, 3, C.hot, 0.6) end
	end
	mem.reach = glide(mem.reach, d.reach, 14)
	local reach = mem.reach / far * grown
	image("ring", cx, cy, size * reach, size * reach, C.hot, 0.8)
	-- A quiet ping now and then, and the wave of a hack.
	local ping = now % 2.6 / 1.6
	if ping < 1 then image("ring", cx, cy, size * reach * ping, size * reach * ping, C.text, 0.4 * (1 - ping)) end
	local wave = mem.fire ~= nil and (now - mem.fire) * App.WAVE or 999
	if wave < (mem.reaches or 0) + 6 then image("ring", cx, cy, size * wave / far, size * wave / far, C.text, 1) end
	local yaw = kit.yaw()
	local c, s, picked, kept = cos(yaw), sin(yaw), {}, {}
	for _, it in ipairs(near.lists[d.row] or {}) do picked[it.ent] = true end
	for kind, list in ipairs({ near.cars, near.people }) do
		for i, it in ipairs(list) do
			if i > SHOWN then break end
			local b = mem.blips[it.ent] or { x = it.dx, y = it.dy }
			b.x, b.y = glide(b.x, it.dx, 9), glide(b.y, it.dy, 9)
			kept[it.ent] = b
			local bx, by = (b.x * c + b.y * s) / far * R * grown, (b.x * s - b.y * c) / far * R * grown
			local law, hit = it.info ~= nil and it.info.duty ~= nil, mem.hits[it.ent]
			local ink, a, w = law and C.bad or C.text, law and 0.95 or 0.42, 5
			if picked[it.ent] then ink, a, w = law and C.bad or C.hot, 1, 7 + sin(now * 5 + i) end
			if hit ~= nil and now >= hit then
				local t = (now - hit) / 0.7
				if t < 1 then ink, a, w = C.text, 1 - 0.5 * t, 6 + 6 * (1 - t) end
			end
			if kind == 1 or not image("dot", cx + bx, cy + by, w + 2, w + 2, ink, a) then kit.rect(cx + bx - w / 2, cy + by - w / 2, w, w, ink, a) end
		end
	end
	mem.blips = kept
	for ent, at in pairs(mem.hits) do
		if now - at > 1 then mem.hits[ent] = nil end
	end
	if not image("arrow", cx, cy, 17, 17, C.text, 1) then kit.rect(cx - 4, cy - 4, 8, 8, C.text) end
	-- In the corners: what is inside the circle, and how far it goes.
	local cars, people = 0, 0
	for _, it in ipairs(near.cars) do cars = cars + (it.dist <= d.reach and 1 or 0) end
	for _, it in ipairs(near.people) do people = people + (it.dist <= d.reach and 1 or 0) end
	kit.text(x + 14, y + 104, tostring(cars), C.text, 1, 24)
	kit.text(x + 14, y + 126, cars == 1 and "CAR" or "CARS", C.hot, 0.8, 12)
	right(x + App.W - 14, y + 104, tostring(people), C.text, 1, 24)
	right(x + App.W - 14, y + 126, people == 1 and "PERSON" or "PEOPLE", C.hot, 0.8, 12)
	right(x + App.W - 14, y + 238, "^", C.hot, d.reach < far and 1 or 0.25, 18)
	right(x + App.W - 14, y + 253, d.reach .. " m", C.text, 1, 18)
	right(x + App.W - 14, y + 272, "v", C.hot, d.reach > near.REACHES[1] and 1 or 0.25, 18)
end

-- The six hacks as buttons in a row; the picked one stands out. A hack that cools down fills up again.
local function buttons(x, y, d)
	local many = #d.rows
	local gap = (App.W - 28) / many
	for i, row in ipairs(d.rows) do
		local cx, cy, on, k = x + 14 + (i - 0.5) * gap, y + 316, i == d.row, pop(i)
		local w = 44
		if on then w = 44 + 7 * clamp((S.clock - mem.row_at) / 0.1, 0, 1) end
		local a = k * (row.ready and 1 or 0.42)
		if on then
			if not image("full", cx, cy, w, w, C.hot, k * (row.ready and 0.95 or 0.5)) then kit.rect(cx - w / 2, cy - w / 2, w, w, C.hot, 0.9) end
		else
			if (row.wait or 0) > 0 then kit.rect(cx - 19, cy + 19 - 38 * (1 - row.share), 38, 38 * (1 - row.share), C.hot, 0.25) end
			if not image("edge", cx, cy, w, w, C.hot, a * 0.6) then frame(cx - 22, cy - 22, 44, 44, C.hot, a * 0.6) end
		end
		icon(row.icon, cx, cy, on and 34 or 30, on and C.back or C.text, on and 1 or a)
		local under = kit.ctl.pad and (row.count > 0 and tostring(row.count) or "-") or tostring(i)
		middle(cx, y + 345, under, on and C.text or C.hot, on and 1 or 0.6 * k, 12)
	end
end

local function switch(x, y, row, ink, hole)
	local k = glide(mem.knobs[row.title], row.on and 1 or 0, 16)
	mem.knobs[row.title] = k
	if not image("pill", x, y, 38, 19, ink, 0.28 + 0.72 * k) then kit.rect(x - 19, y - 9, 38, 18, ink, 0.28 + 0.72 * k) end
	if not image("disc", x - 9.5 + 19 * k, y, 14, 14, k > 0.5 and hole or ink) then kit.rect(x - 16 + 19 * k, y - 6, 13, 13, k > 0.5 and hole or ink) end
end

local function tiles(x, y, d)
	-- Four rows of them are lower, or the last one is where the words about the picked one go.
	local low = #d.rows > 6
	local high, top, digit = low and 59 or 76, low and 7 or 14, low and 23 or 34
	for i, row in ipairs(d.rows) do
		local tx, ty, on, k = x + 14 + (i - 1) % 2 * 155, y + 98 + floor((i - 1) / 2) * (high + 8), i == d.row, pop(i)
		local ink, lit = on and C.back or C.text, row.none and 0.5 or 1
		kit.rect(tx, ty, 147, high, C.hot, on and 0.92 * k or 0.1 * k)
		if not on then kit.rect(tx, ty, 3, high, C.hot, 0.7 * k) end
		icon(row.icon, tx + 26, ty + high * 0.34, high * 0.45, on and C.back or C.hot, k * lit)
		if row.on ~= nil then switch(tx + 120, ty + (low and 12 or 20), row, on and C.back or C.hot, on and C.hot or C.back)
		elseif row.state ~= nil then right(tx + 139, ty + top, row.state, row.alert and not on and C.bad or ink, k * lit, 13) end
		if not kit.ctl.pad and not mem.lean then right(tx + 139, ty + digit, tostring(i), ink, 0.5 * k, 12) end
		kit.text(tx + 9, ty + high - 23, row.title or row.name, ink, k * lit, 15)
		if row.live ~= nil then
			kit.rect(tx + 9, ty + high - 7, 129, 3, ink, 0.2 * k)
			kit.rect(tx + 9, ty + high - 7, 129 * clamp(row.live, 0, 1), 3, on and C.back or C.hot, k)
		end
	end
end

local function switches(x, y, d)
	for i, row in ipairs(d.rows) do
		local ty, on, k = y + 98 + (i - 1) * 35, i == d.row, pop(i)
		kit.rect(x + 14, ty, App.W - 28, 31, C.hot, on and 0.92 * k or 0.08 * k)
		local ink, left = on and C.back or C.text, x + 24
		if not kit.ctl.pad then
			kit.text(left, ty + 10, tostring(i), ink, 0.55 * k, 16)
			left = left + 18
		end
		kit.text(left, ty + 10, row.title or row.name, ink, k, 17)
		if row.on ~= nil then switch(x + App.W - 42, ty + 15.5, row, on and C.back or C.hot, on and C.hot or C.back)
		else right(x + App.W - 24, ty + 10, ">", ink, k, 17) end
	end
end

-- The big button: what a press does now, or why nothing happens.
local function go(x, y, row)
	local w, h, now = App.W - 28, 34, S.clock
	local bx, by = x + 14, y + 442
	if mem.shake ~= nil and now - mem.shake < 0.28 then bx = bx + sin((now - mem.shake) * 70) * 5 * (1 - (now - mem.shake) / 0.28) end
	local shaken = mem.shake ~= nil and now - mem.shake < 0.6
	local label, ink, tone = nil, C.back, C.hot
	if mem.said ~= nil and now - mem.said_at > 1.6 then mem.said = nil end
	if mem.said ~= nil then
		label = kit.decode(mem.said, now - mem.said_at)
		kit.rect(bx, by, w, h, C.text, 0.95)
	elseif mem.fire ~= nil and now - mem.fire < 0.5 then
		label = "SENDING"
		frame(bx, by, w, h, C.hot, 1)
		kit.rect(bx, by, w * (now - mem.fire) / 0.5, h, C.hot, 0.4)
		ink = C.text
	elseif (row.wait or 0) > 0 then
		label, ink = "READY IN " .. row.wait .. " S", C.text
		frame(bx, by, w, h, C.hot, 0.5)
		if row.share ~= nil then kit.rect(bx + 2, by + 2, (w - 4) * (1 - row.share), h - 4, C.hot, 0.3) end
	elseif not row.ready then
		label, ink = row.short and not row.none and "NOT ENOUGH POWER" or "NOT NOW", (shaken or row.short) and C.bad or C.text
		frame(bx, by, w, h, shaken and C.bad or tone, shaken and 1 or 0.4)
	else
		label = row.verb or row.on ~= nil and (row.on and "SWITCH OFF" or "SWITCH ON") or "RUN"
		label = (not kit.ctl.pad and kit.KEY.run .. "  " or kit.ctl.sony and kit.ctl.name("A") .. "  " or "(" .. kit.ctl.name("A") .. ") ") .. label
		kit.rect(bx, by, w, h, C.hot, 0.86 + 0.1 * sin(now * 4))
	end
	middle(bx + w / 2, by + 11, label, ink, 1, 18)
	-- What it costs, at the end of the button.
	if (row.cost or 0) > 0 and (row.ready or row.short) and label ~= "SENDING" and mem.said == nil then right(bx + w - 9, by + 13, "-" .. row.cost, ink, 0.85, 15) end
end

local function tabs(x, y, d)
	local names, pad = { "near", "tools", "gear" }, kit.ctl.pad
	kit.rect(x, y + 508, App.W, 1, C.hot, 0.5)
	for i, name in ipairs(names) do
		local cx, on = x + App.W / 2 + (i - 2) * 90, i == d.at
		if on then
			kit.rect(cx - 43, y + 509, 86, App.H - 509, C.hot, 0.14)
			kit.rect(cx - 43, y + 507, 86, 4, C.hot, 1)
		end
		icon(name, cx, y + 533, 30, on and C.hot or C.text, on and 1 or 0.45)
		if on or not mem.lean then middle(cx, y + 556, App.PAGES[i], on and C.text or C.hot, on and 1 or 0.45, 11) end
	end
	middle(x + 15, y + 530, pad and kit.ctl.name("LB") or kit.KEY.page_prev, C.text, 0.7, 14)
	middle(x + App.W - 15, y + 530, pad and kit.ctl.name("RB") or kit.KEY.page_next, C.text, 0.7, 14)
end

-- lean: there is little room, so what can be done without is left out. The same with a drone's or a camera's picture behind it, which has words of its own.
App.draw = function(v, x, y, lean)
	local d, now = v.deck, S.clock
	if kit.Keys.page ~= nil then return kit.Keys.draw(kit, x, y) end
	lean = lean == true or v.mode ~= nil
	C, mem.lean = kit.C, lean
	mem.dt, mem.last = clamp(now - (mem.last or now), 0, 0.1), now
	if mem.opened ~= S.deck_at then
		mem.opened, mem.page, mem.blips, mem.charge, mem.reach, mem.knobs = S.deck_at, nil, {}, v.charge, nil, {}
	end
	if mem.page ~= d.at then mem.page, mem.page_at, mem.row = d.at, now, nil end
	if mem.row ~= d.row then mem.row, mem.row_at = d.row, now end
	local row = d.rows[d.row] or d.rows[1]
	kit.rect(x, y, App.W, App.H, C.back)
	kit.text(x + 14, y + 12, kit.time(), C.text, 0.8, 15)
	right(x + App.W - 14, y + 12, v.money, C.text, 0.8, 15)
	kit.rect(x, y + 32, App.W, 30, C.hot)
	local line = "patchbay:~/" .. string.lower(App.PAGES[d.at]) .. "$"
	kit.text(x + 14, y + 41, line, C.back, 1, 18)
	kit.caret(x + 18 + kit.wide(line, 18), y + 41, 18, C.back)
	right(x + App.W - 14, y + 41, floor(v.charge) .. "/" .. v.charge_max, C.back, 1, 18)
	power(x + 14, y + 72, v, row)
	if d.at == 1 then
		radar(x, y, d)
		buttons(x, y, d)
	elseif d.at == 2 then
		tiles(x, y, d)
	else
		switches(x, y, d)
	end
	-- The picked one in words. Tiles and switches have their names on them.
	local ny = y + 374
	if d.at == 1 then
		kit.text(x + 14, y + 368, kit.decode(row.name, now - mem.row_at), C.hot, 1, 19)
		ny = y + 391
	end
	if row.note ~= nil then kit.text(x + 14, ny, row.note, row.ready and C.text or C.hot, 0.85, 14.5, App.W - 28) end
	go(x, y, row)
	if now - mem.page_at < 9 and not lean then
		local hint = (kit.ctl.pad and "D-pad" or "Arrows") .. (d.at == 1 and ": < > hack, ^ v how far" or " to move, " .. (kit.ctl.pad and kit.ctl.name("B") or kit.ctl.say("leave")) .. " closes")
		middle(x + App.W / 2, y + 487, hint, C.text, 0.55 * clamp(9 - now + mem.page_at, 0, 1), 12.5)
	end
	tabs(x, y, d)
end

return App
