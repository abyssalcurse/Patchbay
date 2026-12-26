-- PATCHBAY tags: the Kite marks people, the way you do on foot. This file belongs in scripts/lib. Original code.
--
-- In the game you focus or aim at a guard and press D-pad right: a white marker over the head, and a white dot on the map. The game does that by itself, and
-- none of the functions scripts can call is known to do it. So these are marks of the mod's own that look the same, set with the same button from the Kite's
-- camera. The game's own tags are left alone: nothing in here or elsewhere in the mod reads, changes or clears them, and on foot the button is the game's.
--
-- The dot is a marker on a place that is moved along with the person, as VI-CopBlips by IkBrian (MIT) does it: one that is tied to a person comes back empty
-- in this build (ViceHook's notes). That the style is white and really shows, and what the picture of a person is called, is from the notes of Kerosene.

local Tags = { version = 1, list = {}, aimed = nil, MOST = 12, RANGE = 120, FAR = 300 }

local WHITE, DARK = { 249, 249, 249 }, { 8, 12, 10 }
local STYLE, PERSON = vise.joaat("blip_style_temporary_vehicle"), vise.joaat("blip_npc")
local kit, S = nil, nil
local leaving = {} -- dots the game did not take off at once
local refused, notes, look_at, move_at = 0, 0, 0, 0

-- given: S, KEY, ctl, kite, call, exists, coords, player, eye, direction, area (those on foot around a place), who (what is known of someone), project, rect,
-- strip, wide, log, toast, sound.
Tags.start = function(given) kit, S = given, given.S end

local function note(text)
	notes = notes + 1
	if notes <= 20 then kit.log("tags: " .. text) end
end

---------------------------------------------------------------- the dot on the map

-- The game only takes away what the same one of its scripts has made, and the mod runs under more than one: then it is tried again.
local function take_off(dot)
	local cell = buffer.create(4)
	buffer.writei32(cell, 0, dot.id)
	kit.call("MAP::REMOVE_BLIP", "buf->", cell)
	return buffer.readi32(cell, 0) == 0
end

local function drop_dot(tag)
	if tag.dot == nil then return end
	local dot = { id = tag.dot, tries = 0 }
	tag.dot = nil
	if not take_off(dot) then table.insert(leaving, dot) end
end

local function make_dot(tag, x, y, z)
	if refused >= 5 then return end
	local ok, id = kit.call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", STYLE, x, y, z)
	if not ok or type(id) ~= "number" or id == 0 then
		refused = refused + 1
		if refused == 5 then note("the game makes no dots, so there are only the markers") end
		return
	end
	tag.dot = id
	kit.call("MAP::SET_BLIP_SPRITE", "i32,u32,b->", id, PERSON, true)
end

---------------------------------------------------------------- setting and clearing them

local function name_of(info) return info ~= nil and (info.duty or info.name) or "somebody" end

-- Dead, or down for good: no danger any more.
local function is_out(ent)
	local ok, yes = kit.call("ENTITY::IS_ENTITY_DEAD", "h->b", ent)
	if ok and yes == true then return true end
	ok, yes = kit.call("PED::_IN_DOWNED_MOTION_STATE", "h->b", ent)
	return ok and yes == true
end

local function forget(i)
	drop_dot(Tags.list[i])
	table.remove(Tags.list, i)
end

local function place_of(ent)
	for i, tag in ipairs(Tags.list) do
		if tag.ent == ent then return i end
	end
	return nil
end

Tags.toggle = function()
	local it = Tags.aimed
	if it == nil or not kit.exists(it.ent) then
		kit.sound("bad")
		kit.toast("Nobody in the cross to tag", true)
		return
	end
	local at = place_of(it.ent)
	if at ~= nil then
		forget(at)
		kit.sound("turn")
		kit.toast("Tag removed")
		return
	end
	if #Tags.list >= Tags.MOST then forget(1) end -- the oldest makes room
	local x, y, z = kit.coords(it.ent)
	if x == nil then return end
	local tag = { ent = it.ent, x = x, y = y, z = z, check = S.clock + 0.5 }
	make_dot(tag, x, y, z)
	table.insert(Tags.list, tag)
	kit.sound("beep")
	kit.toast("Tagged: " .. name_of(it.info))
	note("tagged from the Kite, " .. #Tags.list .. " in all, " .. (tag.dot ~= nil and "with" or "without") .. " a dot on the map")
end

---------------------------------------------------------------- who is in the cross

local function flying() return S.mode == "kite" and kit.kite.state == "fly" and not S.scanning and not S.deck and S.puzzle == nil end

local function aim()
	local x, y, z, pitch, yaw = kit.eye()
	local me = kit.player()
	local _, _, ground = nil, nil, nil
	if me ~= nil then _, _, ground = kit.coords(me) end
	if x == nil or ground == nil then return nil end
	local dx, dy, dz = kit.direction(pitch, yaw)
	local best, least = nil, 1
	for _, ent in ipairs(kit.area(x, y, ground) or {}) do
		local ex, ey, ez = nil, nil, nil
		if kit.exists(ent) then ex, ey, ez = kit.coords(ent) end
		if ex ~= nil then
			local ox, oy, oz = ex - x, ey - y, ez + 0.3 - z
			local far = math.sqrt(ox * ox + oy * oy + oz * oz)
			local along = ox * dx + oy * dy + oz * dz
			if far > 0.5 and far < Tags.RANGE and along > 0 then
				-- How far beside the middle of the picture they are, against how far they may be: some 1.1 m, and more a long way off.
				local beside = math.sqrt(math.max(0, far * far - along * along)) / along
				local share = beside / math.max(0.045, 1.1 / far)
				if share < 1 then
					local info = kit.who(ent)
					if info.duty ~= nil then share = share * 0.6 end -- a guard goes before a passer-by
					if share < least then best, least = { ent = ent, info = info, far = far }, share end
				end
			end
		end
	end
	return best
end

-- Every tick, after the buttons.
Tags.run = function(clock)
	if flying() then
		if clock >= look_at then look_at, Tags.aimed = clock + 0.1, aim() end
		local ctl = kit.ctl
		-- With a shoulder button held the D-pad opens things.
		if not ctl.waiting() and (ctl.hit("DPAD_RIGHT") or ctl.key("RIGHT") or ctl.key(kit.KEY.next_target)) then Tags.toggle() end
	else
		Tags.aimed, look_at = nil, 0
	end
	if clock < move_at then return end
	move_at = clock + 0.05
	for i = #leaving, 1, -1 do
		local dot = leaving[i]
		dot.tries = dot.tries + 1
		if dot.tries > 200 or take_off(dot) then table.remove(leaving, i) end
	end
	if #Tags.list == 0 then return end
	local me = kit.player()
	local px, py = nil, nil
	if me ~= nil then px, py = kit.coords(me) end
	for i = #Tags.list, 1, -1 do
		local tag = Tags.list[i]
		local x, y, z = nil, nil, nil
		if kit.exists(tag.ent) then x, y, z = kit.coords(tag.ent) end
		local over = x == nil or (px ~= nil and (x - px) * (x - px) + (y - py) * (y - py) > Tags.FAR * Tags.FAR)
		if not over and clock >= tag.check then
			tag.check = clock + 0.5
			over = is_out(tag.ent)
		end
		if over then
			forget(i)
		else
			tag.x, tag.y, tag.z = x, y, z
			if tag.dot ~= nil then
				local ok, moved = kit.call("MAP::SET_BLIP_COORDS", "i32,v3->b", tag.dot, x, y, z)
				if not ok or moved == false then -- the game has cleared it: a new one, but not for ever
					drop_dot(tag)
					refused = refused + 0.25
					make_dot(tag, x, y, z)
				end
			end
		end
	end
end

-- The mod goes.
Tags.leave = function()
	for i = #Tags.list, 1, -1 do forget(i) end
	Tags.aimed = nil
end

---------------------------------------------------------------- how it looks

-- The markers, on foot and from the air, and who is in the cross. Fewer while the scanner's window is there: every piece counts towards what can be drawn.
Tags.draw = function(w, h)
	if S.deck or S.puzzle ~= nil then return end
	local room = S.scanning and 5 or Tags.MOST
	for _, tag in ipairs(Tags.list) do
		local x, y = kit.project(tag.x, tag.y, tag.z + 1.12)
		if x ~= nil and room > 0 then
			room = room - 1
			x, y = x * w, y * h
			kit.rect(x - 10, y - 15, 20, 9, DARK, 0.5) -- or it is lost before a bright wall
			kit.rect(x - 8, y - 13, 16, 5, WHITE, 0.95)
			kit.rect(x - 5, y - 8, 10, 4, WHITE, 0.95)
			kit.rect(x - 2, y - 4, 4, 4, WHITE, 0.95)
		end
	end
	local it = Tags.aimed
	if it == nil or not flying() then return end
	local button = kit.ctl.pad and kit.ctl.name("DPAD_RIGHT") or kit.ctl.say("next_target")
	local line = name_of(it.info) .. "   " .. button .. (place_of(it.ent) ~= nil and " removes the tag" or " tags")
	kit.strip(w / 2 - kit.wide(line, 16) / 2, h / 2 + 46, line, WHITE, 1, 16)
end

return Tags
