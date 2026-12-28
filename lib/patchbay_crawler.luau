-- PATCHBAY Spider in the game: launching it, its camera, driving it, its needle, and its parts. This file belongs in scripts/lib. Original code.
--
-- How it walks and climbs is in lib/patchbay_spider.luau, which knows nothing of the game. Here it gets its answers from rays, and its 25 parts are put where
-- that file says. Its own model is made by tools/fit_spider.js and drone/convert. Without that it is built from props, like the Kite: a box, pens for legs.
-- The needle uses the game's own order for somebody who is knocked out, as vcOS does. Whoever went down that way stays marked as knocked out until the game is
-- told that it is over, and does not get up before: see wake.

local Crawler = { version = 1, state = nil, parts = {}, asked = {}, ready_at = 0, x = 0, y = 0, z = 0, yaw = 0 }

local can_walk, Walk = pcall(require, "patchbay_spider")
local kit, S, KEY, ctl, kite, call = nil, nil, nil, nil, nil, nil

local PACE, RUN, JUMP = 1.6, 3, 5.4 -- metres a second: walking, running, and off the ground, which is a metre and a half high
local BEHIND, ABOVE = 0.62, 0.17 -- where the camera is, in metres
local ASLEEP, SELF = {}, 0.2 -- who is down and until when; and nobody else gets this near to where you stand
local STAB, CLOSE, OUT, REST = 1.3, 0.9, 20, 3 -- how far the needle reaches, how near it hits whichever way it looks, how long somebody is out, and how long it takes to be ready again
Crawler.HOME = "spider"
Crawler.others = {} -- kinds of things that are no doors
Crawler.KINDS = "0x25D904760726F305 0x093D7C10308DA0BD 0x47DD3CEA8D7213D5 0xDA0775B1C977EC4C 0x75A2A8129299EB33 " -- and that are: found on the game's own list, in Vice City
Crawler.doors, Crawler.pushing, Crawler.room, Crawler.lane = {}, {}, {}, 1 -- what it has walked into: doors and others; those it is opening
Crawler.turns, Crawler.turn = {}, 1 -- which way each kind of door turns, and the last one

-- Its own models. The first of each kind that is there is taken; own ones fit by themselves.
local function own(name) return { name = name, own = true, long = { 0.01, 0.8 }, thin = 0.8, high = 0.6, from = { "patchbay_spider_" .. name } } end
Crawler.OWN = { body = own("body"), hip = own("hip"), upper = own("upper"), lower = own("lower"), piston = own("piston") }
-- And what stands in for them.
Crawler.PROPS = {
	body = { name = "body", lie = "flat", long = { 0.1, 0.26 }, thin = 0.17, high = 0.09, from = { "prop_am_modem_01a", "prop_am_radio_comms_01a", "prop_am_voltmeter_01a", "prop_am_ammo_box_handgun_01a" } },
	eye = { name = "eye", long = { 0.03, 0.16 }, thin = 0.14, high = 0.12, from = { "prop_am_camera_action_01a", "prop_am_camera_digital_01a" } },
	upper = { name = "upper leg", lie = "flat", long = { 0.05, 0.1 }, thin = 0.045, high = 0.045, from = { "prop_am_lighter_02a", "prop_am_vape_02a", "prop_am_lighter_01a", "prop_am_com_pills_bottle_02a", "prop_am_medicine_bottle_01a" } },
	lower = { name = "lower leg", lie = "flat", long = { 0.08, 0.17 }, thin = 0.035, high = 0.035, from = { "prop_am_marker_01a", "prop_am_ped_pen_01a", "prop_am_pencil_01a" } },
}
local ORDER = { "body", "eye", "hip", "upper", "lower", "piston" }
-- The pictures on it, by the names the converter gives them: see kite.PICTURES.
Crawler.PICTURES = { "patchbay_spider_body_13788", "patchbay_spider_leg_2178", "patchbay_kite_even_26947", "patchbay_kite_white_104217" }

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- given: S, KEY, ctl, kite, call, exists, coords, player, probe (what a ray hits first: whether anything, its handle, where, and which way that faces),
-- open_cam, close_cam, axis, heading_of, people (who is in a box around a place right now), free (whether somebody may be touched), toast, log, sound, spend, trace, save and write (what is kept, with the kinds of doors in it).
Crawler.start = function(given)
	kit, S, KEY, ctl, kite, call = given, given.S, given.KEY, given.ctl, given.kite, given.call
	if not can_walk or type(Walk) ~= "table" or Walk.version ~= 1 then
		Crawler.lost = true
		kit.log("no Spider: lib/patchbay_spider.luau is missing or another version")
	end
end

-- What the walking code asks: the first thing in a direction. People are no ground to stand on, nor are its own parts, which nothing collides with.
-- A door that is swinging open is no wall to climb either: its feet go by it, and its nose keeps a little away from it.
local function feel(x, y, z, dx, dy, dz, far, nose)
	local hit, ent, hx, hy, hz, nx, ny, nz = kit.probe(x, y, z, x + dx * far, y + dy * far, z + dz * far)
	if hit ~= true or nx == nil then return nil end
	if ent ~= nil and Crawler.pushing[ent] ~= nil then
		if not nose then return nil end
		return hx - dx * 0.08, hy - dy * 0.08, hz - dz * 0.08, nx, ny, nz
	end
	local long = nx * nx + ny * ny + nz * nz
	if long < 0.5 or long > 1.5 then
		if not Crawler.odd then
			Crawler.odd = true
			kit.log("the Spider cannot climb here: a ray hits something, but which way that faces comes as " .. tostring(nx) .. " " .. tostring(ny) .. " " .. tostring(nz))
		end
		return nil
	end
	return hx, hy, hz, nx, ny, nz
end

---------------------------------------------------------------- its parts

local function has_own()
	if Crawler.mine == nil then
		local ok, there = call("STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64("patchbay_spider_body"))
		Crawler.mine = ok and there == true
		kit.log(Crawler.mine and "the Spider's own model is in the game" or "the Spider is built from props: its own model is not in the game")
	end
	return Crawler.mine
end

Crawler.choose = function()
	local slots, list = has_own() and not Crawler.OWN.body.none and Crawler.OWN or Crawler.PROPS, {}
	for _, name in ipairs(ORDER) do
		if slots[name] ~= nil then table.insert(list, slots[name]) end
	end
	Crawler.slots = slots
	return kite.choose(list, "the Spider's ")
end

-- One entry for each thing to be made: which part of the walk it goes with, how it sits on that, and its model.
Crawler.plan = function()
	local list, slots, R = {}, Crawler.slots, Walk.RIG
	local function put(at, slot, x, y, z, lean)
		if slot == nil or slot.model == nil then return end
		table.insert(list, { at = at, slot = slot, ox = x, oy = y, oz = z, how = kite.mul(kite.turned(lean, 0, 0), slot.how), spin = 0, n = #list + 1, tries = 0 })
	end
	if slots == Crawler.OWN then
		put(1, slots.body, 0, 0, 0, 0)
		for leg = 0, 5 do
			for i, name in ipairs({ "hip", "upper", "lower", "piston" }) do put(1 + leg * 4 + i, slots[name], 0, 0, 0, 0) end
		end
		return list
	end
	put(1, slots.body, 0, -0.01, 0.012, 0)
	put(1, slots.eye, 0, (slots.body.l or 0.13) / 2 + (slots.eye.l or 0.04) / 2 - 0.02, 0.012, 0)
	for leg = 0, 5 do
		put(3 + leg * 4, slots.upper, 0, R.lower[1] / 2, R.lower[2] / 2, math.atan2(R.lower[2], R.lower[1]))
		put(4 + leg * 4, slots.lower, 0, R.foot[1] / 2, R.foot[2] / 2, math.atan2(R.foot[2], R.foot[1]))
	end
	return list
end

local function place()
	local where = Walk.parts(Crawler.walk)
	for _, part in ipairs(Crawler.parts) do
		if part.ent ~= nil then
			if kit.exists(part.ent) then
				local p = where[part.at]
				kite.place(part, p.x, p.y, p.z, p.m, 0)
			else
				part.ent = nil -- the game took it: another is asked for
			end
		end
	end
end

-- The pictures on its own model have to be asked for, as those of the Kite.
Crawler.dress = function()
	if not Crawler.mine or Crawler.state == nil or #Crawler.PICTURES == 0 or S.clock < (Crawler.next_dress or 0) then return end
	Crawler.next_dress = S.clock + 1
	if type(vise.gameui) ~= "table" or type(vise.gameui.texture_set) ~= "function" then return end
	local there = 0
	for _, name in ipairs(Crawler.PICTURES) do
		local ok, loaded = pcall(vise.gameui.texture_set, vise.mm3_64(name))
		if ok and loaded == true then there = there + 1 end
	end
	if there == #Crawler.PICTURES and not Crawler.dressed then
		Crawler.dressed = true
		kit.log("the Spider's pictures: all " .. there .. " loaded")
	end
end

---------------------------------------------------------------- out and back

Crawler.off = function()
	local me = kit.player()
	local x, y, z = nil, nil, nil
	if me ~= nil then x, y, z = kit.coords(me) end
	if x == nil or Crawler.walk == nil then return 0 end
	return math.sqrt((x - Crawler.x) * (x - Crawler.x) + (y - Crawler.y) * (y - Crawler.y) + (z - Crawler.z) * (z - Crawler.z))
end

Crawler.scrap = function()
	for _, part in ipairs(Crawler.parts) do
		if part.ent ~= nil then kite.drop_part(part.ent) end
	end
	Crawler.parts, Crawler.state, Crawler.walk, Crawler.planned = {}, nil, nil, false
end

-- Packed up.
Crawler.home = function(why)
	Crawler.scrap()
	if S.mode == "spider" then kit.close_cam() end
	Crawler.ready_at = math.max(Crawler.ready_at, S.clock + REST)
	kit.toast(why or "The Spider is back")
end

-- Left alone, for whatever reason the camera closed: it stays where it is, on a wall or under a ceiling too.
Crawler.let_go = function()
	if Crawler.state ~= "drive" then return end
	Crawler.state, Crawler.awake, Crawler.far = "wait", S.clock + 3, 0
	kit.toast("Spider waits there. " .. (ctl.pad and ctl.name("RS") .. " in the scanner" or ctl.say("spider")) .. ": go back")
end

local function follow()
	local w = Crawler.walk
	Crawler.x, Crawler.y, Crawler.z, Crawler.yaw = w.x, w.y, w.z, math.atan2(-w.m[2], w.m[5])
end

-- Where the camera goes: behind it and a little above, whichever way up that is, but on this side of any wall. Turns what it sees into the three angles the
-- game takes.
local function look(dt)
	local w = Crawler.walk
	Crawler.view = Walk.ease(Crawler.view or w.m, w.m, clamp(dt * 7, 0, 1))
	local v, down = Crawler.view, clamp(0.36 - Crawler.tilt, -0.5, 1.4)
	local m = Walk.mul(v, Walk.turned(-down, 0, 0))
	local x, y, z = w.x + v[3] * ABOVE, w.y + v[6] * ABOVE, w.z + v[9] * ABOVE
	local far = BEHIND
	local hit, _, hx, hy, hz = kit.probe(x, y, z, x - m[2] * (far + 0.1), y - m[5] * (far + 0.1), z - m[8] * (far + 0.1))
	if hit == true and hx ~= nil then far = clamp(math.sqrt((hx - x) * (hx - x) + (hy - y) * (hy - y) + (hz - z) * (hz - z)) - 0.1, 0.12, far) end
	Crawler.back = math.min(far, (Crawler.back or far) + dt * 0.9) -- in at once, out again slowly
	S.cx, S.cy, S.cz = x - m[2] * Crawler.back, y - m[5] * Crawler.back, z - m[8] * Crawler.back
	local flat = math.sqrt(m[2] * m[2] + m[5] * m[5])
	S.pitch = math.atan2(m[8], flat)
	if flat > 0.0005 then S.roll, S.yaw = math.atan2(-m[7], m[9]), math.atan2(-m[2], m[5]) % (2 * math.pi) end
end

-- Launches it at your feet, goes back to the one that waits somewhere, or packs it up while it is driven.
Crawler.toggle = function()
	if S.mode == "spider" then return Crawler.home() end
	if S.mode ~= nil then return kit.close_cam() end
	if Crawler.lost or kite.lost then return kit.toast("No Spider: copy the whole lib folder", true) end
	if S.clock < Crawler.ready_at then return kit.toast("Spider: ready in " .. math.ceil(Crawler.ready_at - S.clock) .. " s", true) end
	if Crawler.state == "wait" then
		if Crawler.off() > kite.reach() then return kit.toast("The Spider is too far off", true) end
	else
		Crawler.scrap()
		local me = kit.player()
		local x, y, z = nil, nil, nil
		if me ~= nil then x, y, z = kit.coords(me) end
		if x == nil then return end
		local yaw, found = kit.heading_of(me), nil
		for _, at in ipairs({ { 0, 0.8 }, { 0.8, 0 }, { -0.8, 0 }, { 0, -0.8 } }) do
			local px, py = x + math.cos(yaw) * at[1] - math.sin(yaw) * at[2], y + math.sin(yaw) * at[1] + math.cos(yaw) * at[2]
			if found == nil and kit.probe(x, y, z, px, py, z) ~= true then
				local gx, gy, gz, _, _, up = feel(px, py, z, 0, 0, -1, 2.5)
				if gx ~= nil and up > 0.6 then found = { gx, gy, gz } end
			end
		end
		if found == nil then
			kit.log("no room for the Spider at " .. math.floor(x) .. " " .. math.floor(y) .. " " .. math.floor(z))
			return kit.toast("No room for the Spider here", true)
		end
		Crawler.walk = Walk.new(found[1], found[2], found[3], yaw, feel)
		Crawler.parts, Crawler.planned, Crawler.fallen = {}, false, 0
		Crawler.doors, Crawler.pushing, Crawler.room = {}, {}, {}
		follow()
	end
	Crawler.tilt, Crawler.view, Crawler.back = 0, nil, nil
	look(0)
	if kit.open_cam("spider", S.cx, S.cy, S.cz, S.pitch, S.yaw) then
		Crawler.state = "drive"
		kit.log("Spider " .. (Crawler.walk.steps == 0 and "launched" or "taken over again, " .. math.floor(Crawler.off()) .. " m off"))
	elseif Crawler.state == nil then
		Crawler.scrap()
	end
end

---------------------------------------------------------------- driving it

-- Doors. It leans on one and that swings open, away from it, by the order the bank heist mod and Leonida Dispatch use. How far one is open goes from -1 to 1,
-- and which way it turns for 1 is seen as it moves, and kept for each kind. A locked one stays locked, and is a wall like any other.
-- Asking the game for the door of a thing that is none can bring it down (VISE's notes on doors), and VISE's search for the nearest one goes through all doors of
-- the city: up to half a second. So only what is shaped like a door is searched for, once for each kind of door, and that is kept.
local function heading(ent)
	local ok, h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ent)
	return ok and type(h) == "number" and h or 0
end

local function an_id(id) return type(id) == "string" and id ~= "0" and id ~= "0x0" and id ~= "0x0000000000000000" end

local function ratio_of(d)
	local ok, ratio = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", d.id)
	return ok and type(ratio) == "number" and ratio or nil
end

local function locked(d)
	if Crawler.no_doors then return false end -- then it does not move, which is as good
	local ok, found, flags = call("VISE::_DOOR_GET_INFO", "u64->b,u32,f32,f32", d.id)
	if not ok then Crawler.no_doors = true end
	return ok and found == true and type(flags) == "number" and math.floor(flags) % 2 == 1
end

-- As high as a door, as wide, and flat.
local function door_shaped(model)
	local size = kite.box(model)
	if size == nil then return false end
	local wide, thin = math.max(size[1], size[2]), math.min(size[1], size[2])
	return size[3] > 1.6 and size[3] < 3.6 and wide > 0.55 and wide < 2.7 and thin < 0.5
end

-- Whether things of this kind are doors, seen from one of them: then it is on the list just where it stands. Returns its id.
local function search(ent, model)
	if Crawler.no_doors or not door_shaped(model) then return nil end
	local x, y, z = kit.coords(ent)
	if x == nil then return nil end
	local clock = type(vise.perf) == "table" and vise.perf.now_ms or nil
	local before = clock ~= nil and clock() or 0
	local ok, id = call("VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64", x, y, z, 0.3)
	if not ok then
		Crawler.no_doors = true
		kit.log("doors: this VISE has no list of them, so the Spider pushes none open. 1.1.0 has one")
		return nil
	end
	kit.log("doors: " .. model .. (an_id(id) and " is a door" or " is none") .. ", searched for " .. math.floor((clock ~= nil and clock() or 0) - before) .. " ms")
	if not an_id(id) then return nil end
	if #kit.save.doors < 4000 then
		kit.save.doors = kit.save.doors .. model .. " "
		kit.write()
	end
	return id
end

-- What a ray hit, if that is a door.
local function door_of(ent)
	local d = Crawler.doors[ent]
	if d ~= nil and (d.id ~= nil or S.clock < d.again) then return d.id ~= nil and d or nil end
	Crawler.doors[ent] = { again = S.clock + 5 }
	if not kit.exists(ent) then return nil end
	local ok, thing = call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
	if not ok or thing ~= true then return nil end
	local ok2, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
	if not ok2 or not an_id(model) or Crawler.others[model] then return nil end
	local id = nil
	if string.find(Crawler.KINDS .. kit.save.doors, model, 1, true) ~= nil then
		local ok3, its = call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", ent) -- only for kinds that are doors for certain
		if ok3 then id = its end
	else
		id = search(ent, model)
		if id == nil then Crawler.others[model] = true end
	end
	if not an_id(id) then return nil end
	d = { ent = ent, id = id, model = model, again = 0 }
	Crawler.doors[ent] = d
	return d
end

local function swing(d)
	d.said = S.clock
	call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", d.id, d.way + 0.0, false, 2)
end

-- x, y: where it was hit; ax, ay: straight into the door from there, away from the Spider.
local function push(d, x, y, ax, ay)
	local ratio = ratio_of(d)
	d.again = S.clock + 8
	if ratio == nil then return end
	if locked(d) then
		kit.log("door: locked, stays shut")
		kit.toast("This door is locked", true)
		return
	end
	if math.abs(ratio) > 0.7 then return end -- open already
	-- Whether it is pushed the way the door faces, or against that. One kind of door opens that way for 1, another for -1: as the last one did, until seen.
	local h = heading(d.ent)
	d.side = -math.sin(h) * ax + math.cos(h) * ay >= 0 and 1 or -1
	d.way = d.side * (Crawler.turns[d.model] or Crawler.turn)
	d.x, d.y, d.ax, d.ay, d.from, d.tries, d.sure, d.done = x, y, ax, ay, ratio, 1, false, nil
	d.last, d.moved_at = ratio, S.clock
	Crawler.pushing[d.ent] = d
	kit.log("door: pushed open, at " .. math.floor(ratio * 100) .. " %")
	swing(d)
end

-- Which way it really goes, from where a ray meets it now: further off than when it was shut, or nearer. What the game says about how it is turned does not
-- help: the two halves of a double door went opposite ways by that.
local function judge(d, x, y)
	if d.sure or math.abs(d.last - d.from) < 0.05 then return end
	local gone = (x - d.x) * d.ax + (y - d.y) * d.ay
	if math.abs(gone) < 0.045 then return end
	d.sure = true
	if gone < 0 then
		if d.tries > 1 then return end
		kit.log("door: comes towards it, the other way then")
		d.way, d.tries, d.from, d.moved_at = -d.way, 2, d.last, S.clock
		swing(d)
	end
	Crawler.turn = d.way * d.side
	Crawler.turns[d.model] = Crawler.turn
end

-- Goes on until the door is open and it has gone through. Returns whether there is more to do.
local function tend(d)
	local w = Crawler.walk
	local off = math.sqrt((w.x - d.x) * (w.x - d.x) + (w.y - d.y) * (w.y - d.y))
	if off > 1.5 or not kit.exists(d.ent) then return false end
	local ratio = ratio_of(d)
	if ratio == nil then return false end
	if math.abs(ratio - d.last) > 0.01 then d.last, d.moved_at = ratio, S.clock end
	local still = S.clock - d.moved_at
	if still > 0.7 and math.abs(ratio) < 0.2 and d.done == nil then
		if d.tries < 3 then
			-- Not this way: some only open to one side.
			d.way, d.tries, d.sure, d.moved_at = -d.way, 3, true, S.clock
			swing(d)
			return true
		end
		kit.log("door: does not move, at " .. math.floor(ratio * 100) .. " %")
		return false
	end
	if d.done == nil and (math.abs(ratio) > 0.8 or (still > 1 and math.abs(ratio) >= 0.2)) then
		d.done = S.clock
		kit.log("door: open, " .. math.floor(ratio * 100) .. " %")
	end
	if d.done ~= nil and S.clock - d.done > 2.5 then return false end
	if S.clock - d.said > 0.5 then swing(d) end -- some fall shut by themselves
	return true
end

-- Sees to the doors it is pushing, and looks for one in its way: ahead of its middle, its left and its right in turn, further ahead the faster it goes.
-- Returns how much of its speed it may keep: it waits in front of a door until that has made room, and backs off from one that opens towards it.
Crawler.doorway = function(go, side, fast)
	for ent, d in pairs(Crawler.pushing) do
		if not tend(d) then Crawler.pushing[ent] = nil end
	end
	local w, much = Crawler.walk, math.sqrt(go * go + side * side)
	local m = w.m
	if w.air or m[9] < 0.7 or much < 0.1 then
		Crawler.room = {}
		return 1
	end
	local dx, dy = m[1] * side + m[2] * go, m[4] * side + m[5] * go
	local l = math.sqrt(dx * dx + dy * dy)
	if l < 0.05 then return 1 end
	dx, dy = dx / l, dy / l
	Crawler.lane = Crawler.lane % 3 + 1
	local off, far = (Crawler.lane - 2) * 0.1, 0.35 + much * fast * 0.25
	local x, y = w.x - dy * off, w.y + dx * off
	local hit, ent, hx, hy, _, nx, ny = kit.probe(x, y, w.z, x + dx * far, y + dy * far, w.z)
	local room = Crawler.room
	room[Crawler.lane] = nil
	if hit == true and hx ~= nil and ent ~= nil then
		local d = door_of(ent)
		if d ~= nil and Crawler.pushing[ent] == nil and S.clock >= d.again then
			local flat = math.sqrt((nx or 0) * (nx or 0) + (ny or 0) * (ny or 0))
			if flat > 0.5 then push(d, hx, hy, -nx / flat, -ny / flat) else push(d, hx, hy, dx, dy) end
		end
		if Crawler.pushing[ent] ~= nil then
			room[Crawler.lane] = math.sqrt((hx - x) * (hx - x) + (hy - y) * (hy - y))
			judge(d, hx, hy)
		end
	end
	local free = math.min(room[1] or 9, room[2] or 9, room[3] or 9)
	return clamp((free - 0.2) / (0.1 + much * fast * 0.12), -0.7, 1)
end

-- The needle: whoever is on foot right in front of it goes down for a while, guards too. Right at somebody's feet it does not matter which way it looks.
Crawler.jab = function()
	if S.clock < (Crawler.stab_at or 0) then return kit.toast("Needle: ready in " .. math.ceil(Crawler.stab_at - S.clock) .. " s", true) end
	local w, best, near, first, me = Crawler.walk, nil, 0, 9, kit.player()
	local mx, my = nil, nil
	if me ~= nil then mx, my = kit.coords(me) end
	if mx == nil then return end
	local count, close, why = 0, 99, ""
	for _, ped in ipairs(kit.people(w.x, w.y, w.z, 6)) do
		local x, y, z = kit.coords(ped)
		-- Never you: not by your handle, and not whoever is exactly where you are, should the game know you by another one.
		local you = ped == me or (x ~= nil and (x - mx) * (x - mx) + (y - my) * (y - my) < SELF * SELF)
		if you and ped ~= me and not Crawler.twin then
			Crawler.twin = true
			kit.log("needle: the list has you by another handle: left out")
		end
		if x ~= nil and not you then
			local dx, dy = x - w.x, y - w.y
			local off, fine = math.sqrt(dx * dx + dy * dy), kit.free(ped, true)
			local ahead = off < 0.05 and 1 or (dx * w.m[2] + dy * w.m[5]) / off
			-- The nearest one, and of two as near the one in front.
			if fine and off < STAB and (off < CLOSE or ahead > 0.3) and off - ahead * 0.3 < first and math.abs(z - w.z) < 2.2 then best, near, first = ped, off, off - ahead * 0.3 end
			count = count + 1
			if off < close then close, why = off, (fine and "" or ", down already or in a car") .. (off < STAB and ahead <= 0.3 and ", behind it" or "") .. (math.abs(z - w.z) >= 2.2 and ", another floor" or "") end
		end
	end
	if best == nil then
		kit.log("needle: nobody within reach, " .. count .. " near" .. (count > 0 and ", the nearest " .. math.floor(close * 100) .. " cm off" .. why or ""))
		return kit.toast("Nobody within reach of the needle", true)
	end
	if not kit.spend(2) then return end
	Crawler.stab_at = S.clock + REST
	Walk.jump(w, 1.2)
	kit.sound("lock_won", 0.5)
	local bx, by = kit.coords(best)
	call("PED::_REMOVE_KNOCKED_OUT_STATE", "h->", best) -- left over from an earlier time
	call("PED::SET_PED_CAN_RAGDOLL", "h,b->", best, true)
	local ok = call("TASK::TASK_KNOCKED_OUT", "h,f32,b->", best, OUT + 0.0, true)
	table.insert(ASLEEP, { ped = best, till = S.clock + OUT, look = S.clock + 1, tries = 1 })
	Crawler.mind, Crawler.downs = S.clock + OUT + 5, 0
	local far = bx ~= nil and math.sqrt((bx - mx) * (bx - mx) + (by - my) * (by - my)) or -1
	kit.log("needle: somebody " .. math.floor(near * 100) .. " cm off, " .. math.floor(far * 100) .. " cm from you, " .. (ok and "told to go down" or "the game would not do it"))
	kit.toast(ok and "Out cold" or "The needle did nothing", not ok)
end

local function dead(ped)
	local ok, yes = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
	return not ok or yes == true
end

local function down(ped)
	local ok, limp = call("PED::IS_PED_RAGDOLL", "h->b", ped)
	local ok2, out = call("PED::WAS_PED_KNOCKED_OUT", "h->b", ped)
	return (ok and limp == true) or (ok2 and out == true)
end

-- Gets those up whose time is over. And you, should you ever be the one who went down: lying there with the mod's camera up you could do nothing at all.
Crawler.wake = function()
	for i = #ASLEEP, 1, -1 do
		local it = ASLEEP[i]
		if it.look ~= nil and S.clock >= it.look then
			it.look = nil
			if kit.exists(it.ped) and not dead(it.ped) and not down(it.ped) then
				kit.log("needle: they are still up" .. (it.tries == 1 and ", once more" or ": the game does not let go of them"))
				if it.tries == 1 then
					-- What the game has them do comes first: that is ended, and then they go down.
					it.tries, it.look = 2, S.clock + 1
					call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", it.ped, false, false)
					call("TASK::TASK_KNOCKED_OUT", "h,f32,b->", it.ped, OUT + 0.0, true)
				end
			end
		end
		if S.clock >= it.till then
			table.remove(ASLEEP, i)
			if kit.exists(it.ped) and not dead(it.ped) then call("PED::_REMOVE_KNOCKED_OUT_STATE", "h->", it.ped) end
		end
	end
	if S.clock > (Crawler.mind or -1) or S.clock < (Crawler.next_mind or 0) then return end
	Crawler.next_mind = S.clock + 0.3
	local me = kit.player()
	if me == nil or dead(me) then return end
	local ok, limp = call("PED::IS_PED_RAGDOLL", "h->b", me)
	local ok2, out = call("PED::WAS_PED_KNOCKED_OUT", "h->b", me)
	-- Once the game has let go of the mark, lying there still counts.
	if not (ok and limp == true and ((ok2 and out == true) or Crawler.downs > 0)) then
		Crawler.downs = 0
		return
	end
	Crawler.downs = Crawler.downs + 1
	if Crawler.downs == 1 then
		kit.log("needle: you are the one who went down; getting you up")
		kit.toast("You got knocked out. Getting you up", true)
		if S.mode ~= nil then kit.close_cam() end -- which also lets go of you
		call("PED::_REMOVE_KNOCKED_OUT_STATE", "h->", me)
	elseif Crawler.downs % 6 == 0 then
		kit.log("needle: you are still down: told to stand up at once")
		call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
end

Crawler.steer = function(dt)
	local busy = ctl.scan or S.deck or S.puzzle ~= nil
	if ctl.hit("RS") and not busy then
		ctl.after = 0.3
		return Crawler.home()
	end
	if (ctl.key(KEY.leave) or (ctl.hit("B") and not ctl.scan)) and not S.deck then
		ctl.after = 0.3
		return kit.close_cam()
	end
	local w = Crawler.walk
	local go, side, turn = 0, 0, 0
	if S.puzzle == nil then
		go, side = kit.axis(KEY.back, KEY.fwd, "LY"), kit.axis(KEY.left, KEY.right, "LX")
		turn = kit.axis(KEY.look_right, KEY.look_left, "RX", true) * 2.8
		Crawler.tilt = clamp(Crawler.tilt + kit.axis(KEY.look_down, KEY.look_up, "RY") * 1.5 * dt, -1, 0.85)
		if not busy then
			if ctl.hit("A") or ctl.key(KEY.jump) then Walk.jump(w, JUMP) end
			if ctl.hit("X") or ctl.key(KEY.jab) then Crawler.jab() end
		end
	end
	local much = math.sqrt(go * go + side * side)
	if much > 1 then go, side = go / much, side / much end
	local fast = PACE + (RUN - PACE) * clamp(ctl.stick("RT") + (vise.input.is_down(KEY.fast) and 1 or 0), 0, 1)
	fast = fast * Crawler.doorway(go, side, fast)
	-- In small steps, or a slow picture would have it miss its footing.
	local parts = math.max(1, math.ceil(dt / 0.051))
	for _ = 1, parts do Walk.step(w, dt / parts, go * fast, side * fast * 0.85, turn, feel) end
	follow()
	Crawler.fallen = w.air and Crawler.fallen + dt or 0
	if Crawler.fallen > 5 then return Crawler.home("The Spider is lost, there is another") end
	if Crawler.off() > kite.reach() then
		kit.toast("The Spider is out of reach", true)
		return kit.close_cam()
	end
	look(dt)
	kit.place_cam()
end

-- Every frame.
Crawler.run = function(dt)
	Crawler.wake()
	if Crawler.state == nil and #Crawler.asked == 0 then return end
	kite.build(Crawler)
	if Crawler.state == nil then return end
	Crawler.dress()
	if Crawler.state == "wait" then
		-- It settles, and then sits still: nothing to do but to see now and then whether what it sits on is still there.
		if S.clock < Crawler.awake then
			Walk.step(Crawler.walk, dt, 0, 0, 0, feel)
			follow()
		else
			if S.clock < (Crawler.next_check or 0) then return end
			Crawler.next_check = S.clock + 1
			if Walk.held(Crawler.walk, feel) < 3 then Crawler.awake = S.clock + 3 end
			Crawler.far = Crawler.off() > kite.reach() * 1.5 and Crawler.far + 1 or 0
			if Crawler.far > 3 then return Crawler.home("The Spider lost your signal and came home") end
		end
	end
	place()
	local m = Crawler.walk.m
	call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", Crawler.x + m[2] * 0.2, Crawler.y + m[5] * 0.2, Crawler.z + m[8] * 0.2, 150, 205, 255, 0.9, 2.5)
end

---------------------------------------------------------------- what is said about it

Crawler.line = function()
	local wait = Crawler.ready_at - S.clock
	if wait > 0 then return "SPIDER ready in " .. math.ceil(wait) .. " s", true end
	if Crawler.state == "wait" then return "SPIDER " .. math.floor(Crawler.off()) .. " m", false end
	return nil
end

Crawler.hint = function()
	if ctl.pad then
		return "SPIDER   Left stick walks, climbs   " .. ctl.name("RT") .. " run   " .. ctl.name("A") .. " jump   " .. ctl.name("X") .. " needle   " .. ctl.name("B") .. " leave it   " .. ctl.name("RS") .. " pack up"
	end
	return "SPIDER   " .. ctl.four("fwd", "left", "back", "right") .. " walk, climb   " .. ctl.four("look_up", "look_left", "look_down", "look_right") .. " look   " .. ctl.say("fast") .. " run   " .. ctl.say("jump")
		.. " jump   " .. ctl.say("jab") .. " needle   " .. ctl.say("leave") .. " leave it   " .. ctl.say("spider") .. " pack up"
end

-- Its line in the app.
Crawler.row = function(launch)
	local wait, sits = math.max(0, math.ceil(Crawler.ready_at - S.clock)), Crawler.state == "wait"
	return { name = "Spider", icon = "spider", none = wait > 0 or Crawler.lost == true, wait = wait, verb = sits and "GO BACK TO IT" or "LAUNCH",
		state = Crawler.lost and "NONE" or wait > 0 and wait .. " S" or sits and math.floor(Crawler.off()) .. " M OFF" or nil,
		note = wait > 0 and "Ready in " .. wait .. " s" or "climbs walls, opens doors, hacks, and has a needle", act = launch }
end

return Crawler
