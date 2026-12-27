-- PATCHBAY 0.71.3 - a city-hacking mod for VISE Luau (single-player only).
-- By @abyssalcurse, MIT license. Original code, names and interface. Contains no game files.
--
-- Phone       open the Patchbay app (lib/patchbay_app.luau): arrows or d-pad to move, Enter or A to run, Backspace or B to close
-- Hold Z      scan: puts four corners around the car or person you aim at; 1-9 runs a hack on it
-- T           next target while scanning
-- B           open / close the app while the phone is out (O / P change page, 1-9 pick)
-- U           launch / recall the Kite (a small flying camera you can hack from)
-- C           the Kite's cell jammer (lib/patchbay_jammer.luau)
-- Backspace   leave a camera, remote drive or lock
--
-- Written in the part of Luau that plain Lua also accepts, so tests/run.js can run it. Everything runs inside on_tick.
-- Drawing goes through VISE's ui_kit_draw, in the game's own frame. If it cannot draw: the game's subtitles and tips.
-- Cameras, alarm panels, safes, locks, letters and more are in lib/, the sounds in patchbay_sounds.

-- As they come. They can be changed in the app and from the pause menu (lib/patchbay_keys.luau).
local KEY = {
	scan = "Z", next_target = "T", deck = "B", kite = "U", jam = "C", leave = "BACKSPACE",
	page_prev = "O", page_next = "P",
	fwd = "W", back = "S", left = "A", right = "D", up = "Y", down = "N",
	look_up = "I", look_down = "K", look_left = "J", look_right = "L",
	rotate = "O", abort = "P", picture = "V", run = "ENTER",
}

local PI = math.pi
local DIGITS = { "1", "2", "3", "4", "5", "6", "7", "8", "9" }
local EXPLOSION_TAG = 0

local function log(text)
	vise.log(string.sub("patchbay: " .. text, 1, 250)) -- VISE takes at most 256 bytes a line
end

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

---------------------------------------------------------------- saved progress

local save = {
	credits = 0,
	experimental = false, trace_on = true, markers = true, cars = true, text_mode = false,
	panel = false, radio = true, vol_radio = 100, vol_hacks = 100, vol_app = 100, cuffs = true, cuff_state = "", roam_state = "", alarm_state = "", code_state = "", disarm_state = "", safe_state = "", atm_state = "", close_state = "", panels = {}, drone_model = "", drone_asked = 0,
	pad_scan = 1, tap_scan = false, drone_look = true, phone_screen = true, screen_state = "", binds = "",
}

-- How far everything goes. These were six upgrades to buy once; now everyone has all of them.
local CHARGE, REFILL = 12, 0.484 -- the most you can hold, and how much comes back in a second
local RANGE, RADIUS, TETHER = 105, 65, 240 -- the scanner, the NEARBY page and the Kite, in metres

local function load_save()
	local data = vise.storage.get("save")
	if type(data) ~= "table" then return end
	for key, default in pairs(save) do
		if type(data[key]) == type(default) then save[key] = data[key] end
	end
end

local save_refused = false

local function write_save()
	local ok, kept = pcall(vise.storage.set, "save", save)
	if (not ok or kept == false) and not save_refused then
		log("progress was not saved: " .. tostring(kept))
		save_refused = true
	end
end

---------------------------------------------------------------- session state

local S = {
	charge = CHARGE, trace = 0, clock = 0,
	scanning = false, targets = {}, picked = nil, scan_timer = 0,
	deck = false, page = 1, row = 1, from_phone = false, puzzle = nil,
	mode = nil, -- nil, "kite", "drive", "watch" or "cctv"
	cam = nil, cx = 0, cy = 0, cz = 0, pitch = 0, yaw = 0, speed = 0, ride = nil,
	frozen = nil, jammed = nil, dark = nil, -- dark: when the lights come back
	cool = {}, -- when each hack can be used again
	cars = {}, squads = {}, removed = {}, ours = {}, effects = {}, toasts = {}, profiles = {}, profile_count = 0, bothered = {}, acting = {},
	mine = {}, opened = {}, -- cars you have driven, and cars Unlock has opened
}

local view = {} -- what gets drawn this tick
local drawable, Draw = pcall(require, "ui_kit_draw")
local wheel = { jobs = {}, ghosts = {}, told = 0 } -- driving hacked cars, further down
local near = { cars = {}, people = {}, lists = {}, rang = {}, at = -9 } -- all that is around you, for the app, further down
local kite = { parts = {}, asked = {}, ready_at = 0, state = nil } -- the drone itself, further down
local hud = { frames = 0, seen = 0, age = 0, text = false, line = "", hold = 0, greeted = false, warmed = 0 }

local function toast(text, bad)
	table.insert(S.toasts, { text = text, bad = bad == true, left = 3.5 })
	if #S.toasts > 3 then table.remove(S.toasts, 1) end
end

---------------------------------------------------------------- natives

local fails = {}

-- Runs one native. Three errors in a row switch that native off for the session,
-- so a function this build does not have cannot spam the log or stall a tick.
local function call(name, sig, ...)
	if (fails[name] or 0) >= 3 then return false end
	local r = { pcall(vise.native.call, name, sig, ...) }
	if not r[1] then
		local why = tostring(r[2])
		fails[name] = (fails[name] or 0) + 1
		-- "internal" means the game itself faulted inside the call, so never try that one again.
		-- It also leaves the game stuck: on 2026-12-22 the game closed itself 30 seconds after each one.
		if string.find(why, "internal", 1, true) ~= nil then
			fails[name] = 3
			toast("A game call failed. The game may close in 30 s: save now", true)
		end
		log(name .. " failed: " .. why)
		if fails[name] >= 3 then log(name .. " is switched off until the script reloads") end
		return false
	end
	fails[name] = 0
	return true, r[2], r[3], r[4]
end

local function player()
	local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
	if ok and vise.native.handle_valid(ped) then return ped end
	return nil
end

-- Something the mod has deleted must never be asked about again, not even whether it exists: the game would
-- look at freed memory, and enough of that brings it down (VISE's notes on this build).
local function exists(ent)
	if ent == nil or S.removed[ent] ~= nil or not vise.native.handle_valid(ent) then return false end
	local ok, yes = call("ENTITY::DOES_ENTITY_EXIST", "h->b", ent)
	return ok and yes == true
end

-- Cars and people can despawn at any moment, so every position lookup checks first.
local function coords(ent)
	if not exists(ent) then return nil end
	local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ent, true)
	if ok and type(x) == "number" then return x, y, z end
	return nil
end

-- VEHICLE::GET_CLOSEST_VEHICLE is not used here on purpose. Now and then it faults inside the game, and
-- the game then closes itself 30 seconds later.

local function human(ped)
	local ok, yes = call("PED::IS_PED_HUMAN", "h->b", ped)
	return not ok or yes == true
end

-- The nearest person, animals left out. seated = true also looks inside cars: the first switch after
-- the output is off in every script seen so far, and people in cars are never returned with it off.
local function closest_person(x, y, z, radius, seated)
	local out = buffer.create(16)
	local ok, found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
		x, y, z, radius, true, true, out, seated == true, true, true, true)
	if not ok or found ~= true then return nil end
	local ped = buffer.readstring(out, 0, 16)
	if exists(ped) and ped ~= player() and human(ped) then return ped end
	return nil
end

local function car_of(ped)
	local ok, veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
	if ok and exists(veh) then return veh end
	return nil
end

-- The person lookup has four on/off switches after its output, and nobody has written down what they do.
-- One of the 16 settings may return people in cars. They are tried in turn while scanning; the first one
-- that finds a driver is kept.
local seats = { try = 0, found = nil }

local function driven_car(x, y, z, radius)
	local setting = seats.found
	if setting == nil then
		if seats.try >= 16 * 7 then return nil end
		setting = seats.try % 16
		seats.try = seats.try + 1
		if seats.try == 16 * 7 then log("no setting of the person lookup finds drivers") end
	end
	local function on(bit) return math.floor(setting / bit) % 2 == 1 end
	local out = buffer.create(16)
	local ok, found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
		x, y, z, radius, true, true, out, on(1), on(2), on(4), on(8))
	if not ok or found ~= true then return nil end
	local ped = buffer.readstring(out, 0, 16)
	if not exists(ped) or ped == player() then return nil end
	local veh = car_of(ped)
	if veh ~= nil and seats.found == nil then
		seats.found = setting
		log("drivers found with person setting " .. setting)
	end
	return veh
end

-- Every vehicle in a box around a point, parked or driven: a box, a list to fill, "fill the list", and then
-- each item number in the list is turned into its vehicle.
-- Returns nil when that does not work on this build. It gets six tries.
local FILL_FROM_BOX = "0xD0BFF476779E8E5E" -- ENTITY::_GET_ENTITY_ALL_IN_VOLUME
local ITEM_TO_ENTITY = "0x2B1050F111FB3F50" -- MISC::_GET_ENTITY_FROM_ITEM
local area = { set = nil, box = nil, at = 0, tries = 0, empty = 0, items = 0, entities = 0, works = false, off = false, cars = {} }

local function drop_box()
	if area.box ~= nil then call("VOLUME::DELETE_VOLUME", "i32->", area.box) end
	area.box = nil
end

local function area_cars(x, y, z)
	if area.off or not save.cars then return nil end
	if S.clock < area.at then return area.works and area.cars or nil end
	area.at = S.clock + 0.4
	if area.set == nil then
		local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
		if not ok or type(set) ~= "number" or set == 0 then
			area.off = true
			log("area list: no list to fill")
			return nil
		end
		area.set = set
	end
	if area.box == nil or math.abs(x - area.x) > 6 or math.abs(y - area.y) > 6 then
		drop_box()
		local side = RANGE * 2 + 20
		local ok, box = call("VOLUME::_CREATE_VOLUME_BY_HASH", "u32,v3,v3,v3->i32", vise.joaat("volbox"),
			x, y, z, 0, 0, 0, side, side, 50)
		if not ok or type(box) ~= "number" or box == 0 then
			area.off = true
			log("area list: no box")
			return nil
		end
		area.box, area.x, area.y = box, x, y
	end
	call("ITEMSETS::_CLEAR_ITEMSET", "i32->", area.set)
	local ok, count = call(FILL_FROM_BOX, "i32,i32,i32->i32", area.box, area.set, 2)
	local cars, got = {}, 0
	if ok and type(count) == "number" then
		for i = 0, math.min(count, 100) - 1 do
			-- The list comes second here, as in the studio's earlier games; if that gives nothing, first.
			local a, b = i, area.set
			if area.swapped then a, b = b, a end
			local ok2, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", a, b)
			if not ok2 then break end
			if type(item) == "number" and item ~= 0 and item ~= -1 then
				area.items, got = area.items + 1, got + 1
				local ok3, ent = call(ITEM_TO_ENTITY, "i32->h", item)
				if not ok3 then break end
				if exists(ent) then
					area.entities = area.entities + 1
					local ok4, is_car = call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", ent)
					if ok4 and is_car == true then table.insert(cars, ent) end
				end
			end
		end
		-- Asked the wrong way round, at most a stray entry comes back.
		if not area.works and count > 0 and got * 2 < count then area.swapped, cars = not area.swapped, {} end
	end
	if #cars > 0 and not area.works then
		area.works = true
		log("area list works: " .. #cars .. " of " .. count .. " entries are vehicles")
	end
	if not area.works then
		-- An empty street is no failure, so it hardly counts.
		if ok and count == 0 then area.empty = area.empty + 1 else area.tries = area.tries + 1 end
		if not ok or area.tries >= 6 or area.empty >= 40 then
			area.off = true
			log("area list: no cars in " .. (area.tries + area.empty) .. " tries (last count " .. tostring(count) .. ", items " .. area.items
				.. ", entities " .. area.entities .. ")")
			drop_box()
		end
		return nil
	end
	area.cars = cars
	return cars
end

-- The vehicles in a box anywhere, once. Only for places the box around you does not reach.
local function vehicles_in(x, y, z, side)
	if area.off or area.set == nil then return {} end
	local ok, box = call("VOLUME::_CREATE_VOLUME_BY_HASH", "u32,v3,v3,v3->i32", vise.joaat("volbox"), x, y, z, 0, 0, 0, side, side, 30)
	if not ok or type(box) ~= "number" or box == 0 then return {} end
	call("ITEMSETS::_CLEAR_ITEMSET", "i32->", area.set)
	local ok2, count = call(FILL_FROM_BOX, "i32,i32,i32->i32", box, area.set, 2)
	local cars = {}
	if ok2 and type(count) == "number" then
		for i = 0, math.min(count, 100) - 1 do
			local a, b = i, area.set
			if area.swapped then a, b = b, a end
			local ok3, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", a, b)
			if ok3 and type(item) == "number" and item ~= 0 and item ~= -1 then
				local ok4, ent = call(ITEM_TO_ENTITY, "i32->h", item)
				if ok4 and exists(ent) then table.insert(cars, ent) end
			end
		end
	end
	call("VOLUME::DELETE_VOLUME", "i32->", box)
	return cars
end

-- Every person on foot around you, from the same kind of list as the vehicles. It is gone through in small
-- batches, one per scan, and what someone is (person, animal) is only asked once. You are in the list too,
-- so when a whole list goes by without you, it does not work on this build.
local folk = { set = nil, at = 0, i = nil, total = 0, got = 0, known = {}, count = 0, list = {}, new = {},
	met = false, works = false, off = false, tries = 0, swapped = false }

local function start_folk(x, y, z)
	if folk.set == nil then
		local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
		if not ok or type(set) ~= "number" or set == 0 then
			folk.off = true
			return
		end
		folk.set = set
	end
	local side = RANGE * 2 + 20
	local ok, box = call("VOLUME::_CREATE_VOLUME_BY_HASH", "u32,v3,v3,v3->i32", vise.joaat("volbox"), x, y, z, 0, 0, 0, side, side, 50)
	if not ok or type(box) ~= "number" or box == 0 then
		folk.off = true
		return
	end
	call("ITEMSETS::_CLEAR_ITEMSET", "i32->", folk.set)
	local ok2, count = call(FILL_FROM_BOX, "i32,i32,i32->i32", box, folk.set, 1) -- 1: people and animals
	call("VOLUME::DELETE_VOLUME", "i32->", box)
	if not ok2 or type(count) ~= "number" then count = 0 end
	folk.i, folk.total, folk.got, folk.new, folk.met = 0, math.min(count, 150), 0, {}, false
	if folk.count > 500 then folk.known, folk.count = {}, 0 end
end

local function look_at_folk(ent, me)
	if folk.known[ent] == nil then
		local ok, thing = call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
		local ok2, car = call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", ent)
		folk.known[ent], folk.count = ok and ok2 and thing ~= true and car ~= true and human(ent), folk.count + 1
	end
	if not folk.known[ent] then return end
	if ent == me then
		folk.met = true
		return
	end
	local ok, riding = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ent, false)
	local ok2, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", ent)
	if not (ok and riding == true) and not (ok2 and dead == true) then table.insert(folk.new, ent) end
end

local function area_people(x, y, z, most)
	if folk.off then return nil end
	if folk.i == nil and S.clock >= folk.at then start_folk(x, y, z) end
	if folk.i == nil then return folk.works and folk.list or nil end
	local me = player()
	for _ = 1, most or 20 do
		if folk.i >= folk.total then
			folk.i, folk.at = nil, S.clock + 0.3
			break
		end
		local a, b = folk.i, folk.set
		if folk.swapped then a, b = b, a end
		folk.i = folk.i + 1
		local ok, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", a, b)
		if ok and type(item) == "number" and item ~= 0 and item ~= -1 then
			local ok2, ent = call(ITEM_TO_ENTITY, "i32->h", item)
			if ok2 and exists(ent) then
				folk.got = folk.got + 1
				look_at_folk(ent, me)
			end
		end
	end
	if folk.i ~= nil then return folk.works and folk.list or nil end
	if folk.met and not folk.works then
		folk.works = true
		log("people list works: " .. #folk.new .. " people on foot around you")
	end
	if folk.works then
		folk.list = folk.new
		return folk.list
	end
	if folk.total > 0 and folk.got * 2 < folk.total then folk.swapped = not folk.swapped end
	folk.tries = folk.tries + 1
	if folk.tries >= 8 then
		folk.off = true
		log("people list: you are not in it (" .. folk.total .. " entries, " .. folk.got .. " found), so people are looked up one by one")
	end
	return nil
end

local function my_car()
	local me = player()
	if me == nil then return nil end
	return car_of(me)
end

local stalled = {} -- vehicle -> the stall it is in; switching an engine on ends it

local function engine(veh, on)
	if on and stalled[veh] ~= nil then
		stalled[veh] = nil
		call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "h,f32->", veh, 1.0)
	end
	return call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, on, true, false)
end

local function roll(veh, speed)
	return call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", veh, speed, false)
end

local function blast(x, y, z, scale)
	near.startle(x, y, z)
	return call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", x, y, z, EXPLOSION_TAG, scale, true, false, 0.3)
end

local function freeze_player(on)
	if on then
		local me = player()
		if me ~= nil and call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", me, true) then S.frozen = me end
	elseif S.frozen ~= nil then
		if exists(S.frozen) then call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", S.frozen, false) end
		S.frozen = nil
	end
end

---------------------------------------------------------------- aim and view

local function direction(pitch, yaw)
	local flat = math.cos(pitch)
	return -math.sin(yaw) * flat, math.cos(yaw) * flat, math.sin(pitch)
end

-- Camera position and angles (radians): the mod's own camera when one is up.
local function eye()
	if S.cam ~= nil then return S.cx, S.cy, S.cz, S.pitch, S.yaw end
	local ok, x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
	local ok2, rx, _, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
	if ok and ok2 and type(x) == "number" and type(rx) == "number" then return x, y, z, rx, rz end
	return nil
end

-- What a ray from one point to another hits first: whether anything, its handle, and where.
local function probe(x1, y1, z1, x2, y2, z2, how)
	local ok, ray = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", x1, y1, z1, x2, y2, z2, -1, player(), how or 4)
	if not ok or type(ray) ~= "number" or ray == 0 then return false end
	local hit, at, normal, ent = buffer.create(16), buffer.create(32), buffer.create(32), buffer.create(16)
	local ok2, state = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32", ray, hit, at, normal, ent, false)
	if not ok2 or state ~= 2 or buffer.readi32(hit, 0) == 0 then return false end
	return true, buffer.readstring(ent, 0, 16), buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8)
end

-- Whether something solid is between two points.
local function blocked(x1, y1, z1, x2, y2, z2)
	local hit = probe(x1, y1, z1, x2, y2, z2)
	return hit
end

-- The city's own cameras. Without the file for them, or with an old one, the mod does without.
local can_see, Cams = pcall(require, "patchbay_cams")
if can_see and Cams.first_version ~= 25 then can_see, Cams = false, "lib/patchbay_cams.luau is another version" end
if not can_see then
	log("no cameras: " .. tostring(Cams))
	Cams = { all = {}, things = function() return {} end, tend = function() end, leave = function() end }
end

local function project(x, y, z)
	local bx, by = buffer.create(4), buffer.create(4)
	local ok, on = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, bx, by)
	if not ok or on ~= true then return nil end
	return buffer.readf32(bx, 0), buffer.readf32(by, 0)
end

---------------------------------------------------------------- timed effects

-- step(dt) runs each tick while the effect lasts, then finish() runs once.
-- undo = true: finish() puts something back, so it also runs if the mod is unloaded early.
local function effect(seconds, step, finish, undo)
	table.insert(S.effects, { left = seconds, step = step, finish = finish, undo = undo })
end

local function run_effects(dt)
	for i = #S.effects, 1, -1 do
		local e = S.effects[i]
		e.left = e.left - dt
		if e.step ~= nil then e.step(dt) end
		if e.left <= 0 then
			table.remove(S.effects, i)
			if e.finish ~= nil then e.finish() end
		end
	end
end

---------------------------------------------------------------- money and trace

-- 1240 as $1,240.
local function dollars(n)
	local s, out = tostring(math.floor(n)), ""
	while #s > 3 do
		out = "," .. string.sub(s, #s - 2, #s) .. out
		s = string.sub(s, 1, #s - 3)
	end
	return "$" .. s .. out
end

-- Your money is the game's own: BuckMe, its bank account. The call and the account's number are the ones VISE's menu
-- and Leonida Exchange use. With 0 it only reads. Returns the new balance, or nil when there is no account (yet).
local BUCKME = 0x545AA73A

-- What goes in or out does so as a transaction of the game. Until 0.65.0 it was written right into the account: then its number is not
-- the one in the game's books, and the game refuses to pay with BuckMe until a save is loaded (VISE's notes).
local function buckme(amount)
	local ok, balance = call("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, 0)
	if not ok or type(balance) ~= "number" or balance < 0 then return nil end
	if amount ~= 0 then
		local before, there, moved = balance, call(amount > 0 and "VISE::_BANK_CREDIT" or "VISE::_BANK_DEBIT", "i64->i64", math.abs(amount))
		if there then
			if type(moved) ~= "number" or moved <= 0 then return nil end
			balance = amount > 0 and balance + moved or balance - moved
			-- The game books it a moment later.
			effect(4, nil, function()
				local now = buckme(0)
				if now ~= before then return end
				log("BuckMe: still " .. dollars(now) .. " after 4 s, not booked")
				toast("BuckMe did not book it. Load a save once, then it will", true)
			end)
		else
			-- A VISE without these calls.
			ok, balance = call("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, amount)
			if not ok or type(balance) ~= "number" or balance < 0 then return nil end
		end
	end
	S.money = balance
	return balance
end

-- Pays into BuckMe. Returns how much it took, or false.
local function pay(amount)
	local before = buckme(0)
	if before == nil or before + amount > 999999999 then return false end
	local after = buckme(amount)
	log("BuckMe: " .. dollars(before) .. " to " .. (after ~= nil and dollars(after) or "refused"))
	return after ~= nil and after > before and after - before
end

local function add_trace(amount)
	if not save.trace_on then return end
	S.trace = S.trace + amount * 0.4
	if S.trace < 100 then return end
	S.trace = 40
	local me = player()
	if me == nil then return end
	local ok, level = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
	if ok and type(level) == "number" and level < 5 then
		call("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", me, level + 1)
	end
	toast("Traced! The police know where you are", true)
end

---------------------------------------------------------------- cameras, Kite, remote drive

local CAMERA_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")

local function place_cam()
	call("CAMERA::SET_CAM_COORD", "i32,v3,b->", S.cam, S.cx, S.cy, S.cz, false)
	call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", S.cam, S.pitch, S.roll or 0, S.yaw, 2, false)
	-- Keeps the streets around the camera loaded, not only those around the player.
	call("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", S.cx, S.cy, S.cz, 0, 0, 0)
end

-- The picture the game itself gives its drones in a race. Which effect that is was found by LinuxStork (Grand Theft
-- Drone VI); it is switched the way VISE's menu kit switches the game's pause look.
local DRONE_LOOK = 0xF810C956

local function drone_look(on)
	if on == (S.look_on == true) then return end
	S.look_on = on
	local ok, playing = call("GRAPHICS::_IS_ANIMPOSTFX_STACKHASH_PLAYING", "u32->b", DRONE_LOOK)
	if ok and (playing == true) ~= on then
		call(on and "GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH" or "GRAPHICS::_STOP_ANIMPOSTFX_STACKHASH", "u32->", DRONE_LOOK)
	end
end

local function close_cam()
	if S.mode == "kite" then kite.let_go() end
	if S.mode == "drive" and S.ride ~= nil and wheel.jobs[S.ride] ~= nil then wheel.finish(S.ride, wheel.jobs[S.ride]) end
	if S.cam ~= nil then
		call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 250, true, false, 0)
		call("CAMERA::SET_CAM_ACTIVE", "i32,b->", S.cam, false)
		call("STREAMING::CLEAR_FOCUS", "->")
		call("CAMERA::DESTROY_CAM", "i32,b->", S.cam, false)
	end
	S.cam, S.mode, S.ride, S.speed, S.riding = nil, nil, nil, 0, false
	drone_look(false)
	freeze_player(false)
end

local function open_cam(mode, x, y, z, pitch, yaw)
	close_cam()
	local ok, cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_HASH, x, y, z, pitch, 0, yaw, mode == "kite" and 80.0 or 60.0, true, 2) -- a drone's camera sees wide
	if not ok or type(cam) ~= "number" or cam == 0 then
		toast("No camera available", true)
		return false
	end
	S.cam, S.mode = cam, mode
	S.cx, S.cy, S.cz, S.pitch, S.yaw, S.look, S.roll = x, y, z, pitch, yaw, 0, 0
	S.fly = { vx = 0, vy = 0, vz = 0, speed = 0, up = 0, off = 0 }
	call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
	call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 250, true, false, 0)
	place_cam()
	log("camera " .. tostring(cam) .. " opened for " .. mode)
	freeze_player(true)
	return true
end

local function heading_of(ent)
	local ok, h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ent)
	if ok and type(h) == "number" then return h end
	return 0
end

local function ride_on(mode, ent)
	local x, y, z = coords(ent)
	if x == nil then return false end
	if not open_cam(mode, x, y, z + 2, -0.15, heading_of(ent)) then return false end
	S.ride = ent
	return true
end

---------------------------------------------------------------- keyboard and controller

-- Everything that is played with goes through here. ctl.pad says which of the two was used last, so that the hints
-- on screen name the right buttons. One press may come both ways:
--   a keyboard that plays a controller (VISE has a plugin for it, some launchers do it themselves) presses buttons for keys. Unless there is a
--   controller one can hold, a button that comes right with a key or a mouse button does not count.
--   a controller that plays a keyboard (Steam Input) presses keys for buttons. There the button counts and the key does not.
local ctl = { pad = false, now = {}, edge = {}, long = {}, mute = {}, fell = {}, pressed_at = -9, acted_at = -9, busy_at = -9, busy_for = 0, scan = false, after = 0, row = 1 }

-- Every controller, whichever way it gets here (lib/patchbay_pads.luau).
do
	local ok, all = pcall(require, "patchbay_pads")
	ctl.input = ok and all.version == 5 and all or {} -- never vise.input by itself: see there
	if ctl.input == all then all.start({ call = call, log = log, busy = function() return S.deck or S.scanning or S.puzzle ~= nil end })
	else log("controllers: none, lib/patchbay_pads.luau is missing or another version. Copy the whole lib folder") end
end
ctl.BUTTONS = { "A", "B", "X", "Y", "LB", "RB", "LS", "RS", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }
ctl.PS = { A = "Cross", B = "Circle", X = "Square", Y = "Triangle", LB = "L1", RB = "R1", LS = "L3", RS = "R3", LT = "L2", RT = "R2" }
-- How the scanner is opened: what is held, what is pressed. The first always works, whichever is set: one press on that line of
-- the app used to leave the player with dead buttons.
ctl.WAYS = { { "LB", "DPAD_LEFT" }, { "RB", "DPAD_LEFT" }, { "LS", "RS" }, { nil, "DPAD_LEFT" } }

-- The game's own actions on the buttons the mod uses, as VISE's menu kit lists them, and those that would get in the
-- way while a camera is flown or a car is driven.
ctl.QUIET = { 0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666, 0xAC4BD4F1, 0xD9D0E1C0, 0x8FFC75D6, 0xCEFD9220,
	0xB2F377E8, 0xE30CD707, 0xDB096B85, 0x06052D11, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385, 0x9469BE68, 0xF6BB7378, 0x424BD2D2,
	0xFEFAB9B4, 0x22E0F7E7, 0x9785CE13 }
ctl.STILL = { 0x07CE1E61, 0xF84FA74F, 0xDE794E3E, 0xCEE12B50, 0xD0842EDF, 0xF78D7337, 0x9959A6F0, 0xF8982F00, 0x63A0D258, 0x65D24C98,
	0x889A626F, 0x4D8FB4C1, 0xFDA83190 }

-- What moves the phone's own screens: up, down, left, right, select, back, the two extra buttons and the two shoulders, each
-- in the three families the game has for them. From VISE's menu kit; Leonida Exchange (MIT) keeps its phone still this way.
ctl.PHONE = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52, 0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4,
	0x65F9EC5B, 0x82A9B758, 0xDEB34313, 0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6, 0x22A3B800, 0x156F7119,
	0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F, 0xD596CFB0, 0x771D6E13, 0x7C0162C0, 0xCBD5B26E, 0xE624C062, 0xE885EF16,
	0x110AD1D2, 0x91E9231C, 0x17BEC168 }
ctl.PHONE_KEYS = { "UP", "DOWN", "LEFT", "RIGHT", "ENTER", "SHIFT", "BACKSPACE", "R" }

ctl.block = function(list)
	for _, action in ipairs(list) do call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, action, false) end
end

-- A press of a key, unless it is only the echo of a button.
ctl.key = function(name)
	if not vise.input.just_pressed(name) or (ctl.real and S.clock - ctl.pressed_at < 0.2) then return false end
	ctl.acted_at = S.clock
	return true
end

ctl.update = function(dt)
	ctl.edge = {}
	local pads, new = ctl.input, false
	if pads.look ~= nil then
		-- All keys only while the page waits for one, or while a controller may be a keyboard that plays one.
		new = pads.look(S.clock, ctl.pad and KEY or nil, ctl.there and not ctl.real or ctl.waits ~= nil and ctl.waits())
		ctl.fell = pads.fell
		pads.tick(dt)
	end
	local there = type(pads.pad_is_down) == "function" and type(pads.pad_connected) == "function" and pads.pad_connected() == true
	if ctl.there and not there then ctl.pad, ctl.scan = false, false end -- it was unplugged
	if there ~= ctl.there or S.clock >= (ctl.kind_at or 0) then -- now and then, as another one may have come
		ctl.there, ctl.kind_at = there, S.clock + 1
		ctl.real = there and pads.real ~= nil and pads.real()
		if there then
			local kind = type(pads.pad_type) == "function" and pads.pad_type() or "xbox"
			-- "generic" is what the launcher hands to the game alone: Xbox ones come another way, so it is a PlayStation one.
			ctl.sony = kind == "dualsense" or kind == "dualshock" or kind == "generic"
			if kind ~= ctl.kind_told then
				ctl.kind_told = kind
				log("controller: " .. tostring(kind))
			end
		end
	end
	local fresh = false
	for _, b in ipairs(ctl.BUTTONS) do
		local down = there and pads.pad_is_down(b) == true
		if down and not ctl.now[b] then
			if not ctl.real and pads.keyed() then
				ctl.mute[b], ctl.muted = true, (ctl.muted or 0) + 1
				if ctl.muted == 12 and not ctl.heard then log("controller: its buttons always come together with keys, so they count as keys. Steam Input, or another helper?") end
			else
				fresh, ctl.pressed_at = true, S.clock
				ctl.heard = true
				if pads.count ~= nil then pads.count(b) end
				-- Its key was a moment faster, and has done it already. Not where two buttons belong together: no key does that.
				if S.clock - ctl.acted_at < 0.12 and not ctl.now.LB and not ctl.now.RB then ctl.mute[b] = true else ctl.edge[b] = true end
			end
		elseif not down then
			ctl.mute[b] = nil
		end
		ctl.long[b] = down and not ctl.mute[b] and (ctl.long[b] or 0) + dt or nil
		ctl.now[b] = down
	end
	if fresh then ctl.pad, ctl.kind_at = true, 0 elseif new and S.clock - ctl.pressed_at > 0.25 then ctl.pad = false end
end

-- A stick or trigger, 0 while the keyboard is in use.
ctl.stick = function(name)
	if not ctl.pad or type(ctl.input.pad_axis) ~= "function" then return 0 end
	local v = ctl.input.pad_axis(name)
	if type(v) ~= "number" or (v < 0.08 and v > -0.08) then return 0 end
	return v
end

-- Which key and button does what: ctl.hit, again, down, name, way, scan_pressed, app_pressed, scan_name, scan_names, say, four and help.
local can_set, Keys = pcall(require, "patchbay_keys")
if can_set and Keys.version ~= 5 then can_set, Keys = false, "lib/patchbay_keys.luau is another version" end
if can_set then
	Keys.start({ S = S, KEY = KEY, ctl = ctl, save = save, call = call, text = function(...) ctl.text(...) end, write = write_save, log = log, sound = function(name, loud) ctl.sound(name, loud) end, close = function() ctl.close_app() end,
		changed = function() if ctl.changed ~= nil then ctl.changed() end end })
else
	-- As it comes, and nothing to change.
	log("keys as usual, no page for them: " .. tostring(Keys))
	Keys = { load = function() end, show = function() end, leave = function() end, tend = function() end, forget_scan = function() end }
	ctl.hit = function(b) return ctl.edge[b] == true end
	ctl.again, ctl.down = ctl.hit, function(b) return ctl.now[b] == true end
	ctl.name = function(b) return ctl.sony and ctl.PS[b] or b end
	ctl.way = function() return ctl.WAYS[1] end
	ctl.scan_pressed = function() return ctl.now.LB and ctl.edge.DPAD_LEFT == true end
	ctl.app_pressed = function() return ctl.now.LB and ctl.edge.DPAD_UP == true end
	ctl.waiting = function() return ctl.now.LB end
	ctl.scan_name = function() return ctl.name("LB") .. " + D-pad left" end
	ctl.scan_names = ctl.scan_name
	ctl.say = function(id) return KEY[id] end
	ctl.four = function(a, b, c, d) return KEY[a] .. KEY[b] .. KEY[c] .. KEY[d] end
	ctl.help = function() return "Scan: hold Z or press " .. ctl.scan_name() end
end

-- What the player did, in vise.log: without it a session in which nothing seems to work leaves no trace.
ctl.note = function(what)
	ctl.notes = (ctl.notes or 0) + 1
	if ctl.notes <= 40 then log(math.floor(S.clock) .. " s: " .. what) end
end

local function axis(minus, plus, stick, turned)
	local v = 0
	if vise.input.is_down(minus) then v = v - 1 end
	if vise.input.is_down(plus) then v = v + 1 end
	if stick ~= nil then v = v + ctl.stick(stick) * (turned and -1 or 1) end
	return clamp(v, -1, 1)
end

-- Remote driving: how much to push on (below 0: brake) and to steer (above 0: left).
ctl.drive = function()
	return clamp(axis(KEY.back, KEY.fwd) + ctl.stick("RT") - ctl.stick("LT"), -1, 1), axis(KEY.right, KEY.left, "LX", true)
end

local function run_camera(dt)
	if S.mode == nil then return end
	if S.mode == "kite" and kite.state == "broken" then return kite.last_picture(dt) end
	if S.mode == "kite" and ctl.hit("Y") and not ctl.scan and not S.deck then
		ctl.after = 0.3
		return kite.home()
	end
	if (ctl.key(KEY.leave) or (ctl.hit("B") and not ctl.scan)) and not S.deck then
		ctl.after = 0.3
		close_cam()
		return
	end
	if S.puzzle == nil then
		local pace = S.mode == "cctv" and Cams.fov / Cams.WIDE or 1 -- slower when zoomed in
		S.pitch = clamp(S.pitch + axis(KEY.look_down, KEY.look_up, "RY") * 1.6 * pace * dt, -1.5, 1.5)
		if S.mode ~= "drive" then
			local turn = axis(KEY.look_right, KEY.look_left, "RX", true) * 1.8 * pace * dt
			S.yaw, S.look = (S.yaw + turn) % (2 * PI), S.look + turn
		end
	end

	if S.mode == "kite" then
		if ctl.hit("A") and not ctl.scan and not S.deck then kite.jam() end
		if ctl.hit("X") or ctl.key(KEY.picture) then save.drone_look = not save.drone_look write_save() end
		drone_look(save.drone_look)
		-- Flies like an FPV drone that levels itself: it takes a moment to pick up speed, glides on when you let go,
		-- and leans into its turns.
		local f = S.fly
		local dx, dy, dz = direction(S.pitch, S.yaw)
		local go, side = axis(KEY.back, KEY.fwd, "LY"), axis(KEY.left, KEY.right, "LX")
		local up = clamp(axis(KEY.down, KEY.up) + ctl.stick("RT") - ctl.stick("LT"), -1, 1)
		local turn = axis(KEY.look_right, KEY.look_left, "RX", true)
		local grip = (go == 0 and side == 0 and up == 0) and 1.1 or 1.8
		local keep = clamp(dt * grip, 0, 1)
		f.vx = f.vx + (dx * go * 26 + math.cos(S.yaw) * side * 16 - f.vx) * keep
		f.vy = f.vy + (dy * go * 26 + math.sin(S.yaw) * side * 16 - f.vy) * keep
		f.vz = f.vz + (dz * go * 26 + up * 11 - f.vz) * keep
		f.speed = math.sqrt(f.vx * f.vx + f.vy * f.vy + f.vz * f.vz)
		local lean = clamp(side * 0.3 - turn * (0.1 + f.speed / 26 * 0.5), -0.7, 0.7) -- above 0: to the right
		S.roll = S.roll + (lean - S.roll) * clamp(dt * 4, 0, 1)
		-- Coming down it slows by itself, unless it is flown at the ground.
		if go == 0 and f.ground ~= nil then f.vz = math.max(f.vz, -1.5 - 1.5 * math.max(0, S.cz - f.ground - 0.7)) end
		if kite.blocked(f, dt) then
			if f.speed > kite.TOUGH then return kite.crash() end
			f.vx, f.vy, f.vz = -0.25 * f.vx, -0.25 * f.vy, -0.25 * f.vz -- a bump
		end
		local nx, ny, nz = S.cx + f.vx * dt, S.cy + f.vy * dt, S.cz + f.vz * dt
		local me = player()
		local px, py, pz
		if me ~= nil then px, py, pz = coords(me) end
		if px == nil then
			close_cam()
			return
		end
		local ox, oy, oz = nx - px, ny - py, nz - pz
		local off, was = math.sqrt(ox * ox + oy * oy + oz * oz), f.off
		if off <= TETHER or off < was then
			S.cx, S.cy, S.cz, f.off = nx, ny, math.max(nz, pz - 10), off
		else
			f.vx, f.vy, f.vz = 0, 0, 0 -- the end of the signal
		end
		-- Not into the ground, nor into a slope that rises ahead.
		local out, normal = buffer.create(16), buffer.create(32)
		local ok, found = call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", S.cx, S.cy, S.cz + 2.5, out, normal)
		f.ground = ok and found == true and buffer.readf32(out, 0) or nil
		if f.ground ~= nil and S.cz < f.ground + 0.7 and S.cz > f.ground - 3 then
			if f.vz < -kite.TOUGH then return kite.crash() end
			S.cz, f.vz = f.ground + 0.7, math.max(0, f.vz)
		end
		f.up = S.cz - (f.ground or pz - 1)
	elseif S.mode == "cctv" then
		if not Cams.run(dt, ctl.scan or S.scanning or S.deck or S.puzzle ~= nil) then
			toast("Signal lost", true)
			close_cam()
			return
		end
	else
		local x, y, z
		if exists(S.ride) then x, y, z = coords(S.ride) end
		if x == nil then
			toast("Signal lost", true)
			close_cam()
			return
		end
		if S.mode == "drive" and wheel.jobs[S.ride] ~= nil then
			-- Someone is at the wheel and gets your keys as orders (wheel.remote). The camera swings round after the car.
			local off = (heading_of(S.ride) - S.yaw + PI) % (2 * PI) - PI
			S.yaw = (S.yaw + off * clamp(dt * 5, 0, 1)) % (2 * PI)
			local dx, dy = direction(0, S.yaw)
			S.cx, S.cy, S.cz = x - dx * 7, y - dy * 7, z + 2.8
		elseif S.mode == "drive" and S.riding then
			-- The driver still drives. The first push or turn is yours.
			local off = (heading_of(S.ride) - S.yaw + PI) % (2 * PI) - PI
			S.yaw = (S.yaw + off * clamp(dt * 5, 0, 1)) % (2 * PI)
			local push, steer = ctl.drive()
			if push ~= 0 or steer ~= 0 then
				S.riding, S.speed = false, 0
				if not wheel.remote(S.ride) then engine(S.ride, true) end
			end
			local dx, dy = direction(0, S.yaw)
			S.cx, S.cy, S.cz = x - dx * 7, y - dy * 7, z + 2.8
		elseif S.mode == "drive" then
			-- Nobody can be put at the wheel: pushed by hand.
			local push, steer = ctl.drive()
			if push == 0 then
				S.speed = S.speed * (1 - clamp(dt * 0.8, 0, 1))
			else
				S.speed = clamp(S.speed + push * 16 * dt, -10, 42)
			end
			local turn = steer * 1.5 * dt * clamp(S.speed / 8, -1, 1)
			if turn ~= 0 then
				S.yaw = (S.yaw + turn) % (2 * PI)
				call("ENTITY::SET_ENTITY_HEADING", "h,f32->", S.ride, S.yaw)
			end
			roll(S.ride, S.speed)
			local dx, dy = direction(0, S.yaw)
			S.cx, S.cy, S.cz = x - dx * 7, y - dy * 7, z + 2.8
		else
			-- Live view: a person's eyes, or just above the bonnet of a car. It turns with them.
			local ahead, up = 0.35, 0.65
			local ok, is_car = call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", S.ride)
			if ok and is_car == true then ahead, up = 0.9, 1.3 end
			local h = heading_of(S.ride)
			local dx, dy = direction(0, h)
			S.yaw = (h + S.look) % (2 * PI)
			S.cx, S.cy, S.cz = x + dx * ahead, y + dy * ahead, z + up
		end
	end
	place_cam()
end

---------------------------------------------------------------- locks

-- The games are in lib/patchbay_locks.luau; this hands them the buttons and the time, and plays what they want to be heard.
-- All directions are up, down, left, right.
local can_lock, Locks = pcall(require, "patchbay_locks")
if can_lock and type(Locks.page) ~= "function" then can_lock, Locks = false, "lib/patchbay_locks.luau is an old one" end
local lock = { bag = {}, refused = 0, KEYS = {}, ARROWS = { "UP", "DOWN", "LEFT", "RIGHT" } }

ctl.CODE = { "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }
ctl.changed = function()
	lock.KEYS = { KEY.look_up, KEY.look_down, KEY.look_left, KEY.look_right }
	ctl.CODE_NAMES = { [KEY.look_up] = "UP", [KEY.look_down] = "DOWN", [KEY.look_left] = "LEFT", [KEY.look_right] = "RIGHT" }
end
ctl.changed()

-- Plays one of our sounds where you stand, as loud as its kind is set in the pause menu: radio, hacks or app, 100 as it was made.
-- Returns its id, false if that is silence, or nil and why not.
lock.play = function(kind, name, loud)
	loud = loud * clamp(save["vol_" .. kind], 0, 150) / 100
	if loud <= 0 then return false end
	local me, x, y, z = player(), nil, nil, nil
	if me ~= nil then x, y, z = coords(me) end
	if x == nil then return nil, "no position" end
	local ok, id = pcall(vise.audio.play_at, "patchbay_sounds/" .. name .. ".wav", x, y, z, { volume = loud, near = 5, far = 50 })
	if ok and type(id) == "number" then return id end
	return nil, tostring(id)
end

-- Also for the app, whose sounds begin with app_.
lock.sound = function(name, loud)
	if lock.refused >= 3 or type(vise.audio) ~= "table" then return end
	local app = string.sub(name, 1, 4) == "app_"
	local id, why = lock.play(app and "app" or "hacks", app and name or "lock_" .. name, loud or 0.6)
	if id ~= nil or why == "no position" then return end
	lock.refused = lock.refused + 1
	if lock.refused == 3 then log("the locks stay silent: " .. why) end
end

lock.open = function(title, level, on_win)
	if hud.text or not can_lock then
		-- Text mode cannot show a board, so the lock is a short code to type instead.
		local p = { title = title, code = {}, at = 1, left = 14, on_win = on_win }
		for i = 1, 6 do p.code[i] = lock.KEYS[math.random(1, 4)] end
		S.puzzle = p
		if not can_lock and not lock.told then
			lock.told = true
			log("no locks, typed codes instead: " .. tostring(Locks))
		end
		return
	end
	-- Dealt like cards: all of them come up before one comes again, and never the same twice in a row.
	if #lock.bag == 0 then
		for i, kind in ipairs(Locks.KINDS) do table.insert(lock.bag, math.random(1, i), kind) end
		if lock.bag[#lock.bag] == lock.was then table.insert(lock.bag, 1, table.remove(lock.bag)) end
	end
	lock.was = table.remove(lock.bag)
	S.puzzle = Locks.new(lock.was, level)
	S.puzzle.title, S.puzzle.on_win = title, on_win
end

-- The direction that was just pressed, and the one that is held: d-pad or left stick, arrows or I K J L.
lock.input = function()
	local x, y = ctl.stick("LX"), ctl.stick("LY")
	local tilt, held, hit = nil, {}, nil
	if math.max(math.abs(x), math.abs(y)) > (lock.tilt ~= nil and 0.4 or 0.6) then
		if math.abs(x) > math.abs(y) then tilt = x > 0 and 4 or 3 else tilt = y > 0 and 1 or 2 end
		held[tilt] = true
		if tilt ~= lock.tilt then hit = tilt end
	end
	lock.tilt = tilt
	for i = 1, 4 do
		local key, arrow, button = lock.KEYS[i], lock.ARROWS[i], ctl.CODE[i]
		if ctl.key(key) or ctl.key(arrow) or ctl.hit(button) then hit = i end
		held[i] = held[i] or vise.input.is_down(key) or vise.input.is_down(arrow) or (ctl.pad and ctl.now[button]) or false
	end
	lock.last = hit or lock.last
	local hold = lock.last ~= nil and held[lock.last] and lock.last or nil
	for i = 1, 4 do hold = hold or (held[i] and i or nil) end
	return { hit = hit, hold = hold, ok = ctl.key(KEY.rotate) or ctl.key(KEY.run) or ctl.hit("A")
		or (S.puzzle.phone and ctl.key("SHIFT")) }
end

lock.run = function(dt)
	local p = S.puzzle
	local input, done = lock.input(), nil
	if p.code ~= nil then
		p.left = p.left - dt
		if input.hit ~= nil then p.at = lock.KEYS[input.hit] == p.code[p.at] and p.at + 1 or 1 end
		if p.at > #p.code then done = "won" elseif p.left <= 0 then done = "lost" end
	else
		done = Locks.step(p, input, dt)
		for _, name in ipairs(p.sounds) do lock.sound(name) end
	end
	if done == nil and p.over == nil and (ctl.key(KEY.abort) or ctl.key(KEY.leave) or ctl.hit("B")
		or (p.phone and ctl.key("R"))) then done = "lost" end
	if done == nil then return end
	S.puzzle, ctl.after = nil, 0.3
	if done == "won" then
		p.on_win(p.free == true)
	else
		if p.over == nil then toast("Locked out", true) end -- else the board says it
		p.on_lost()
		add_trace(15)
	end
end

---------------------------------------------------------------- hacks on one target

local function blink(veh, seconds)
	local t = 0
	effect(seconds, function(dt)
		t = t + dt
		if not exists(veh) then return end
		local on = math.floor(t * 5) % 2 == 0
		call("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", veh, on, on)
		call("VEHICLE::SET_VEHICLE_FULLBEAM", "h,b->", veh, on)
	end, function()
		if not exists(veh) then return end
		call("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", "h,b,b->", veh, false, false)
		call("VEHICLE::SET_VEHICLE_FULLBEAM", "h,b->", veh, false)
	end, true)
end

-- Switches a car off and leaves the rest to the game: it keeps its speed and rolls to a stop. Nothing is damaged,
-- so nothing burns. A driver starts the engine again at once, so run_stalled cuts it again five times a second,
-- takes away its pull, and keeps the car where it is once it stands. Another hack that needs the engine ends it.
-- Not with the handbrake: SET_VEHICLE_HANDBRAKE, like all calls that touch a car's brakes or wheel, closes the game on
-- traffic that has no controls of its own (2026-12-23).
-- seconds: how long; nil for good.
local function stall(veh, seconds)
	if wheel.jobs[veh] ~= nil then wheel.finish(veh, wheel.jobs[veh]) end
	local ok, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
	stalled[veh] = { at = S.clock, till = seconds ~= nil and S.clock + seconds or nil, from = ok and speed or 0, cuts = 0 }
	engine(veh, false)
end

local stall_check, stall_told = 0, 0

local function run_stalled(dt)
	stall_check = stall_check - dt
	if stall_check > 0 then return end
	stall_check = 0.2
	for veh, s in pairs(stalled) do
		if not exists(veh) then
			stalled[veh] = nil
		elseif s.till ~= nil and S.clock > s.till then
			engine(veh, true)
		else
			local ok, running = call("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "h->b", veh)
			if ok and running == true then
				s.cuts = s.cuts + 1
				engine(veh, false)
			end
			call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "h,f32->", veh, 0.0)
			local ok2, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
			if ok2 and speed > 0.02 and speed < 0.8 then roll(veh, 0) end
			if s.told == nil and S.clock - s.at > 3 then
				s.told = true
				stall_told = stall_told + 1
				if stall_told <= 6 then
					log("stall: from " .. math.floor(s.from * 3.6) .. " to " .. math.floor((ok2 and speed or 0) * 3.6) .. " km/h in 3 s, engine found running "
						.. s.cuts .. " times")
				end
			end
		end
	end
end

-- For a car nobody can be put at the wheel of (see wheel.start for all others).
-- Drives a car the way its engine would: speed builds up from what it is doing now, quickest at the start.
-- side: 1 steers left, -1 right, nil keeps straight. It lets go when the car hits something, and does
-- nothing while the wheels are off the ground, so gravity stays in charge.
local function drive_on(veh, seconds, pull, side)
	local ok, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
	if not ok or type(speed) ~= "number" then return false end
	local t, stuck, done = 0, 0, false
	wheel.settling[veh] = nil
	engine(veh, true)
	effect(seconds, function(dt)
		t = t + dt
		if done or not exists(veh) then return end
		local ok2, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", veh)
		if ok2 and grounded == false then return end
		local ok3, real = call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
		if t > 0.3 and ok3 and type(real) == "number" and real < speed - 4 then stuck = stuck + dt else stuck = 0 end
		if stuck > 0.2 then
			done = true
			return
		end
		speed = speed + pull * clamp(t / 0.5, 0, 1) * clamp(1 - speed / 45, 0, 1) * dt
		if side ~= nil and t > 0.9 then
			-- The wheel comes round over half a second instead of snapping across.
			local turn = side * 0.95 * clamp((t - 0.9) / 0.5, 0, 1) * clamp(speed / 6, 0, 1) * dt
			call("ENTITY::SET_ENTITY_HEADING", "h,f32->", veh, (heading_of(veh) + turn) % (2 * PI))
		end
		roll(veh, speed)
	end, function()
		if exists(veh) and wheel.jobs[veh] == nil then wheel.settle(veh, nil) end
	end)
	return true
end

-- A or D, or the left stick, picks the side: 1 is left.
local function swerve(veh)
	local side = 1
	local held = axis(KEY.right, KEY.left, "LX", true)
	if held < -0.3 or (held < 0.3 and math.random() < 0.5) then side = -1 end
	return wheel.swerve(veh, side) or drive_on(veh, 3, 9, side)
end

-- Cars in this game can carry a tracker, a part in a slot of its own. VISE's menu takes it out the same way.
local TRACKER = 0x8C570222

-- Opens a car and takes its tracker out. Returns whether it opened, and whether there was a tracker.
local function open_up(veh)
	local open = call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, 1)
	if open then
		for old in pairs(S.opened) do
			if not exists(old) then S.opened[old] = nil end
		end
		S.opened[veh] = true
	end
	local ok, part = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", veh, TRACKER)
	local found = ok and type(part) == "number" and part ~= 0 and part ~= 0xFFFFFFFF
	if found then
		call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", veh, part)
		log("tracker " .. part .. " taken out")
	end
	return open, found
end

---------------------------------------------------------------- sending people after someone

-- A script can only have 200 names at its top level, so this part keeps its own to itself.
local run_radio, clear_then, wander, run_leaving, send_squad, dismiss, arm, is_sent, run_squads, cast, air

do

-- Characters are made with npc_director, the library VISE installs.
local can_cast, Npc = pcall(require, "npc_director")
cast = nil
if can_cast then cast = Npc.Director.new({ default_cleanup_mode = "delete" }) end

local SQUADS = {
	police = { size = 2, coming = "Officers are on their way", done = "Arrested", models = { "s_m_x_vc_policedispatch_00",
		"s_f_x_vc_policedispatch_00", "s_m_x_vb_policeambient_00", "s_f_x_vb_policeambient_00" } },
	crew = { size = 3, coming = "The hit is on", done = "The hit is done", models = { "a_m_x_aa_criminalcity_casual_mixed_mid_00",
		"a_m_x_aa_criminalcitycrime_casual_mixed_mid_00", "a_m_y_aa_criminalinnercity_casual_mixed_low_00" } },
}
SQUADS.driveby = { size = 3, coming = SQUADS.crew.coming, done = SQUADS.crew.done, models = SQUADS.crew.models }
local SIDEARM = 0x5875B5DC -- a pistol

-- Dead, downed or knocked out: the game keeps these apart, and any of them ends a job.
local function is_out(ped)
	local ok, yes = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
	if ok and yes == true then return true end
	ok, yes = call("PED::_IN_DOWNED_MOTION_STATE", "h->b", ped)
	if ok and yes == true then return true end
	ok, yes = call("PED::WAS_PED_KNOCKED_OUT", "h->b", ped)
	if not ok or yes ~= true then return false end
	ok, yes = call("PED::IS_PED_RAGDOLL", "h->b", ped)
	return ok and yes == true
end

-- Radio: recorded exchanges between a dispatcher and two units, with each line as a subtitle.
-- The words and their timing belong to the sounds, so both are written by the tool that makes them.
-- RADIO LINES, written by tools/make_sounds.js
local RADIO = {
	police = {
		{ file = "police_1", length = 13.2, lines = {
			{ 0.5, "DISPATCH: Forty-two, forty-seven." },
			{ 2.5, "UNIT 42: Forty-two, go." },
			{ 3.9, "DISPATCH: Subject on foot, your area. Hold for questioning. No weapons seen." },
			{ 9.3, "UNIT 42: Forty-two copies, en route." },
			{ 11.4, "UNIT 47: Forty-seven, right behind him." },
		} },
		{ file = "police_2", length = 11.7, lines = {
			{ 0.5, "DISPATCH: Any unit, downtown, for a pedestrian stop." },
			{ 3.9, "UNIT 47: Forty-seven, we can take that." },
			{ 5.7, "DISPATCH: Forty-seven, description is on your screen. Forty-two to assist." },
			{ 10, "UNIT 42: Forty-two, assisting." },
		} },
		{ file = "police_3", length = 12.5, lines = {
			{ 0.5, "DISPATCH: Forty-two, priority." },
			{ 2.4, "UNIT 42: Go for forty-two." },
			{ 3.6, "DISPATCH: Flagged subject, confirmed location, detain on contact." },
			{ 7.5, "UNIT 42: Copy, detain on contact. Two minutes." },
			{ 10.9, "DISPATCH: Copy, forty-two." },
		} },
	},
	custody = {
		{ file = "custody_1", length = 8.5, lines = {
			{ 0, "UNIT 42: Forty-two, dispatch. One in custody." },
			{ 3.2, "DISPATCH: Copy, one in custody. Transport is rolling." },
			{ 6.8, "UNIT 47: Forty-seven, holding here." },
		} },
		{ file = "custody_2", length = 7.5, lines = {
			{ 0, "UNIT 47: Dispatch, forty-seven. Subject detained, no injuries." },
			{ 4.1, "DISPATCH: Forty-seven, copy. Hold for transport." },
		} },
	},
	lost = {
		{ file = "lost_1", length = 8.8, lines = {
			{ 0, "UNIT 47: Forty-seven, negative contact." },
			{ 2, "DISPATCH: Copy, no contact. Forty-two, forty-seven, back in service." },
			{ 7.3, "UNIT 42: Forty-two, copy." },
		} },
	},
}
-- END OF RADIO LINES
air = { queue = {}, now = nil, t = 0, line = 0, id = nil, refused = 0 }

local function radio(kind)
	if save.radio and #air.queue < 2 then table.insert(air.queue, RADIO[kind][math.random(1, #RADIO[kind])]) end
end

local function play_radio(name)
	if type(vise.audio) ~= "table" then return end
	local id, why = lock.play("radio", name, 1)
	air.id = id or nil
	if id ~= nil then return end
	local ok, played = pcall(vise.audio.play, "patchbay_sounds/" .. name .. ".wav") -- always as loud as it was made
	if ok and played == true then return end
	air.refused = air.refused + 1
	if air.refused <= 3 then log("radio sound refused: " .. name .. " (" .. why .. ", " .. tostring(played) .. ")") end
end
-- What plays already cannot be made louder or quieter, only stopped.
ctl.hush = function()
	if air.id ~= nil then pcall(vise.audio.stop, air.id) end
	air.id = nil
end

-- One exchange at a time: a new one waits until the air is clear.
run_radio = function(dt)
	if air.now == nil then
		if #air.queue == 0 then return end
		air.now, air.t, air.line, air.id = table.remove(air.queue, 1), 0, 0, nil
		play_radio(air.now.file)
	end
	air.t = air.t + dt
	local lines = air.now.lines
	local next_line = lines[air.line + 1]
	if next_line ~= nil and air.t >= next_line[1] then
		air.line = air.line + 1
		local ends = air.now.length
		if lines[air.line + 1] ~= nil then ends = lines[air.line + 1][1] end
		if type(vise.subtitle) == "table" and not hud.text then
			pcall(vise.subtitle.show, next_line[2], math.floor((ends - next_line[1]) * 1000))
		end
	end
	if air.t > air.now.length + 0.4 then air.now = nil end
end

-- Without this the game may drop an order again as soon as the person's own mind wakes up.
local function keep(ped) return call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true) end

-- An order given in the same instant as clearing someone's tasks can be lost, so it follows a moment later.
clear_then = function(ped, order)
	call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
	effect(0.3, nil, function()
		if exists(ped) and not is_out(ped) then
			order(ped)
			keep(ped)
		end
	end)
end

local function freeze(ped, on) return call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, on) end

-- Down on both knees, for as long as it takes.
local function kneel(ped)
	return call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
		ped, vise.joaat("shared_kneel_bkneedown"), -1, true, 0, 0, false)
end

wander = function(ped) return call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 10.0, 10) end

-- Walks up to someone with a weapon pointed at them.
local function aim_at(ped, target, near, pace)
	call("TASK::TASK_GO_TO_ENTITY_WHILE_AIMING_AT_ENTITY", "h,h,h,f32,f32,i32,i32,i32->", ped, target, target, pace, near, 0, 0, 0)
	keep(ped)
end

local function is_dead(ped)
	local ok, yes = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
	return ok and yes == true
end

-- Knocked over or worse. Orders given to someone in this state are lost.
local function is_floored(ped)
	local ok, yes = call("PED::IS_PED_RAGDOLL", "h->b", ped)
	return (ok and yes == true) or is_out(ped)
end

-- Walks at someone's side: side is metres to their right, back is metres ahead of them.
local function escort(ped, whom, side, back, pace)
	call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
		ped, whom, side, back, 0, pace, -1, 0.6, true, false, false, false, false)
	keep(ped)
end

local function stand(ped, ms) return call("TASK::TASK_STAND_STILL", "h,i32->", ped, ms) end

-- Go to someone and stop near them. pace: 1 walks, 3 runs.
local function go_to(ped, whom, near, pace)
	return call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, whom, -1, near, pace)
end

local function ignore_world(ped, on)
	return call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, on)
end

local patrol = {} -- the squad car, further down

local function walkable(x, y, z, radius)
	local ok, nx, ny, nz = call("PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", x, y, z, radius, 3)
	if ok and type(nx) == "number" and type(nz) == "number" and (nx ~= 0 or ny ~= 0) then return nx, ny, nz end
	return nil
end

-- Where people on foot come from: well away from the person and from you, and out of your sight. The rounds
-- go from far to near, each as metres away, up to how many more, how far to look for a way to walk, and the
-- least distance. If the place has nothing like that: a road, and in the end a few steps behind your back.
-- That last one always exists, so whoever is called does come. The fourth result says which it was.
local ROUNDS = {
	police = { { 45, 20, 12, 35 }, { 25, 10, 12, 14 }, { 15, 40, 40, 7 } },
	crew = { { 75, 30, 20, 55 }, { 55, 20, 20, 40 }, { 35, 25, 40, 25 }, { 25, 15, 15, 18 } },
}

local function spawn_spot(x, y, z, map, kind)
	local _, _, _, _, yaw = eye()
	yaw = yaw or 0
	local me = player()
	local ux, uy = x, y
	if me ~= nil then
		local px, py = coords(me)
		if px ~= nil then ux, uy = px, py end
	end
	local rounds = ROUNDS[kind == "police" and "police" or "crew"]
	for r, round in ipairs(rounds) do
		for try = 0, 7 do
			local angle = yaw + PI + (try % 2 * 2 - 1) * math.ceil(try / 2) * 0.5
			local far = round[1] + math.random() * round[2]
			local nx, ny, nz = walkable(x - math.sin(angle) * far, y + math.cos(angle) * far, z, round[3])
			if nx ~= nil then
				local d = math.sqrt((nx - x) * (nx - x) + (ny - y) * (ny - y))
				local from_you = math.sqrt((nx - ux) * (nx - ux) + (ny - uy) * (ny - uy))
				local good = d >= round[4] and d < 170 and math.abs(nz - z) < (r <= 2 and 6 or 10)
				if r < #rounds then good = good and from_you >= round[4] * 0.8 and project(nx, ny, nz + 1) == nil end
				if good then return nx, ny, nz, r == #rounds and "further around" or nil end
			end
		end
	end
	if map ~= nil then
		local best, bx, by, bz = 100 * 100, nil, nil, nil
		for i in pairs(map.road) do
			local px, py, pz = patrol.point(map, i)
			local d = (px - x) * (px - x) + (py - y) * (py - y)
			if d > rounds[2][4] * rounds[2][4] and d < best then best, bx, by, bz = d, px, py, pz end
		end
		if bx ~= nil then return bx, by, bz, "the nearest road" end
	end
	if me == nil then return nil end
	local mx, my, mz = coords(me)
	if mx == nil then return nil end
	mx, my = mx + math.sin(yaw) * 4, my - math.cos(yaw) * 4
	local nx, ny, nz = walkable(mx, my, mz, 3.0)
	if nx ~= nil and math.abs(nz - mz) < 2 then return nx, ny, nz, "right behind you" end
	return mx, my, mz, "right behind you"
end

-- Taking people and cars out of the game costs it time, so they go one by one, a few frames apart.
local leaving = { list = {}, at = 0 }

local function remove_later(ent)
	table.insert(leaving.list, ent)
end

run_leaving = function(all)
	while #leaving.list > 0 and (all or S.clock >= leaving.at) do
		local ent = table.remove(leaving.list, 1)
		leaving.at = S.clock + 0.2
		if exists(ent) then
			local ok, is_car = call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", ent)
			if ok and is_car == true then
				call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
				local b = buffer.create(16)
				buffer.writestring(b, 0, ent, 16)
				call("ENTITY::DELETE_ENTITY", "buf->", b)
				-- The game wipes the handle it was given once the thing is gone. Still there: the other way.
				if vise.native.handle_valid(buffer.readstring(b, 0, 16)) then
					log("a car needed the second way of removing it")
					call("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", ent)
				end
			else
				cast.track(cast, ent)
				cast.delete(cast, ent)
			end
			S.removed[ent] = S.clock
		end
		if not all then break end
	end
	-- Nothing remembers a handle for this long.
	for ent, since in pairs(S.removed) do
		if S.clock - since > 180 then S.removed[ent] = nil end
	end
end

local function make_members(squad, x, y, z, heading, apart)
	local plan = SQUADS[squad.kind]
	for i = 1, plan.size do
		local a = i * 2 * PI / plan.size
		-- One after another as well, for the same reason.
		effect(0.05 + (i - 1) * 0.35, nil, function()
			if squad.over then return end
			cast.spawn_async(cast, {
				model = plan.models[(i - 1 + math.random(0, 1) * 2) % #plan.models + 1],
				x = x + math.cos(a) * apart, y = y + math.sin(a) * apart, z = z,
				heading = heading, block_non_temp_events = true, search_radius = 4, timeout_ms = 9000,
			}, function(ped, why)
				squad.waiting = squad.waiting - 1
				if ped == nil then
					log(squad.kind .. " member not made: " .. tostring(why))
				elseif squad.over then
					remove_later(ped) -- the job ended before they got here
				else
					table.insert(squad.members, ped)
				end
			end)
		end)
	end
end

-- Everyone arrives on foot, from a spot out of the way. Returns false when there is no such spot.
-- by_car = true: they could also drive, so a spot right behind you will not do.
local function come_on_foot(squad, by_car)
	local x, y, z = coords(squad.target)
	if x == nil then return false end
	local sx, sy, sz, from = spawn_spot(x, y, z, squad.map, squad.kind)
	if sx == nil or (by_car and from == "right behind you") then return false end
	if from ~= nil then log(squad.kind .. " come on foot from " .. from) end
	make_members(squad, sx, sy, sz, math.atan2(-(x - sx), y - sy), 1.4)
	return true
end

send_squad = function(kind, target)
	if cast == nil then
		toast("Nobody can be sent on this install", true)
		return false
	end
	for _, squad in ipairs(S.squads) do
		if squad.target == target then
			toast("Someone is already after them", true)
			return false
		end
	end
	if #S.squads >= 2 then
		toast("Everyone is busy", true)
		return false
	end
	if coords(target) == nil then return false end
	if kind == "driveby" and (area.off or area.set == nil) then kind = "crew" end
	local plan = SQUADS[kind]
	local squad = { kind = kind, target = target, members = {}, arms = {}, down = {}, waiting = plan.size, age = 0, think = 0, tries = 0, order = 0 }
	local by_car = not area.off and area.set ~= nil
	if kind == "crew" and by_car and not come_on_foot(squad, true) then
		log("no good place to come from on foot: they drive")
		kind = "driveby"
		squad.kind, squad.waiting = kind, SQUADS[kind].size
	end
	if kind ~= "crew" and by_car then
		squad.car = { stage = "survey", since = 0 }
		squad.alone = kind == "driveby" -- nobody to bring along
	elseif not by_car and not come_on_foot(squad) then
		toast("No way to get there", true)
		return false
	end
	table.insert(S.squads, squad)
	patrol.claim(squad)
	toast(plan.coming)
	if kind == "police" then radio("police") end
	return true
end

-- Lets everyone go: they turn into ordinary people of the city again. A crew on the run keeps running.
-- taken = true: an arrest has gone out of your sight, so the officers and the suspect leave the game.
dismiss = function(index, taken)
	local squad = S.squads[index]
	squad.over = true
	if squad.capped ~= nil then patrol.free_pace(squad) end
	-- A car is never removed with someone in it who has to stay.
	if squad.theirs and squad.car ~= nil and exists(squad.target) and patrol.in_car(squad.target) then taken = false end
	for _, ped in ipairs(squad.members) do
		if taken and not patrol.left_behind(squad, ped) then
			remove_later(ped)
		else
			local f = squad.away ~= nil and squad.away[ped] or nil
			local running = f ~= nil and f.off and f.haven == nil
			if exists(ped) and not running then
				if squad.kind == "police" then ignore_world(ped, false) end -- hitmen stay as calm as they were
				wander(ped)
			end
			cast.release(cast, ped)
		end
	end
	if exists(squad.target) then
		local along = squad.held or (squad.car ~= nil and patrol.in_car(squad.target))
		if taken and along and not squad.theirs and not patrol.left_behind(squad, squad.target) then
			S.ours[squad.target] = nil
			remove_later(squad.target)
		else
			if squad.held and not is_out(squad.target) then
				ignore_world(squad.target, false)
				freeze(squad.target, false)
				if squad.cuffed ~= nil then patrol.uncuff(squad) end
				clear_then(squad.target, wander)
			end
			patrol.give_back(squad)
		end
	end
	if squad.car ~= nil then patrol.let_go(squad.car, taken) end
	table.remove(S.squads, index)
end

local function distance(a, b)
	local ax, ay, az = coords(a)
	local bx, by, bz = coords(b)
	if ax == nil or bx == nil then return 1000 end
	return math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))
end

-- Handcuffs. The game has two calls for them, documented by VISE but not known to have been used by anyone.
-- A call that goes wrong can bring the game down half a minute later, so what is being tried is saved
-- before it is used. If the game went down with a try open, or a call fails, it is never used again.
-- save.cuff_state: "" not tried yet, "a?" or "b?" being tried, "a", "b" or "ab" in use, "none" given up.
local cuffing = { checked = false }

local function cuff_result(state, why)
	save.cuff_state = state
	if state == "none" then save.cuffs = false end
	write_save()
	log("handcuffs: " .. why)
end

local function cuffs_wanted() return save.cuffs and save.cuff_state ~= "none" end

local function use_cuffs(way, ped)
	if way == "a" then return call("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", ped, true, false) end
	return call("TASK::_CUFF_PED", "h->", ped)
end

local function try_cuffs(squad, way)
	save.cuff_state = way .. "?"
	write_save()
	if not use_cuffs(way, squad.target) then
		cuff_result("none", "the game could not do it, so they stay off")
		return
	end
	squad.cuffed = way
	effect(0.8, nil, function()
		if not exists(squad.target) or save.cuff_state ~= way .. "?" then return end
		local ok, yes = call("TASK::IS_PED_CUFFED", "h->b", squad.target)
		if ok and yes == true then
			-- Counts as good once the game has lived with it for longer than a crash takes to come.
			effect(45, nil, function()
				if save.cuff_state == way .. "?" then cuff_result(way, "they work (way " .. way .. ")") end
			end)
		elseif way == "a" then
			try_cuffs(squad, "b")
		else
			squad.cuffed = "ab"
			cuff_result("ab", "both ways used, but the game does not say they are on")
		end
	end)
end

local function put_cuffs_on(squad)
	if save.cuff_state == "" then
		try_cuffs(squad, "a")
		return
	end
	local ways = string.sub(save.cuff_state, 1, 2)
	if ways == "ab" then
		squad.cuffed = "ab"
		use_cuffs("a", squad.target)
		use_cuffs("b", squad.target)
	else
		squad.cuffed = string.sub(ways, 1, 1)
		use_cuffs(squad.cuffed, squad.target)
	end
end

local function take_cuffs_off(squad)
	if squad.cuffed == nil or not exists(squad.target) then return end
	if squad.cuffed ~= "b" then call("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", squad.target, false, false) end
	if squad.cuffed ~= "a" then call("TASK::UNCUFF_PED", "h->", squad.target) end
	squad.cuffed = nil
end

-- The first officer puts the gun aside, steps up to the suspect and cuffs them while the other one keeps
-- watch. Returns true while that is going on.
local function cuff_step(squad, officer)
	if squad.cuff_done ~= nil then return squad.age < squad.cuff_done + 1.5 and squad.cuffed ~= nil end
	if not cuffs_wanted() then
		squad.cuff_done = squad.age
		return false
	end
	if squad.fallen or squad.age < squad.won_at + 2 then return squad.age >= squad.won_at + 2 end
	if distance(officer, squad.target) > 1.7 and squad.age < squad.won_at + 8 then
		if squad.age >= (squad.cuff_order or 0) then
			squad.cuff_order = squad.age + 2.5
			go_to(officer, squad.target, 0.9, 1.0)
			keep(officer)
		end
		return true
	end
	call("WEAPON::_CONCEAL_PED_WEAPON", "h,b->", officer, true)
	stand(officer, 6000)
	keep(officer)
	put_cuffs_on(squad)
	squad.cuff_done = squad.age
	return true
end

patrol.uncuff = take_cuffs_off

-- The game takes passers-by away when it sees fit, also in the middle of an arrest. Whoever someone is sent
-- after is claimed, so that they stay, and given back afterwards. People who belong to a story mission are
-- already claimed by the game: they are left as they are and never removed.
patrol.claim = function(squad)
	local target = squad.target
	local ok, theirs = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", target)
	if ok and theirs == true and S.ours[target] == nil then
		squad.theirs = true
		return
	end
	S.ours[target] = true
	call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", target, true, true)
end

patrol.give_back = function(squad)
	if squad.theirs then return end
	S.ours[squad.target] = nil
	local b = buffer.create(16)
	buffer.writestring(b, 0, squad.target, 16)
	call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b)
end

local function hold_suspect(squad)
	if squad.held then return end
	squad.held = true
	ignore_world(squad.target, true)
	clear_then(squad.target, function(ped)
		stand(ped, -1)
		freeze(ped, true)
	end)
end

-- The game's own arrest task only works on the player, so the arrest is played out in steps: the suspect is
-- held in place, both officers close in with weapons drawn, and the suspect goes down on their knees.
local function lead_police(squad, team)
	local target = squad.target
	local d = distance(team[1], target)
	if squad.rehold and squad.held then
		squad.rehold = false
		clear_then(target, function(ped)
			if squad.won then kneel(ped) else stand(ped, -1) end
			freeze(ped, true)
		end)
	end
	if squad.won then
		local busy = cuff_step(squad, team[1])
		if squad.age < squad.order then return end
		squad.order = squad.age + 4
		for i, officer in ipairs(team) do
			-- Whoever put the cuffs on stays at the suspect's side with free hands.
			if i > 1 or (not busy and squad.cuffed == nil) then aim_at(officer, target, 1.4 + i * 0.4, 1.3) end
		end
		return
	end
	if d < 22 then hold_suspect(squad) end
	-- Close enough, or as close as the ground allows after a while.
	if squad.held and (d < 3.6 or (squad.age > 30 and d < 9)) then
		squad.won, squad.order, squad.won_at = true, squad.age + 4, squad.age
		for i, officer in ipairs(team) do aim_at(officer, target, 1.4 + i * 0.4, 1.0) end
		clear_then(target, function(ped)
			squad.knelt = kneel(ped)
		end)
		return
	end
	if squad.age < squad.order then return end
	squad.order, squad.tries = squad.age + 2.5, squad.tries + 1
	for i, officer in ipairs(team) do
		if distance(officer, target) < 12 then
			aim_at(officer, target, 1.4 + i * 0.4, 2.0)
		else
			go_to(officer, target, 1.3, 3.0)
			keep(officer)
		end
	end
end

-- Being given a weapon only puts it in someone's pockets, and the game may drop the request to draw it. So: look whether
-- it is in their hand, and ask more firmly each time it is not. Returns true once they hold it, or trying on has no point.
arm = function(squad, ped)
	local a = squad.arms[ped]
	if a == nil then
		a = { tries = 0, at = squad.age + 0.3, ready = false }
		squad.arms[ped] = a
	end
	if a.ready then return true end
	if squad.age < a.at then return false end
	a.at = squad.age + 0.6
	local ok, has = call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,i32->b", ped, SIDEARM, 0, 0)
	has = ok and has == true
	if has then
		local out = buffer.create(16)
		local ok2 = call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,i32->b", ped, out, 0, 0)
		if ok2 and buffer.readu32(out, 0) == SIDEARM then
			a.ready = true
			return true
		end
	end
	a.tries = a.tries + 1
	if a.tries > 7 then
		a.ready = true
		log(squad.kind .. " member without a gun in hand, has one: " .. tostring(has))
		return true
	end
	if not has then
		call("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, SIDEARM, 1)
		return false
	end
	call("WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", ped, true)
	call("WEAPON::_CONCEAL_PED_WEAPON", "h,b->", ped, false)
	call("WEAPON::SET_PED_CURRENT_WEAPON_VISIBLE", "h,b,i32,i32->", ped, true, 0, 0)
	-- The last switches: put it in the hand at once, and skip the game's may-they-hold-it test.
	call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, SIDEARM, true, 0, a.tries >= 5, a.tries >= 3, 4)
	return false
end

-- Fights whatever happens, never flees, goes after someone who runs, and shoots straight. The numbers are the
-- game's combat attributes, as VICEHUSTLING sets them for its gangs.
patrol.make_fierce = function(squad, ped)
	squad.fierce = squad.fierce or {}
	if squad.fierce[ped] then return end
	squad.fierce[ped] = true
	for _, a in ipairs({ { 7, true }, { 8, false }, { 23, true }, { 17, true }, { 85, false } }) do
		call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, a[1], a[2])
	end
	call("PED::SET_PED_ACCURACY", "h,i32->", ped, 60)
end

-- What the game says about someone who counts as knocked down.
patrol.state_of = function(ped)
	local said = nil
	for _, q in ipairs({ { "limp", "PED::IS_PED_RAGDOLL" }, { "down", "PED::_IN_DOWNED_MOTION_STATE" }, { "knocked out", "PED::WAS_PED_KNOCKED_OUT" } }) do
		local ok, yes = call(q[2], "h->b", ped)
		if ok and yes == true then said = (said ~= nil and said .. " and " or "") .. q[1] end
	end
	return said or "fit"
end

-- The game may call people limp or down who sit in the car and are fine. As long as the car is their job,
-- whoever is in it and alive counts as fit, or the car would stand there without a driver.
patrol.seated = function(squad, ped)
	if squad.car == nil or squad.car.stage == "foot" or not patrol.in_car(ped) then return false end
	if not squad.said_limp then
		squad.said_limp = true
		log(squad.kind .. " member in the car counts as " .. patrol.state_of(ped) .. ", at " .. squad.car.stage .. ": goes on anyway")
	end
	return true
end

-- What became of a team, for the log.
patrol.fate = function(squad)
	local dead, lying, away, how = 0, 0, 0, ""
	for _, ped in ipairs(squad.members) do
		if not exists(ped) then
			away = away + 1
		elseif is_dead(ped) then
			dead = dead + 1
		else
			lying, how = lying + 1, " (" .. patrol.state_of(ped) .. ")"
		end
	end
	return dead .. " dead, " .. lying .. " on the ground" .. how .. ", " .. away .. " no longer there"
		.. (squad.car ~= nil and ", at " .. squad.car.stage or "")
end

-- Puts someone who cannot get anywhere down on another side of the target, where you see neither the spot they
-- leave nor the one they come to. late = true: they may be in view, if they are a good way off.
patrol.slip = function(squad, ped, late)
	local x, y, z = coords(ped)
	local tx, ty, tz = coords(squad.target)
	local me = player()
	if x == nil or tx == nil or me == nil then return false end
	local mx, my = coords(me)
	if mx == nil then return false end
	local off = math.sqrt((x - mx) * (x - mx) + (y - my) * (y - my))
	if project(x, y, z + 1) ~= nil and not (late and off > 25) then return false end
	for _ = 1, 6 do
		local angle, far = math.random() * 2 * PI, 22 + math.random() * 14
		local nx, ny, nz = walkable(tx + math.cos(angle) * far, ty + math.sin(angle) * far, tz, 6)
		if nx ~= nil and math.abs(nz - tz) < 4 and project(nx, ny, nz + 1) == nil then
			local to_them = math.sqrt((nx - tx) * (nx - tx) + (ny - ty) * (ny - ty))
			local to_you = math.sqrt((nx - mx) * (nx - mx) + (ny - my) * (ny - my))
			if to_them > 14 and to_you > 12 then
				call("ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,b,f32->", ped, nx, ny, nz, false, false, false, false, 0.0)
				return true
			end
		end
	end
	return false
end

-- Someone who stays on one spot while the target takes no harm is stuck, whatever the game says they are doing.
-- First they are sent closer; if that does not help either, they come from another side. Returns true while
-- they are busy with that.
patrol.unstick = function(squad, ped)
	local x, y = coords(ped)
	if x == nil then return false end
	squad.watch = squad.watch or {}
	local far, w = distance(ped, squad.target), squad.watch[ped]
	if w == nil then
		w = { x = x, y = y, since = squad.age, tries = 0, busy = 0, best = far }
		squad.watch[ped] = w
		call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 115, false) -- on foot, they leave cars alone
	end
	if (x - w.x) * (x - w.x) + (y - w.y) * (y - w.y) > 4 then w.x, w.y, w.since = x, y, squad.age end
	if far < w.best - 8 then w.best, w.tries = far, 0 end
	if squad.age < w.busy then return true end
	if squad.age - math.max(w.since, squad.hurt_at or 0) < 4.5 then return false end
	w.since, w.tries = squad.age, w.tries + 1
	local what = "sent closer"
	if patrol.in_car(ped) then
		what = "pulled out of a car"
		call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
		w.busy = squad.age + 0.5
	elseif w.tries % 2 == 0 and patrol.slip(squad, ped, w.tries >= 4) then
		what = "comes from another side"
		w.busy, w.best = squad.age + 0.5, 1000
		call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
	elseif far > 7 then
		w.busy = squad.age + 3
		clear_then(ped, function(p)
			if not squad.won then go_to(p, squad.target, 4.0, 3.0) end -- it may be over by then
		end)
	else
		what = "starts over"
		w.busy = squad.age + 0.5
		squad.idle = (squad.idle or 0) + 1
		if not squad.said_idle then
			squad.said_idle = true
			local lying, up = patrol.lying(squad.target)
			log("the target then: " .. patrol.state_of(squad.target) .. ", health " .. tostring(squad.health) .. ", lying " .. tostring(lying)
				.. ", head " .. (up ~= nil and math.floor(up * 100) / 100 .. " m up" or "unknown"))
		end
		call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
	end
	if squad.sent_at ~= nil then squad.sent_at[ped] = nil end
	squad.order = 0
	squad.unstuck = (squad.unstuck or 0) + 1
	if squad.unstuck <= 8 then log(squad.kind .. " member stuck " .. math.floor(far) .. " m from the target, time " .. w.tries .. ": " .. what) end
	return true
end

-- Whether someone lies on the ground, going by how high their head is above it. The game has no lasting word for
-- it: a body that has come to rest is neither limp nor always dead to it. It has to be the ground: next to the rest
-- of the body, the head of someone who cowers is just as low. nil when it cannot be told.
patrol.lying = function(ped)
	local _, _, z = coords(ped)
	local ok, hx, hy, hz = call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, 31086, 0, 0, 0)
	if z == nil or not ok or type(hz) ~= "number" or (hx == 0 and hy == 0) or math.abs(hz - z) > 3 then return nil end
	local gx, _, gz = walkable(hx, hy, z, 2.0)
	if gx == nil or math.abs(gz - z) > 2 then return nil end
	return hz - gz < 0.55, hz - gz
end

-- Whether a hit is over although the game does not call the target dead. Returns what gave it away, or nil.
-- out = true: the game does say they are down, which has a waiting time of its own.
patrol.finished = function(squad, out)
	local ok, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", squad.target)
	if ok and type(health) == "number" then
		squad.fresh = squad.fresh or health
		if squad.health ~= nil and health < squad.health then squad.hurt_at, squad.idle = squad.age, 0 end
		if squad.health ~= nil and squad.health > 0 and health <= 0 then squad.drained = true end
		squad.health = health
		if squad.drained and health <= 0 then return "without health" end
	end
	local x, y = coords(squad.target)
	if x == nil then return nil end
	local s = squad.stays
	if s == nil or (x - s.x) * (x - s.x) + (y - s.y) * (y - s.y) > 1 then
		s = { x = x, y = y, at = squad.age }
		squad.stays, squad.idle = s, 0
	end
	local lying = patrol.lying(squad.target)
	if lying then squad.low_at = squad.low_at or squad.age else squad.low_at = nil end
	if not squad.met then return nil end
	if not squad.fell then
		local ok1, limp = call("PED::IS_PED_RAGDOLL", "h->b", squad.target)
		local ok2, knocked = call("PED::WAS_PED_KNOCKED_OUT", "h->b", squad.target)
		squad.fell = (ok1 and limp == true) or (ok2 and knocked == true)
	end
	if squad.fell and squad.health ~= nil and squad.health <= squad.fresh * 0.1 then
		squad.spent_at = squad.spent_at or squad.age
		if squad.age - squad.spent_at > 1.5 then return "knocked out for good" end
	else
		squad.spent_at = nil
	end
	local hit = squad.fell or squad.hurt_at ~= nil
	local idle = squad.idle or 0
	-- Lying there is not enough: people also throw themselves down for fear, or lay on a towel all along. They have
	-- to have been hit as well, or the men stand next to them and have nothing left to do.
	if lying and not out and squad.age - math.max(squad.low_at, squad.hurt_at or 0) > 3 and (hit or idle >= 3) then
		return "on the ground"
	end
	-- They stand next to them, and nothing happens any more. Someone who was never seen to fall gets a whole minute.
	if squad.age - s.at > 6 and ((hit and idle >= (lying == nil and 3 or 6)) or (idle >= 3 and squad.age - s.at > 60)) then
		return "not moving"
	end
	return nil
end

-- What a hit was called done on, for the log.
patrol.grounds = function(squad)
	local near = nil
	for _, ped in ipairs(squad.members) do
		if exists(ped) and exists(squad.target) then
			local d = distance(ped, squad.target)
			if near == nil or d < near then near = d end
		end
	end
	local lying, up = nil, nil
	if exists(squad.target) then lying, up = patrol.lying(squad.target) end
	return ", nearest of them " .. (near ~= nil and math.floor(near) .. " m" or "gone") .. ", health " .. tostring(squad.health) .. " of "
		.. tostring(squad.fresh) .. ", head " .. (up ~= nil and math.floor(up * 100) / 100 .. " m off the ground" or "unknown") .. (lying and ", lying" or "")
		.. ", fell " .. tostring(squad.fell == true)
end

-- How far someone is from you.
local function sight(ped)
	local me = player()
	if me == nil then return 1000 end
	return distance(me, ped)
end

-- Nothing scares a hitman, least of all you: no fear, no panic at shots or cars, and on your side. The numbers are
-- the game's combat attributes, as VISE's menu sets them for its bodyguards (7 always fight, 8 always flee, 65 flee
-- in a car, the others panic reactions that are switched off).
patrol.keep_calm = function(squad, ped)
	squad.calm = squad.calm or {}
	if squad.calm[ped] then return false end
	squad.calm[ped] = true
	ignore_world(ped, true)
	call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
	for _, a in ipairs({ { 7, true }, { 8, false }, { 36, true }, { 38, true }, { 42, true }, { 65, false } }) do
		call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, a[1], a[2])
	end
	local me = player()
	if me ~= nil then
		local ok, side = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
		if ok and type(side) == "number" and side ~= 0 then call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, side) end
	end
	return true
end

-- Where they run to after the job: a car that stands well away from the body and from you, rather on the far
-- side. One direction is looked at each time, starting on their way there, so it is known when they need it.
patrol.find_haven = function(squad)
	if area.off or area.set == nil then squad.looked = 8 end
	if squad.haven ~= nil or (squad.looked or 0) >= 8 then return end
	local me = player()
	local x, y, z = coords(squad.target)
	if x == nil and squad.stays ~= nil then x, y = squad.stays.x, squad.stays.y end
	if x == nil or me == nil then return end
	local mx, my, mz = coords(me)
	if mx == nil then return end
	squad.looked = (squad.looked or 0) + 1
	local k = squad.looked
	local angle = math.atan2(y - my, x - mx) + math.floor(k / 2) * (k % 2 == 0 and 1 or -1) * 0.75
	local best, far = nil, 0
	for _, veh in ipairs(vehicles_in(x + math.cos(angle) * 80, y + math.sin(angle) * 80, z or mz, 60)) do
		local vx, vy = coords(veh)
		if vx ~= nil and (squad.car == nil or veh ~= squad.car.ent) then
			local from_body = math.sqrt((vx - x) * (vx - x) + (vy - y) * (vy - y))
			local from_you = math.sqrt((vx - mx) * (vx - mx) + (vy - my) * (vy - my))
			local ok, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
			if from_body > 45 and from_you > 45 and from_body > far and ok and type(speed) == "number" and speed < 0.3 then
				best, far = veh, from_body
			end
		end
	end
	squad.haven = best
end

-- Away from the scene, at a run but not in a panic. Whoever does not get going is sent another way, and in the end
-- simply walks off down the street. They never run from you.
patrol.get_away = function(squad, ped)
	squad.away = squad.away or {}
	local f = squad.away[ped]
	local x, y = coords(ped)
	if x == nil then return end
	if f == nil then
		f = { tries = 0, at = 0, x = x, y = y, off = false }
		squad.away[ped] = f
	end
	if squad.age < f.at or f.there then return end
	if squad.haven ~= nil and not exists(squad.haven) then squad.haven, squad.looked = nil, 0 end
	if squad.haven ~= nil and f.tries > 0 and distance(ped, squad.haven) < 9 then
		f.there, f.off = true, true
		wander(ped)
		return
	end
	f.off = f.tries > 0 and (x - f.x) * (x - f.x) + (y - f.y) * (y - f.y) > 9
	if f.off then
		f.x, f.y, f.at = x, y, squad.age + 2.5
		return
	end
	-- That car cannot be reached: another one, for everyone who comes to a halt.
	if f.tries > 0 and f.haven ~= nil and f.haven == squad.haven then squad.haven = nil end
	if squad.haven == nil and (squad.looked or 0) < 8 then return end -- still looking
	f.x, f.y, f.at = x, y, squad.age + 2.5
	f.tries, f.haven = f.tries + 1, squad.haven
	if f.tries == 1 then
		log(squad.kind .. " member leaves: " .. (f.haven ~= nil and "for a car " .. math.floor(distance(ped, f.haven)) .. " m off" or "away from the body"))
	elseif f.tries == 2 then
		log(squad.kind .. " member did not get away at first, tries again")
	end
	clear_then(ped, function(p)
		if f.haven ~= nil and exists(f.haven) and f.tries <= 4 then
			go_to(p, f.haven, 5.0, 3.0)
		elseif f.tries <= 3 and exists(squad.target) then
			call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", p, squad.target, 0, "0x0000000000000000")
		else
			wander(p)
		end
	end)
end

-- Whether all of them are well away and out of your sight.
patrol.all_away = function(squad, team)
	for _, ped in ipairs(team) do
		local f = squad.away ~= nil and squad.away[ped] or nil
		local x, y, z = coords(ped)
		if f == nil or not f.off or x == nil or sight(ped) < 60 or project(x, y, z + 0.8) ~= nil then return false end
	end
	return #team > 0
end

-- Attacks until the target is out, then everyone runs for it.
local function lead_crew(squad, team)
	if squad.won then
		if not squad.running and squad.haven ~= nil and exists(squad.haven) then
			-- Chosen a while ago: it may have driven off, or the target may have run towards it.
			local ok, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", squad.haven)
			if not ok or speed > 0.3 or (exists(squad.target) and distance(squad.target, squad.haven) < 40) then
				squad.haven, squad.looked = nil, 0
			end
		end
		patrol.find_haven(squad)
		for _, ped in ipairs(team) do patrol.get_away(squad, ped) end
		squad.running = true
		return
	end
	local fighting, busy = 0, {}
	for _, ped in ipairs(team) do
		local ok, yes = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, squad.target)
		if ok and yes == true then fighting = fighting + 1 end
		busy[ped] = patrol.unstick(squad, ped)
	end
	patrol.find_haven(squad)
	if fighting > 0 then
		squad.fought, squad.quiet, squad.met = true, squad.age, true
	elseif squad.fought and squad.age - squad.quiet > 1.5 then
		-- They stopped fighting, but the target is still up (run_squads looks after that): at it again.
		squad.fought, squad.order, squad.again = false, 0, (squad.again or 0) + 1
	end
	if squad.age < squad.order then return end
	squad.order = squad.age + 2
	if fighting < #team then
		for _, ped in ipairs(team) do
			local ok, yes = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, squad.target)
			if not (ok and yes == true) and not busy[ped] then
				squad.sent_at = squad.sent_at or {}
				if distance(ped, squad.target) > 28 then
					local ok2, v = call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
					if squad.sent_at[ped] == nil or not ok2 or v < 1 or squad.age - squad.sent_at[ped] > 8 then
						squad.sent_at[ped] = squad.age
						go_to(ped, squad.target, 5.0, 3.0)
						keep(ped)
					end
				else
					squad.sent_at[ped] = nil
					patrol.make_fierce(squad, ped)
					call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", ped, squad.target, 0, 16, 0, 0)
					keep(ped)
				end
			end
		end
	end
end

-- An arrest ends once you are far off, or have looked away for a few seconds from some distance.
local function gone_from_view(squad)
	local far = sight(squad.target)
	if far > 60 then return true end
	local x, y, z = coords(squad.target)
	if far > 12 and squad.age - squad.won_at > 15 and x ~= nil and project(x, y, z) == nil then
		squad.unseen = (squad.unseen or 0) + 0.25
	else
		squad.unseen = 0
	end
	return squad.unseen > 3
end

-- Whether someone is an officer or crew member at work.
is_sent = function(ped)
	if wheel.ghosts[ped] then return true end
	for _, squad in ipairs(S.squads) do
		for _, member in ipairs(squad.members) do
			if member == ped then return true end
		end
	end
	return false
end

---------------------------------------------------------------- the squad car

-- The road around a point, as a grid of cells that are road or not. The game has no proven call for a
-- route, but it does say whether a point is on a road, and that is enough to find one.
local CELL, REACH = 5, 20 -- metres to a cell, and cells each way from the middle

patrol.survey = function(x, y, z)
	return { x = x, y = y, z = z, next = 0, road = {}, height = {}, good = {}, seen = {}, pass = 1, found = 0, ways = nil,
		ready = false }
end

-- Looks at some more cells. Returns true when all are done.
patrol.look = function(map, how_many)
	local wide = REACH * 2 + 1
	for _ = 1, how_many do
		if map.next >= wide * wide then return true end
		local i = map.next
		map.next = i + 1
		local x = map.x + (i % wide - REACH) * CELL
		local y = map.y + (math.floor(i / wide) - REACH) * CELL
		local ok, h = call("PATH::GET_APPROX_HEIGHT_FOR_POINT", "f32,f32->f32", x, y)
		if not ok or type(h) ~= "number" or math.abs(h - map.z) > 8 then h = map.z end
		local ok2, on = call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, h)
		if not (ok2 and on == true) and math.abs(h - map.z) > 1 then
			-- The height is that of whatever is on top there, such as a roof or a bridge: try the suspect's.
			h = map.z
			ok2, on = call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, h)
		end
		if ok2 and on == true then map.road[i], map.height[i], map.found = true, h, map.found + 1 end
	end
	return map.next >= wide * wide
end

-- What counts as a road to drive on, best first: how many of a cell and its eight neighbours are road, and
-- how many cells away it may be. Wide and near, then narrow and near, then further off.
local PASSES = { { 5, 9 }, { 3, 9 }, { 5, 29 }, { 3, 29 } }
local ENOUGH = 9 -- steps of road a car needs to come from

-- Whether a cell is road with enough road around it, so not at the kerb.
patrol.is_good = function(map, i)
	if map.good[i] == nil then
		local wide, around = REACH * 2 + 1, 0
		if map.road[i] then
			for dy = -1, 1 do
				for dx = -1, 1 do
					if map.road[i + dx + dy * wide] then around = around + 1 end
				end
			end
		end
		map.good[i] = around >= PASSES[map.pass][1]
	end
	return map.good[i]
end

local AROUND = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

-- Every way along the road from a cell near the middle: where each cell is reached from, and how many steps
-- it takes. A patch that leads nowhere, such as a car park, is passed over for the next nearest road. Goes on
-- where it left off. Returns true when done; ways stays nil when there is no road at all.
patrol.spread = function(map, how_many)
	local wide = REACH * 2 + 1
	if map.order == nil then
		local reach = PASSES[map.pass][2]
		map.order, map.pick = {}, 1
		local far = {}
		for i in pairs(map.road) do
			local dx, dy = i % wide - REACH, math.floor(i / wide) - REACH
			far[i] = dx * dx + dy * dy
			if far[i] <= reach * reach and patrol.is_good(map, i) then table.insert(map.order, i) end
		end
		table.sort(map.order, function(a, b)
			if far[a] ~= far[b] then return far[a] < far[b] end
			return a < b
		end)
		return false
	end
	if map.ways == nil then
		while map.order[map.pick] ~= nil and map.seen[map.order[map.pick]] do map.pick = map.pick + 1 end
		local start = map.order[map.pick]
		if start == nil then
			if map.pass == #PASSES then return true end
			map.pass, map.good, map.seen, map.order = map.pass + 1, {}, {}, nil
			return false
		end
		map.ways = { from = { [start] = start }, steps = { [start] = 0 }, cells = { start }, start = start, at = 1, deepest = 0 }
		return false
	end
	local w = map.ways
	for _ = 1, how_many do
		local i = w.cells[w.at]
		if i == nil then
			if w.deepest >= ENOUGH then return true end
			for _, cell in ipairs(w.cells) do map.seen[cell] = true end
			map.ways = nil
			return false
		end
		w.at = w.at + 1
		for _, d in ipairs(AROUND) do
			local col, j = i % wide + d[1], i + d[1] + d[2] * wide
			if col >= 0 and col < wide and w.from[j] == nil and patrol.is_good(map, j) then
				w.from[j], w.steps[j] = i, w.steps[i] + 1
				w.deepest = math.max(w.deepest, w.steps[j])
				table.insert(w.cells, j)
			end
		end
	end
	return false
end

-- A small bite of the work on a map, every frame, until it is ready. Asking about a point takes this build
-- a third of a millisecond, so it goes by the clock: about 4 ms a frame.
patrol.work = function(map)
	if map.ready then return end
	local clock = type(vise.perf) == "table" and vise.perf.now_ms or nil
	local start = clock ~= nil and clock() or 0
	for _ = 1, clock ~= nil and 9 or 3 do
		if patrol.look(map, 4) then
			if patrol.spread(map, 60) then map.ready = true end
			return
		end
		if clock ~= nil and clock() - start > 4 then return end
	end
end

patrol.point = function(map, i)
	local wide = REACH * 2 + 1
	return map.x + (i % wide - REACH) * CELL, map.y + (math.floor(i / wide) - REACH) * CELL, map.height[i]
end

-- The cells from one end of a spread to its start, as points, with the corners rounded off.
patrol.trail = function(map, ways, i, outward)
	local path = {}
	while true do
		local x, y, z = patrol.point(map, i)
		if outward then table.insert(path, 1, { x, y, z }) else table.insert(path, { x, y, z }) end
		if i == ways.start then break end
		i = ways.from[i]
	end
	for _ = 1, 2 do
		for k = 2, #path - 1 do
			path[k][1] = (path[k - 1][1] + path[k][1] * 2 + path[k + 1][1]) / 4
			path[k][2] = (path[k - 1][2] + path[k][2] * 2 + path[k + 1][2]) / 4
		end
	end
	return path
end

-- A way in: from a stretch of road far enough off, and out of your view where there is one. Asking the game
-- whether a point is in view costs a call, so only a handful of candidates are asked about.
patrol.way_in = function(map)
	local ways = map.ways
	if ways == nil then return nil end
	local far = {}
	for _, i in ipairs(ways.cells) do
		if ways.steps[i] >= ENOUGH then table.insert(far, i) end
	end
	local best, score = nil, 0
	for k = 1, 16 do
		local i = far[math.ceil(#far * k / 16)]
		if i ~= nil then
			local px, py, pz = patrol.point(map, i)
			local mark = math.min(ways.steps[i], 18) + math.random() * 3
			if project(px, py, pz + 1) == nil then mark = mark + 20 end
			if mark > score then best, score = i, mark end
		end
	end
	if best == nil then return nil end
	return patrol.trail(map, ways, best, false)
end

-- A way out: far along the road, rather ahead of the car than behind it, and away from you.
-- onward: this continues a way that is being driven, so there is no turning back.
patrol.way_out = function(map, x, y, heading, onward)
	local ways, me = map.ways, player()
	if ways == nil then return nil end
	local mx, my = x, y
	if me ~= nil then
		local px, py = coords(me)
		if px ~= nil then mx, my = px, py end
	end
	local here = math.sqrt((x - mx) * (x - mx) + (y - my) * (y - my))
	local best, score = nil, -1000
	for _, i in ipairs(ways.cells) do
		if ways.steps[i] >= (onward and 5 or 8) then
			local px, py = patrol.point(map, i)
			local ox, oy = px - x, py - y
			local ahead = (-math.sin(heading) * ox + math.cos(heading) * oy) / math.max(1, math.sqrt(ox * ox + oy * oy))
			local away = math.sqrt((px - mx) * (px - mx) + (py - my) * (py - my)) - here
			local mark = ways.steps[i] + ahead * 12 + away * 0.3
			if mark > score and not (onward and ahead < 0.1) then best, score = i, mark end
		end
	end
	if best == nil then return nil end
	return patrol.trail(map, ways, best, true)
end

patrol.next = function(squad, stage)
	squad.car.stage, squad.car.since, squad.car.told, squad.car.moved_at = stage, squad.age, false, nil
	squad.car.ordered_at, squad.car.parked_at, squad.car.back_until = nil, nil, nil
end

local function in_car(ped)
	local ok, yes = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false)
	return ok and yes == true
end

patrol.in_car = in_car

local function speed_of(ent)
	local ok, v = call("ENTITY::GET_ENTITY_SPEED", "h->f32", ent)
	if ok and type(v) == "number" then return v end
	return 0
end

local function siren(car, on) -- SET_VEHICLE_SIREN does nothing
	if (on or car.siren) and exists(car.ent) then call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car.ent, on) end
	car.siren = on
end

-- taken: the car has left your sight and goes from the game. Otherwise it stays behind as any other car.
patrol.let_go = function(car, taken)
	if car.model ~= nil and not car.released then
		car.released = true
		call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", car.model)
	end
	if car.ent == nil or not exists(car.ent) then return end
	siren(car, false)
	if taken then
		remove_later(car.ent)
		return
	end
	local b = buffer.create(16)
	buffer.writestring(b, 0, car.ent, 16)
	call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b)
end

-- When the car cannot come, the officers do without it.
patrol.give_up = function(squad, why)
	log("no squad car: " .. why)
	patrol.let_go(squad.car, true)
	squad.map, squad.car = squad.car.map, nil
	if squad.kind == "driveby" then squad.kind, squad.alone = "crew", nil end
	toast(squad.kind == "police" and "Officers come on foot" or "They come on foot")
	if #squad.members == 0 and squad.waiting == SQUADS[squad.kind].size and not come_on_foot(squad) then
		squad.waiting = 0
		log(squad.kind .. " cannot come: you or the suspect are not there")
		toast("No way to get there", true)
	end
end

-- Follows a path by steering at a point on it about a second ahead, which moves on as the car does. So a
-- point that is missed is simply left behind, where driving from one to the next would circle back for it.
-- Returns nil while driving, "end" at the end of the path, or "stuck" after 8 seconds without getting on.
patrol.follow = function(squad, driver, pace)
	local car = squad.car
	local x, y = coords(car.ent)
	if x == nil then return "end" end
	if wheel.jobs[car.ent] ~= nil then -- you are hacking it: they get on with it afterwards
		car.moved_at, car.ordered_at = squad.age, nil
		return nil
	end
	local path = car.path
	local best, near = nil, car.at
	for k = math.max(1, car.at - 1), math.min(#path, car.at + 14) do
		local d = (path[k][1] - x) * (path[k][1] - x) + (path[k][2] - y) * (path[k][2] - y)
		if best == nil or d < best then best, near = d, k end
	end
	if near > car.at or car.moved_at == nil then car.at, car.moved_at = math.max(car.at, near), squad.age end
	local left = #path - car.at
	if left <= 0 or (left == 1 and best < (car.final and 6 or 36)) then return "end" end
	-- Slower into a bend: compare where the road goes now with where it goes a little later.
	local function way(k)
		local a, b = path[math.min(k, #path)], path[math.min(k + 2, #path)]
		return b[1] - a[1], b[2] - a[2]
	end
	local ax, ay = way(car.at)
	for ahead = 2, 5 do
		local bx, by = way(car.at + ahead)
		local size = math.sqrt((ax * ax + ay * ay) * (bx * bx + by * by))
		if size > 0.1 then
			local straight = (ax * bx + ay * by) / size
			if straight < 0.5 then pace = math.min(pace, 6) elseif straight < 0.87 then pace = math.min(pace, 9) end
		end
	end
	if left < 4 then pace = math.min(pace, 7) end
	-- Something is in the way: back off a little and try again.
	if car.back_until ~= nil then
		if squad.age < car.back_until then
			roll(car.ent, -2.5)
			return squad.age - car.moved_at > 8 and "stuck" or nil
		end
		car.back_until, car.parked_at, car.ordered_at = nil, nil, nil
	end
	local speed = speed_of(car.ent)
	if speed > 1.5 then car.parked_at = nil else car.parked_at = car.parked_at or squad.age end
	-- On the move the order is renewed all the time. From a standstill it is given once and left alone for a
	-- while: every new order makes the driver start over with getting under way.
	if car.ordered_at == nil or car.parked_at == nil or squad.age - car.ordered_at > 2.5 then
		car.ordered_at = squad.age
		local goal = path[math.min(#path, car.at + math.ceil(clamp(speed, 7, 16) / CELL))]
		call("TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT", "h,h,v3,f32,f32,u32,b->", driver, car.ent, goal[1], goal[2], goal[3], pace, 2.0, 0, false)
	end
	-- Still standing after a moment: the engine is seen to, and the car is eased off by hand.
	local standing = car.parked_at ~= nil and squad.age - car.parked_at or 0
	if standing >= 0.9 and stalled[car.ent] == nil then
		engine(car.ent, true)
		if standing < 3.2 then roll(car.ent, speed + 1.6) else car.back_until = squad.age + 1.3 end
	end
	if squad.age - car.moved_at > 8 then return "stuck" end
	return nil
end

-- A car that is stuck, or stands far off, is moved along its path to a spot nearer the suspect. Only while
-- you see neither the car nor the spot, and only where nothing stands. Returns true when it was moved.
patrol.help_on = function(squad)
	local car, me = squad.car, player()
	if me == nil or (car.helped or 0) >= 4 then return false end
	local x, y, z = coords(car.ent)
	local mx, my = coords(me)
	local tx, ty = coords(squad.target)
	if x == nil or mx == nil or tx == nil or project(x, y, z + 0.8) ~= nil then return false end
	local now, tries = math.sqrt((x - tx) * (x - tx) + (y - ty) * (y - ty)), 0
	for k = math.min(#car.path, car.goal_at or #car.path), 2, -1 do
		local p = car.path[k]
		local to_target = math.sqrt((p[1] - tx) * (p[1] - tx) + (p[2] - ty) * (p[2] - ty))
		local to_me = math.sqrt((p[1] - mx) * (p[1] - mx) + (p[2] - my) * (p[2] - my))
		if to_target > 9 and to_target < now - 10 and to_me > 16 and project(p[1], p[2], p[3] + 0.8) == nil then
			tries = tries + 1
			local free = true
			for _, veh in ipairs(vehicles_in(p[1], p[2], p[3], 8)) do
				if veh ~= car.ent then free = false end
			end
			if free then
				local from, to = car.path[k - 1], car.path[math.min(k + 1, #car.path)]
				call("ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,b,f32->", car.ent, p[1], p[2], p[3] + 0.4, false, false, false, false, 0.0)
				call("ENTITY::SET_ENTITY_HEADING", "h,f32->", car.ent, math.atan2(-(to[1] - from[1]), to[2] - from[2]) % (2 * PI))
				call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", car.ent, true, 0, true)
				car.at, car.moved_at, car.helped, car.helped_at = k, squad.age, (car.helped or 0) + 1, squad.age
				log((squad.kind == "police" and "squad car" or "drive-by car") .. " moved on, unseen: from " .. math.floor(now) .. " m to " .. math.floor(to_target) .. " m away")
				return true
			end
			if tries >= 4 then return false end
		end
	end
	return false
end

patrol.brake = function(squad, driver) call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", driver, squad.car.ent, 27, 4000) end

-- Walks someone to a seat and in. Whoever has not made it in time is put in it.
patrol.board = function(squad, ped, seat, pace, late)
	if in_car(ped) then return true end
	if late then
		call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, squad.car.ent, seat)
		return in_car(ped)
	end
	return false
end

local STAGES = {}

STAGES.survey = function(squad, car, time)
	if car.map == nil then
		local x, y, z = coords(squad.target)
		car.map = patrol.survey(x, y, z)
	end
	if not car.map.ready then return end
	car.path, car.at = patrol.way_in(car.map), 2
	car.goal_at = car.path ~= nil and #car.path or nil -- nearest to them; what is added later leads away again
	car.aim_x, car.aim_y = car.map.x, car.map.y -- where they were when the route was made
	if car.path == nil then
		return patrol.give_up(squad, "no road within 100 m of them to drive in on (" .. car.map.found .. " spots of road, at "
			.. math.floor(car.map.x) .. " " .. math.floor(car.map.y) .. " " .. math.floor(car.map.z) .. ")")
	end
	car.way = car.path -- kept: it is a way out as well, if there is no other
	local models = squad.kind == "police" and { "buffalo6" } or { "emperor", "primo", "stanier", "willard" }
	car.model = vise.mm3_64(models[math.random(1, #models)])
	call("STREAMING::REQUEST_MODEL", "u64->", car.model)
	patrol.next(squad, "make")
end

STAGES.make = function(squad, car, time)
	local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", car.model)
	if not (ok and loaded == true) then
		if time > 8 then return patrol.give_up(squad, "its model did not load") end
		return
	end
	local a, b = car.path[1], car.path[2]
	car.before = {}
	for _, veh in ipairs(vehicles_in(a[1], a[2], a[3], 24)) do car.before[veh] = true end
	car.heading = math.atan2(-(b[1] - a[1]), b[2] - a[2])
	local ok2, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", car.model, a[1], a[2], a[3] + 0.5, car.heading)
	if not ok2 or taken == -1 then return patrol.give_up(squad, "the game refused it") end
	if taken == 1 then patrol.next(squad, "find") end
end

STAGES.find = function(squad, car, time)
	local a = car.path[1]
	for _, veh in ipairs(vehicles_in(a[1], a[2], a[3], 24)) do
		local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
		if not car.before[veh] and ok and model == car.model then
			car.ent = veh
			call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
			if squad.kind == "police" then
				call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", veh, ({ 0x845C4327, 0x84F29776, 0x6FCFC207 })[math.random(1, 3)])
			end
			engine(veh, true)
			local x, y, z = coords(veh)
			make_members(squad, x, y, z, car.heading, 2.6)
			return patrol.next(squad, "crew")
		end
	end
	if time > 6 then patrol.give_up(squad, "it did not appear") end
end

STAGES.crew = function(squad, car, time, team)
	if squad.waiting > 0 and time < 12 then return end
	if #team == 0 then return patrol.give_up(squad, "nobody to drive it") end
	if squad.kind ~= "police" and time < 20 then
		-- Guns first, while they still stand beside the car out of sight.
		local armed = true
		for _, ped in ipairs(team) do
			if not arm(squad, ped) then armed = false end
		end
		if not armed then return end
	end
	for _, ped in ipairs(team) do call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, car.ent, patrol.seat_of(squad, ped)) end
	squad.driver = team[1]
	if squad.kind == "police" then siren(car, true) end
	log((squad.kind == "police" and "squad car" or "drive-by car") .. " on its way, " .. #car.path * CELL .. " m of road")
	patrol.next(squad, squad.kind == "police" and "drive" or "pass")
end

-- The road may end well short of the suspect. Where the ground between is open, wide enough for a car and
-- level, the car drives on across it, to about 11 m from them. Returns true when there is more to drive.
patrol.last_stretch = function(squad)
	local car = squad.car
	local x, y, z = coords(car.ent)
	local tx, ty = coords(squad.target)
	if car.final or x == nil or tx == nil then return false end
	car.final = true
	local far = math.sqrt((tx - x) * (tx - x) + (ty - y) * (ty - y))
	local ux, uy, open, level = (tx - x) / far, (ty - y) / far, 0, z
	for along = 5, far - 11, 3 do
		local clear = true
		for _, side in ipairs({ -1.4, 0, 1.4 }) do
			local px, py = x + ux * along - uy * side, y + uy * along + ux * side
			local nx, ny, nz = walkable(px, py, level, 1.2)
			if nx == nil or math.abs(nx - px) > 1.2 or math.abs(ny - py) > 1.2 or math.abs(nz - level) > 1.3 then
				clear = false
				break
			end
			if side == 0 then level = nz end
		end
		if not clear then break end
		open = along
		table.insert(car.path, { x + ux * along, y + uy * along, level })
	end
	if open < 8 then return false end
	car.moved_at = nil
	log("squad car drives on " .. math.floor(open) .. " m off the road")
	return true
end

STAGES.drive = function(squad, car, time, team)
	local away = distance(car.ent, squad.target)
	if away < 32 then hold_suspect(squad) end
	-- The people in it may not come along when the car is moved: they are put back in, still unseen.
	if car.helped_at ~= nil and squad.age - car.helped_at < 2.5 then
		for _, ped in ipairs(team) do
			if not in_car(ped) then call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, car.ent, patrol.seat_of(squad, ped)) end
		end
	end
	local driver, how = squad.driver, "there"
	if driver == nil or not exists(driver) or is_dead(driver) or not in_car(driver) then
		driver, how = nil, "no driver"
	elseif away >= 9 then
		how = patrol.follow(squad, driver, car.final and 6 or 14)
		if how == "end" and away > 17 and patrol.last_stretch(squad) then return end
		if how == nil and time > 75 then how = "too slow" end
		if how == nil then return end
		if how ~= "end" and away > 25 then
			if patrol.help_on(squad) then return end
			if how == "stuck" and squad.age - car.moved_at < 10 then return end -- it may yet get free
		end
	end
	log("squad car stops " .. math.floor(away) .. " m from them after " .. math.floor(time) .. " s: " .. how)
	if driver ~= nil then patrol.brake(squad, driver) end
	patrol.next(squad, "stop")
end

STAGES.stop = function(squad, car, time, team)
	if speed_of(car.ent) > 0.8 and time < 3 then return end
	siren(car, false)
	for _, ped in ipairs(team) do call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", ped, 0, 0) end
	patrol.next(squad, "out")
end

STAGES.out = function(squad, car, time, team)
	local inside = 0
	for _, ped in ipairs(team) do
		if in_car(ped) then
			inside = inside + 1
			if time > 4.5 then call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false) end
		end
	end
	if inside > 0 and time < 6 then return end
	if squad.kind ~= "police" and not squad.won then
		-- A long way off: part of it is done where you do not see it.
		for _, ped in ipairs(team) do
			if distance(ped, squad.target) > 50 and patrol.slip(squad, ped, false) then log("driveby member goes the rest unseen") end
		end
	end
	squad.order = 0
	patrol.next(squad, "foot")
end

-- Everyone keeps their own seat, whoever else is on their feet: the first at the wheel, the second beside.
patrol.seat_of = function(squad, ped)
	squad.seats = squad.seats or {}
	if squad.seats[ped] == nil then
		local taken = {}
		for _, seat in pairs(squad.seats) do taken[seat] = true end
		local seat = -1
		while taken[seat] or seat == 1 do seat = seat + 1 end -- seat 1, behind the driver, is the suspect's
		squad.seats[ped] = seat
	end
	return squad.seats[ped]
end

-- Someone who did not make it into the car and is close to you must not vanish before your eyes.
patrol.left_behind = function(squad, ped)
	return squad.car ~= nil and exists(ped) and not in_car(ped) and sight(ped) < 45
end

-- Sends someone to a seat, and again whenever they are no longer on their way to it.
patrol.send_in = function(squad, ped, seat, pace, seconds)
	local car = squad.car
	local last = car.sent[ped]
	if in_car(ped) or is_floored(ped) then return end
	local ok, at_it = call("PED::IS_PED_GETTING_INTO_A_VEHICLE", "h->b", ped)
	if last ~= nil and ((ok and at_it == true) or (squad.nudge ~= 0 and squad.age - last < 1.8)) then return end
	-- Asked before and no nearer since: they have gone their own way.
	local away = distance(ped, car.ent)
	if last ~= nil then
		if away > (car.near[ped] or 0) - 0.5 then car.strays[ped] = (car.strays[ped] or 0) + 1 else car.strays[ped] = 0 end
	end
	car.sent[ped], car.near[ped] = squad.age, away
	call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, car.ent, math.floor(seconds * 1000), seat, pace, 0)
	keep(ped)
end

-- Where one stands to get into a seat, on the ground beside the car.
patrol.door = function(car, seat)
	local side, along = 1.9, -0.9
	if seat == -1 or seat == 1 then side = -1.9 end
	if seat <= 0 then along = 0.2 end
	local ok, x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car.ent, side, along, 0)
	if ok and type(x) == "number" then return x, y, z, side, along end
	return nil
end

-- Whether someone on their way has stood still for a second.
patrol.stalled = function(squad, ped)
	local car = squad.car
	car.still = car.still or {}
	if speed_of(ped) > 0.3 then
		car.still[ped] = nil
		return false
	end
	car.still[ped] = car.still[ped] or squad.age
	if squad.age - car.still[ped] < 1 then return false end
	car.still[ped] = squad.age + 0.5 -- time to get going again
	return true
end

-- One officer leads the way to the car, the suspect follows right behind, and the other officer brings up the
-- rear. So the suspect is never ahead of the police, and patrol.walk_only holds them to a walk.
-- The suspect is walked to the door first and only told to get in there. If the game does not manage that,
-- they are put in the seat, but only from right beside it: nobody jumps through the air.
STAGES.load = function(squad, car, time, team)
	local target, lead = squad.target, team[1]
	if in_car(target) then return patrol.next(squad, "board") end
	if not car.told then
		car.told, squad.nudge = true, 1
		car.sent, car.near, car.strays = {}, {}, {}
		car.beside, squad.order = {}, 0
		car.walk_at, car.walk_from, car.stuck, car.door_at = nil, 0, 0, nil
		car.lead, car.leading, car.led_at, car.still, car.set_off = nil, nil, nil, nil, false
		freeze(target, false)
		call("TASK::CLEAR_PED_TASKS", "h,b->", target, true)
		if distance(target, car.ent) > 25 then patrol.help_on(squad) end
		car.from_x, car.from_y = coords(target)
		-- The way out is worked out while they are busy, so the car can leave at once.
		local x, y, z = coords(car.ent)
		car.map = patrol.survey(x, y, z)
		car.late = 16 + distance(target, car.ent)
		return
	end
	local x, y = coords(target)
	local dx, dy, _, side, along = patrol.door(car, 1)
	local to_door = 1000
	if x ~= nil and dx ~= nil then to_door = math.sqrt((x - dx) * (x - dx) + (y - dy) * (y - dy)) end
	if not car.set_off then
		-- Going by where they are, because a look at their speed can miss the moment they get going.
		squad.think = 0.1
		local mx, my = (x or 0) - (car.from_x or 0), (y or 0) - (car.from_y or 0)
		car.set_off = mx * mx + my * my > 0.16 or time > 7
	end
	local again = squad.order == 0 or lead ~= car.lead -- someone got up, or someone else leads now
	squad.order, car.lead = squad.age, lead
	if squad.fallen then
		car.led_at, car.door_at = nil, nil
	elseif car.door_at == nil then
		if to_door < 2.7 then
			car.door_at = squad.age
		else
			if car.led_at == nil or again or (distance(target, lead) > 2 and patrol.stalled(squad, target)) then
				car.led_at = squad.age
				escort(target, lead, 0.4, -0.9, 2.0)
			end
			if car.walk_at == nil or squad.age - car.walk_at > 4 then
				if car.walk_at ~= nil and to_door > car.walk_from - 0.7 then car.stuck = car.stuck + 1 end
				car.walk_at, car.walk_from = squad.age, to_door
				if car.stuck >= 5 then car.door_at = squad.age end -- no way through: let the game find one
			end
		end
	end
	if car.door_at ~= nil then patrol.send_in(squad, target, 1, 1.6, 12) end
	-- The leading officer goes ahead, waits after two steps if the suspect is not up yet, and from then on only
	-- when they are far behind. An order is only given again when someone has come to a halt: every new one
	-- makes people hesitate.
	if not in_car(lead) then
		local now, gap = "go", distance(lead, target)
		if car.door_at ~= nil then
			now = "aside"
		elseif squad.fallen or gap > 8 or (car.leading == "wait" and gap > 4) or (not car.set_off and gap > 2) then
			now = "wait"
		end
		if again or now ~= car.leading or (now == "go" and patrol.stalled(squad, lead)) then
			car.leading = now
			if now == "wait" then
				stand(lead, 20000)
				keep(lead)
			else
				escort(lead, car.ent, now == "go" and side or side - 0.9, now == "go" and along + 0.7 or along + 1.9, 1.8)
			end
		end
	end
	for i = 2, #team do
		local officer = team[i]
		if not in_car(officer) then
			if car.door_at ~= nil then
				patrol.send_in(squad, officer, patrol.seat_of(squad, officer), 1.6, 14) -- already gets in, to save time
			elseif car.beside[officer] == nil or again or (distance(officer, target) > 2.5 and patrol.stalled(squad, officer)) then
				car.beside[officer] = squad.age
				escort(officer, target, 0.3, -1.4, 2.0)
			end
		end
	end
	squad.nudge = 1
	local tried = car.door_at ~= nil and squad.age - car.door_at or 0
	local helped = not squad.fallen and tried > 6 and (to_door < 3.5 or tried > 20)
	if patrol.board(squad, target, 1, 1.0, helped) or time > car.late + 40 then patrol.next(squad, "board") end
end

-- How fast they go to the car: 1 is a stroll, 2 a run, and STEPS makes for quicker steps. The suspect may go
-- a little faster than the officer in front, or they could never close a gap.
local WALK, STEPS = 1.65, 1.2

-- Holds the suspect and whoever leads them to a brisk walk, every frame: "stay at this spot" orders make people
-- hurry to catch up otherwise.
patrol.walk_only = function(squad)
	for _, ped in ipairs({ squad.target, squad.car.lead }) do
		if exists(ped) then
			call("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, ped == squad.target and WALK + 0.35 or WALK)
			call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, STEPS)
			squad.capped = squad.capped or {}
			squad.capped[ped] = true
		end
	end
end

patrol.free_pace = function(squad)
	for ped in pairs(squad.capped or {}) do
		if exists(ped) then
			call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", ped)
			call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, 1.0)
		end
	end
	squad.capped = nil
end

STAGES.board = function(squad, car, time, team)
	-- Out of the car again: the suspect goes back in first. Twice at most.
	if not squad.alone and not in_car(squad.target) and (car.again or 0) < 2 then
		car.again = (car.again or 0) + 1
		patrol.next(squad, "load")
		return
	end
	if not car.told then
		car.told, squad.nudge, car.late = true, 1, 12
		car.sent, car.near, car.strays = {}, {}, {}
		for _, officer in ipairs(team) do
			car.late = math.max(car.late, 12 + distance(officer, car.ent) * 0.5)
			if not in_car(officer) then call("TASK::CLEAR_PED_TASKS", "h,b->", officer, true) end
		end
		return
	end
	local seated = 0
	for _, officer in ipairs(team) do
		local seat = patrol.seat_of(squad, officer)
		patrol.send_in(squad, officer, seat, 1.5, car.late - 1)
		if patrol.board(squad, officer, seat, 1.5, time > car.late or (car.strays[officer] or 0) >= 2) then seated = seated + 1 end
	end
	squad.nudge = 1
	local missing = 0
	for _ in pairs(squad.down) do missing = missing + 1 end
	if (seated < #team or missing > 0) and time < car.late + 10 then return end
	-- Whoever made it in, one of them has to be at the wheel.
	local ok, driver = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", car.ent, -1, false)
	if ok and exists(driver) and is_sent(driver) then
		squad.driver = driver
	else
		squad.driver, squad.seats = team[1], { [team[1]] = -1 }
		call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", team[1], car.ent, -1)
	end
	engine(car.ent, true)
	for door = 0, 3 do call("VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", car.ent, door, false) end
	if not squad.alone and not car.logged then
		car.logged = true
		log("suspect in the car: " .. tostring(in_car(squad.target)) .. ", officers in after " .. math.floor(time) .. " s")
	end
	patrol.next(squad, "leave")
end

patrol.extend = function(car)
	-- The next stretch is worked out while this one is being driven, so the car never has to stop for it.
	local path = car.path
	local last, before = path[#path], path[math.max(1, #path - 3)]
	if not car.no_more and #path - car.at < 22 then
		if car.map == nil then
			car.map = patrol.survey(last[1], last[2], last[3])
		elseif car.map.ready then
			local more = patrol.way_out(car.map, last[1], last[2], math.atan2(-(last[1] - before[1]), last[2] - before[2]), true)
			car.map = nil
			if more == nil then
				car.no_more = true
			else
				for k = 2, #more do table.insert(path, more[k]) end
			end
		end
	end
end

-- Goes after a target that has moved: works out the roads around where they are now while the car drives on,
-- then turns onto the way that leads there. again: also when they have not moved, for another pass.
patrol.chase = function(squad, again)
	local car = squad.car
	local tx, ty, tz = coords(squad.target)
	local x, y = coords(car.ent)
	if tx == nil or x == nil then return end
	if car.hunt == nil then
		if squad.age < (car.hunt_at or 0) then return end
		local mx, my = tx - car.aim_x, ty - car.aim_y
		if again or car.astray or mx * mx + my * my > 16 * 16 then car.hunt = patrol.survey(tx, ty, tz) end
		return
	end
	if not car.hunt.ready then return end
	local map, ways = car.hunt, car.hunt.ways
	car.hunt, car.aim_x, car.aim_y = nil, map.x, map.y
	car.hunt_at, car.astray = squad.age + 3, true -- if nothing comes of it
	if ways == nil then return end
	local heading = heading_of(car.ent)
	local best, score = nil, 18 * 18
	for _, i in ipairs(ways.cells) do
		local px, py = patrol.point(map, i)
		local ox, oy = px - x, py - y
		local far = ox * ox + oy * oy
		if far < score + 60 then
			-- Rather a spot ahead of the car than one behind it.
			if -math.sin(heading) * ox + math.cos(heading) * oy < 0 then far = far + 60 end
			if far < score then best, score = i, far end
		end
	end
	if best == nil then return end
	car.hunt_at, car.astray = 0, false
	car.path, car.at, car.moved_at = patrol.trail(map, ways, best, false), 1, nil
	car.goal_at, car.reached_at = #car.path, nil
	car.map, car.no_more, car.closest, car.waits = map, false, nil, nil
	car.turns = (car.turns or 0) + 1
	log("drive-by car goes after them, " .. math.floor(distance(car.ent, squad.target)) .. " m, turn " .. car.turns)
end

-- The drive-by: the car rolls past the target without stopping, and whoever does not drive shoots from the
-- windows with the game's own fighting. If the target is still up once the car is past, they stop, get out
-- and finish it on foot.
local SHOOTS_FROM_CAR, USES_CAR, LEAVES_CAR = 61, 115, 75 -- the game's combat attributes, as in VICEHUSTLING

STAGES.pass = function(squad, car, time, team)
	local driver = squad.driver
	if driver == nil or not exists(driver) or is_dead(driver) or not in_car(driver) then
		if car.helped_at ~= nil and squad.age - car.helped_at < 2.5 then
			for _, ped in ipairs(team) do
				if not in_car(ped) then call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, car.ent, patrol.seat_of(squad, ped)) end
			end
			return
		end
		log("drive-by without a driver: they get out")
		return patrol.next(squad, "stop")
	end
	if squad.won then
		car.path_out = true -- just keep driving
		return patrol.next(squad, "leave")
	end
	local away = distance(car.ent, squad.target)
	car.closest = math.min(car.closest or away, away)
	car.shoot_at = car.shoot_at or {}
	patrol.extend(car)
	patrol.chase(squad, false)
	if away < 45 then
		for _, ped in ipairs(team) do
			if ped ~= driver and in_car(ped) then
				if car.shoot_at[ped] == nil then
					car.shoot_at[ped] = 0
					patrol.make_fierce(squad, ped)
					call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, USES_CAR, true)
					call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, SHOOTS_FROM_CAR, true)
					call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, LEAVES_CAR, false)
				end
				local ok, yes = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, squad.target)
				if ok and yes == true then
					squad.met = true
				elseif squad.age >= car.shoot_at[ped] then
					car.shoot_at[ped] = squad.age + 2.5
					call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", ped, squad.target, 0, 16, 0, 0)
					keep(ped)
				end
			end
		end
	end
	-- Faster when they run, so that the car keeps up.
	local fleeing = speed_of(squad.target) > 1.5
	local how = patrol.follow(squad, driver, fleeing and (away < 14 and 7 or 13) or away < 16 and 5 or away < 40 and 8 or 14)
	if away < 45 then car.was_near = true end
	if how == nil and time > (car.was_near and 120 or 40) then how = "too slow" end
	local passed = car.closest ~= nil and car.closest < 45 and away > car.closest + 24
	-- As close as the road gets, and that is too far to hit anyone: no use driving on.
	if how == nil and car.goal_at ~= nil and car.at >= car.goal_at - 1 and away > 32 and not passed then
		car.reached_at = car.reached_at or squad.age
		if squad.age - car.reached_at > 0.4 then how = "the road gets no closer" end
	else
		car.reached_at = nil
	end
	if how == nil and (not passed or squad.down_at ~= nil) then return end
	-- Past them, or at the end of the way, and they are off somewhere else: after them again, up to 5 times.
	if how ~= "too slow" and how ~= "stuck" and (car.tries or 0) < 5 and (fleeing or car.hunt ~= nil or car.astray) then
		if car.hunt == nil then patrol.chase(squad, true) end
		if car.waits == nil then car.waits, car.tries = squad.age, (car.tries or 0) + 1 end
		if squad.age - car.waits < 6 then return end
	end
	car.waits = nil
	if (how == "stuck" or how == "too slow") and away > 45 then
		if patrol.help_on(squad) then return end
		if how == "stuck" and squad.age - car.moved_at < 10 then return end
	end
	log("drive-by did not do it, closest " .. math.floor(car.closest or away) .. " m, " .. (passed and "passed" or how) .. ", at " .. car.at .. " of " .. #car.path
		.. " with the target at " .. tostring(car.goal_at) .. ", after " .. math.floor(time) .. " s: they get out " .. math.floor(away) .. " m away")
	toast("They go on on foot")
	for _, ped in ipairs(team) do
		call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, LEAVES_CAR, true)
		call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, USES_CAR, false) -- or they get right back in
	end
	patrol.brake(squad, driver)
	patrol.next(squad, "stop")
end

-- Drives off, one stretch of road after another, until you no longer see the car.
STAGES.leave = function(squad, car, time, team)
	local far = sight(car.ent)
	local x, y, z = coords(car.ent)
	if x == nil then return "gone" end
	if far > 30 and project(x, y, z + 0.8) == nil then car.unseen = (car.unseen or 0) + 0.25 else car.unseen = 0 end
	if far > 180 or car.unseen > 2 or (far > 60 and (time > 75 or (car.stops or 0) >= 2)) then
		log((squad.kind == "police" and "squad car left with them" or "drive-by car left") .. " after " .. math.floor(time) .. " s, " .. math.floor(far) .. " m away")
		return "gone"
	end
	-- Pulled out or knocked out of the car: get back in first.
	if squad.driver == nil or not exists(squad.driver) or is_dead(squad.driver) or not in_car(squad.driver) then
		patrol.next(squad, "board")
		return
	end
	if car.path_out == nil then
		if car.map == nil then car.map = patrol.survey(x, y, z) end
		if not car.map.ready then return end
		car.path, car.at, car.moved_at = patrol.way_out(car.map, x, y, heading_of(car.ent), false), 1, nil
		car.map, car.no_more, car.ordered_at, car.parked_at = nil, false, nil, nil
		if car.path == nil then
			-- No other way: back the way they came.
			car.path = {}
			for k = #car.way, 1, -1 do table.insert(car.path, car.way[k]) end
			local best = nil
			for k, p in ipairs(car.path) do
				local d = (p[1] - x) * (p[1] - x) + (p[2] - y) * (p[2] - y)
				if best == nil or d < best then best, car.at = d, math.min(k + 1, #car.path) end
			end
		end
		car.path_out = true
	end
	patrol.extend(car)
	if not car.under_way and speed_of(car.ent) > 3 then
		car.under_way = true
		log((squad.kind == "police" and "squad car" or "drive-by car") .. " under way " .. math.floor(time * 10) / 10 .. " s after that")
	end
	if patrol.follow(squad, squad.driver, time > 3 and 16 or 11) ~= nil then
		car.path_out, car.map, car.stops = nil, nil, (car.stops or 0) + 1
	end
end

patrol.step = function(squad, team)
	local car = squad.car
	if car.ent ~= nil and not exists(car.ent) then
		if squad.won then return "gone" end
		return patrol.give_up(squad, "it is gone")
	end
	return STAGES[car.stage](squad, car, squad.age - car.since, team)
end

run_squads = function(dt)
	if cast == nil then return end
	if not cuffing.checked then
		cuffing.checked = true
		if string.find(save.cuff_state, "?", 1, true) ~= nil then
			cuff_result("none", "the game went down while they were tried, so they stay off")
		end
	end
	run_leaving(false)
	if near.calm ~= nil then near.calm(near.kit) end
	-- People may still be on their way for a job that is over.
	if #S.squads > 0 or cast.pending_count(cast) > 0 then cast.tick(cast, dt) end
	for i = #S.squads, 1, -1 do
		local squad = S.squads[i]
		squad.age, squad.think = squad.age + dt, squad.think - dt
		if squad.car ~= nil and squad.car.map ~= nil then patrol.work(squad.car.map) end
		if squad.car ~= nil and squad.car.hunt ~= nil then patrol.work(squad.car.hunt) end
		if squad.car ~= nil and squad.car.stage == "load" then patrol.walk_only(squad) elseif squad.capped ~= nil then patrol.free_pace(squad) end
		if squad.think <= 0 then
			squad.think = 0.25
			-- Someone knocked over is back in the team as soon as they are up, and gets their orders and their
			-- gun again. Only after 20 seconds on the ground are they given up on.
			local team, floored = {}, 0
			for _, ped in ipairs(squad.members) do
				if exists(ped) and not is_dead(ped) then
					if is_floored(ped) and not patrol.seated(squad, ped) then
						squad.down[ped] = squad.down[ped] or squad.age
						local lying = squad.age - squad.down[ped]
						if lying < 20 then floored = floored + 1 end
						-- Limp for that long without being hurt: helped to their feet.
						if lying > 6 and lying < 6.5 and not is_out(ped) then
							call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
						end
					else
						if squad.down[ped] ~= nil then
							squad.down[ped], squad.arms[ped] = nil, nil
							squad.order, squad.nudge = 0, 0
						end
						table.insert(team, ped)
					end
				end
			end
			if squad.kind ~= "police" then
				for _, ped in ipairs(squad.members) do
					if exists(ped) and patrol.keep_calm(squad, ped) then break end
				end
			end
			local gone = not exists(squad.target)
			local out = not gone and is_out(squad.target)
			local dead = not gone and is_dead(squad.target)
			if squad.kind == "police" then
				out = dead -- a suspect who was knocked over is still a suspect
				local fallen = not gone and not dead and is_floored(squad.target)
				if squad.fallen and not fallen then squad.rehold = true end
				squad.fallen = fallen
			end
			-- The game may clear a body away at once, so a target that vanished after a fight was hit too.
			-- Down is not dead: someone who is only down is fought on for a while, and may yet get up.
			if out and not dead then squad.down_at = squad.down_at or squad.age else squad.down_at = nil end
			local over = nil
			if squad.kind ~= "police" and not squad.won and not gone and not dead then over = patrol.finished(squad, out) end
			local done = dead or (out and squad.age - squad.down_at > 5) or (gone and squad.met) or over ~= nil
			if squad.kind ~= "police" then out = done end
			if squad.kind ~= "police" and done and not squad.won then
				squad.won, squad.order = true, squad.age
			end
			if squad.won and not squad.told then
				squad.told, squad.leave = true, squad.age + 180
				if squad.car ~= nil then squad.leave = squad.age + 300 end
				if squad.kind ~= "police" and (squad.car == nil or squad.car.stage == "foot") then
					squad.leave, squad.order = squad.age + 20, squad.age
				end
				toast(SQUADS[squad.kind].done)
				if squad.kind == "police" then radio("custody") end
				log(squad.kind .. " done after " .. math.floor(squad.age) .. " s"
					.. (squad.kind == "police" and "" or ", target " .. (gone and "gone" or dead and "dead" or over or "down") .. ", went back at it " .. (squad.again or 0) .. "x" .. patrol.grounds(squad)))
			end
			if #team == 0 and floored == 0 and squad.waiting <= 0 then
				if not squad.won then log(squad.kind .. " lost everyone after " .. math.floor(squad.age) .. " s: " .. patrol.fate(squad)) end
				dismiss(i)
			elseif #team == 0 and floored > 0 then
				squad.order = 0 -- everyone is on the ground: wait for them to get up
			elseif squad.kind == "police" and (gone or dead) and squad.car ~= nil and squad.car.ent ~= nil and not squad.alone
				and squad.car.stage ~= "crew" then
				-- Nobody left to arrest: back to the car and off.
				if not squad.told then
					toast("They got away", true)
					radio("lost")
				end
				squad.alone, squad.won, squad.told, squad.leave = true, true, true, squad.age + 180
				if not gone then freeze(squad.target, false) end
				squad.held = false
				log("police leave without a suspect: " .. (gone and "no longer there" or "dead") .. ", at " .. squad.car.stage)
				patrol.next(squad, "board")
			elseif squad.won and squad.kind == "police" and (gone or out) and not squad.alone then
				if not gone then freeze(squad.target, false) end
				dismiss(i)
			elseif squad.won and squad.kind == "police" and squad.car == nil and gone_from_view(squad) then
				log("police took them away, knelt " .. tostring(squad.knelt))
				dismiss(i, true)
			elseif squad.won and (squad.age > squad.leave or (squad.running and patrol.all_away(squad, team))) then
				dismiss(i)
			elseif squad.kind == "driveby" and not squad.won and (gone or squad.age > 200) and squad.car ~= nil
				and squad.car.stage == "pass" then
				-- Nobody there any more: they simply drive on.
				squad.won, squad.told, squad.leave = true, true, squad.age + 300
				toast("They got away", true)
				log("drive-by called off: " .. (gone and "nobody there" or "too late"))
				squad.car.path_out = true
				patrol.next(squad, "leave")
			elseif not squad.won and (gone or out or squad.age > ((squad.car ~= nil or squad.kind ~= "police") and 300 or 100)) then
				log(squad.kind .. " gave up after " .. math.floor(squad.age) .. " s, orders " .. squad.tries .. ", team " .. #team
					.. ", held " .. tostring(squad.held == true) .. ", fought " .. tostring(squad.fought == true))
				if not gone then toast("They got away", true) end
				if squad.kind == "police" then radio("lost") end
				dismiss(i)
			elseif gone and squad.kind == "police" and not squad.alone then
				dismiss(i)
			elseif squad.car ~= nil and squad.car.stage ~= "foot" then
				if patrol.step(squad, team) == "gone" then dismiss(i, true) end
			elseif #team > 0 then
				local armed = true
				for _, ped in ipairs(team) do
					if not arm(squad, ped) then armed = false end
				end
				if squad.kind == "police" then
					lead_police(squad, team)
					-- A few seconds on their knees, then off to the car.
					if squad.car ~= nil and squad.won and squad.cuff_done ~= nil and squad.age > squad.won_at + 6
						and squad.age > squad.cuff_done + 3 and not squad.fallen then
						patrol.next(squad, "load")
					end
				elseif armed or squad.fought or squad.won then
					lead_crew(squad, team) -- nobody runs in before the guns are out
				end
			end
		end
	end
end

---------------------------------------------------------------- at the wheel of a hacked car

-- A hacked car is driven, not pushed: whoever sits at the wheel gets the orders, so the engine pulls, the front
-- wheels turn and the brakes bite as they always do. A car with nobody in it gets a driver who cannot be seen, for
-- as long as it takes. wheel.jobs has what goes on per car, the latest one counts; wheel.ghosts the unseen drivers.

local function power(veh, times) return call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "h,f32->", veh, times) end

local function brake(ped, veh, ms) return call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, veh, 27, ms) end

-- Finds someone to drive, or puts someone there. Returns false when that is not possible.
wheel.take = function(veh, job)
	local ok, ped = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, -1, false)
	if not ok then return false end
	if exists(ped) then
		if is_dead(ped) or ped == player() then return false end
		if not is_sent(ped) then
			-- Someone another mod or a mission needs keeps what they are doing.
			local ok2, theirs = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped)
			if ok2 and theirs == true then return false end
			ignore_world(ped, true)
		end
		job.ped = ped
		return true
	end
	if cast == nil then return false end
	local x, y, z = coords(veh)
	if x == nil then return false end
	local h = heading_of(veh)
	cast.spawn_async(cast, {
		model = SQUADS.crew.models[1], x = x + math.sin(h) * 5, y = y - math.cos(h) * 5, z = z, heading = h, visible = false,
		block_non_temp_events = true, search_radius = 4, timeout_ms = 6000,
	}, function(ghost, why)
		if ghost == nil then
			job.failed = true
			log("no driver for the car: " .. tostring(why))
			return
		end
		call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ghost, false)
		local free = false
		if wheel.jobs[veh] == job and exists(veh) then
			local ok2, there = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, -1, false)
			free = ok2 and not exists(there)
		end
		if not free then
			job.failed = true
			remove_later(ghost)
			return
		end
		wheel.ghosts[ghost] = true
		call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ghost, veh, -1)
		job.ped = ghost
	end)
	return true
end

-- Hands the car back: an ordinary driver goes on with their day, an unseen one stops the car and is gone.
wheel.finish = function(veh, job)
	if wheel.jobs[veh] ~= job then return end
	wheel.jobs[veh] = nil
	if exists(veh) then power(veh, 1.0) end
	local ped = job.ped
	if ped == nil or not exists(ped) then return end
	if wheel.ghosts[ped] then
		wheel.settle(veh, ped)
	elseif not is_sent(ped) and not is_dead(ped) then
		ignore_world(ped, false)
		-- Back to the speed of the city first, then on with their day.
		local fast = exists(veh) and clamp((speed_of(veh) - 13) / 8, 0, 4) or 0
		if fast > 0.3 then brake(ped, veh, math.floor(fast * 1000)) else fast = 0 end
		effect(fast, nil, function()
			if wheel.jobs[veh] ~= nil or not exists(ped) or is_dead(ped) then return end
			clear_then(ped, function(p)
				if exists(veh) and wheel.jobs[veh] == nil and stalled[veh] == nil and in_car(p) then wheel.roam(veh, p) end
			end)
		end, true)
		effect(fast + 5, nil, function()
			if not exists(veh) or wheel.jobs[veh] ~= nil then return end
			local speed = speed_of(veh)
			if speed > 22 and exists(ped) and in_car(ped) then brake(ped, veh, 2500) end
			if wheel.told >= 6 then return end
			wheel.told = wheel.told + 1
			log("5 s after the hack the driver does " .. math.floor(speed * 3.6) .. " km/h by themselves")
		end)
	end
end

-- Brings a car to a stop that has no driver of its own, and sees to it that it stays there. ghost: the unseen driver, or nil.
-- A car whose driver was taken away has no brake on at all: it rolls on for ever, or swings back and forth in a dip of the road. So:
--   slow   the unseen driver brakes; if that does not bite, or nobody is in it, it is slowed down by hand, as hard as one would brake in the city;
--   out    once it has stood still for a while they get out, rather than vanish from the wheel, so that the game can leave it parked;
--   hold   it is kept from rolling, until it stays where it is with nobody touching it for two seconds. If it does not, on a slope, it is held for ten more,
--          and so on for as long as you are around.
wheel.settling = {}
wheel.settle = function(veh, ghost)
	local mine = { stage = "slow", t = 0, still = 0, again = 0, held = 0, since = 0, tight = 0 }
	local from, lx, ly, slow = exists(veh) and speed_of(veh) or 0, nil, nil, nil
	wheel.settling[veh] = mine
	local function free()
		if ghost ~= nil and wheel.ghosts[ghost] and (wheel.jobs[veh] == nil or not exists(veh)) then
			wheel.ghosts[ghost] = nil
			remove_later(ghost)
		end
	end
	local function over(how)
		if wheel.settling[veh] == mine then wheel.settling[veh] = nil end
		mine.stage = "over"
		free()
		if how == nil or wheel.told >= 6 then return end
		wheel.told = wheel.told + 1
		log("the car " .. how .. ", " .. math.floor(mine.t) .. " s after the hack, which left it at " .. math.floor(from * 3.6) .. " km/h; held " .. mine.held .. " times")
	end
	effect(3600, function(dt)
		if mine.stage == "over" then return end
		mine.t, mine.since, mine.again, mine.tight = mine.t + dt, mine.since + dt, mine.again - dt, mine.tight - dt
		-- The next hack has it now, or you do.
		if wheel.settling[veh] ~= mine or wheel.jobs[veh] ~= nil or not exists(veh) or veh == my_car() then return over(nil) end
		local x, y = coords(veh)
		local px, py = coords(player())
		if mine.stage == "hold" and px ~= nil and (x - px) * (x - px) + (y - py) * (y - py) > 200 * 200 then return over(nil) end
		local speed, taken = speed_of(veh), wheel.taken(veh, true) -- by anybody but the unseen one
		if taken and speed < 14 then return over(nil) end -- the rest is theirs
		-- Which way it rolls: 1 ahead, -1 back, 0 sideways or not at all.
		local dx, dy = direction(0, heading_of(veh))
		local along = lx ~= nil and ((x - lx) * dx + (y - ly) * dy) or 0
		local way = math.abs(along) > 0.6 * speed * dt and (along > 0 and 1 or -1) or 0
		lx, ly = x, y
		mine.still = speed < 0.3 and mine.still + dt or 0
		local ok, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", veh)
		if ok and grounded == false then
			slow = nil
			return
		end
		if mine.stage == "slow" then
			if ghost ~= nil and exists(ghost) and mine.again <= 0 then
				mine.again = 1
				brake(ghost, veh, 1500)
			end
			if mine.still > 0.8 then
				mine.stage, mine.since = ghost ~= nil and exists(ghost) and "out" or "hold", 0
				engine(veh, false)
				if mine.stage == "out" then call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ghost, false, false) end
				return
			end
		elseif mine.stage == "out" and mine.since > 0.6 then
			free()
			ghost, mine.stage, mine.since = nil, "hold", 0
		elseif mine.stage == "hold" and mine.tight > 0 and speed < 1.5 then
			-- Kept on its spot, not only stopped: between two ticks a slope would move it a little each time.
			if mine.x == nil or (x - mine.x) * (x - mine.x) + (y - mine.y) * (y - mine.y) > 1 then mine.x, mine.y = x, y end
			local off = (x - mine.x) * dx + (y - mine.y) * dy
			mine.since = 0
			if speed > 0.02 or math.abs(off) > 0.02 then roll(veh, clamp(-3 * off, -0.4, 0.4)) end
			return
		elseif mine.stage == "hold" and mine.since > 2 and speed < 0.15 then
			return over("stays where it is")
		end
		if speed < 0.02 or way == 0 then
			slow = speed
			return
		end
		local want = math.max(0, (slow or speed) - 6 * dt)
		-- While it still slows down by itself, brakes or the road do it. While it is held, two seconds are only looked at.
		if speed <= want or (mine.stage == "slow" and mine.t < (ghost ~= nil and 1 or 0.3)) or (mine.stage == "hold" and speed < 0.15) then
			slow = speed
			return
		end
		if mine.stage == "hold" then mine.held, mine.since, mine.tight = mine.held + 1, 0, 10 end
		slow = want < 0.3 and 0 or want
		roll(veh, way * slow)
	end, function()
		if mine.stage ~= "over" then over("still does " .. math.floor(speed_of(veh) * 3.6) .. " km/h") end
	end, true)
end

-- Whether to go ahead with something no other mod is seen to do. "?" is saved before the first time and becomes "ok" when all is
-- well after 8 s. Found again at the next start, it means the game went down over it, and it is never used again.
wheel.guarded = function(key, fine)
	if save[key] == "none" then return false end
	if save[key] == "" then
		save[key] = "?"
		write_save()
		effect(8, nil, function()
			if save[key] ~= "?" then return end
			save[key] = "ok"
			write_save()
			if fine ~= nil then log(fine) end
		end)
	end
	return true
end

-- Sends a driver on their way. The game's order for driving about is written down in VISE's notes, but no other mod
-- uses it, so it needs "Experimental" and is tried under guard.
wheel.roam = function(veh, ped)
	if not save.experimental or save.roam_state == "none" or save.roam_state == "?" then
		wander(ped)
		return
	end
	wheel.guarded("roam_state", "drivers can be sent on their way")
	if not call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,i32,b->", ped, veh, 13.0, 0x104083, false) then
		save.roam_state = "none"
		write_save()
	end
end

-- Sets off a car's alarm. No other mod does this.
wheel.alarm = function(veh)
	if not wheel.guarded("alarm_state") then return false end
	if not (call("VEHICLE::SET_VEHICLE_ALARM", "h,b->", veh, true) and call("VEHICLE::START_VEHICLE_ALARM", "h->", veh)) then
		save.alarm_state = "none"
		write_save()
		log("car alarms do not work here")
		return false
	end
	effect(1.5, nil, function()
		if not exists(veh) or (wheel.alarms or 0) >= 4 then return end
		wheel.alarms = (wheel.alarms or 0) + 1
		local ok, on = call("VEHICLE::IS_VEHICLE_ALARM_ACTIVATED", "h->b", veh)
		log("car alarm going: " .. tostring(ok and on))
	end)
	return true
end

-- Alarm and lights, and up to four people on foot nearby walk over to look before they go on with their day.
-- busy: who is on their way to another car already, when several go off at once.
-- Up to so many people nearby go over to something, film it or look on. busy: those who have something to do already. near: metres, pace: 1 walks, 2 runs.
wheel.crowd = function(thing, busy, most, near_by, pace)
	local came = {}
	for _, ped in ipairs(folk.list) do
		if #came >= most then break end
		if not (busy ~= nil and busy[ped]) and exists(ped) and not is_dead(ped) and not is_sent(ped) and distance(ped, thing) < 25
			and distance(ped, thing) > 3 then
			local ok, theirs = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped)
			if ok and theirs ~= true then
				table.insert(came, ped)
				if busy ~= nil then busy[ped] = true end
				go_to(ped, thing, near_by, pace)
				near.perform(ped, #came % 2 == 1 and { "stand_cellphone_camera", "stand_armscrossed" } or { "stand_armscrossed", "stand_cellphone_camera" }, 9, 7)
			end
		end
	end
	return came
end

wheel.distract = function(veh, busy)
	blink(veh, 20)
	wheel.alarm(veh)
	wheel.crowd(veh, busy, 4, 3.0, 1.0)
	return true
end

wheel.clean = function()
	for veh, job in pairs(wheel.jobs) do wheel.finish(veh, job) end
	for ped in pairs(wheel.ghosts) do remove_later(ped) end
	wheel.ghosts = {}
end

-- Starts a hack that drives. step(job, dt, speed) runs every frame with the wheels on the ground and someone at
-- the wheel. Returns nil when nobody can drive this car.
wheel.start = function(veh, seconds, step)
	local job, before = { t = 0, turn = 0, want = 0, top = 0 }, wheel.jobs[veh]
	wheel.jobs[veh] = job
	if not wheel.take(veh, job) then
		wheel.jobs[veh] = before
		return nil
	end
	engine(veh, true)
	effect(seconds, function(dt)
		if wheel.jobs[veh] ~= job then return end
		if job.failed or not exists(veh) then return wheel.finish(veh, job) end
		if job.ped == nil then return end -- still getting in
		if not exists(job.ped) or is_dead(job.ped) or not in_car(job.ped) then return wheel.finish(veh, job) end
		local ok, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", veh)
		if ok and grounded == false then return end
		step(job, dt, speed_of(veh))
	end, function() wheel.finish(veh, job) end, true)
	return job
end

-- Drive that way: angle is how far off straight ahead, positive to the left, reach how far ahead the spot is. From a
-- standstill an order is left alone for a while, as every new one makes the driver start over with getting going.
wheel.order = function(veh, job, speed, angle, reach, pace)
	if job.at ~= nil and S.clock - job.at < (speed < 1.5 and 2.5 or 0.2) then return end
	local x, y, z = coords(veh)
	if x == nil then return end
	job.at = S.clock
	local h = heading_of(veh) + angle
	call("TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT", "h,h,v3,f32,f32,u32,b->", job.ped, veh,
		x - math.sin(h) * reach, y + math.cos(h) * reach, z, pace, 2.0, 0, false)
end

-- Eases a car off that is still standing a second after the order: walking pace, the driver does the rest.
wheel.ease_off = function(veh, job, dt, speed)
	if speed > 1.5 then
		job.stood, job.eased = 0, 0
		return
	end
	job.stood = (job.stood or 0) + dt
	if job.stood > 1 and job.stood < 4 then
		job.eased = math.min(1.8, math.max(job.eased or 0, speed) + 2 * dt)
		roll(veh, job.eased)
	end
end

-- Whether the car has just run into something: far quicker to slow down than any brake.
wheel.crashed = function(job, dt, speed)
	job.top = math.max(speed, job.top - 14 * dt)
	return speed < job.top - 4
end

-- Whether it cannot get going: not faster than walking pace six seconds after somebody sat at the wheel. Something is in front of it.
wheel.stuck = function(job, dt, speed)
	job.age, job.best = (job.age or 0) + dt, math.max(job.best or 0, speed)
	return job.age > 6 and job.best < 3
end

-- Foot to the floor, straight on.
wheel.surge = function(veh)
	return wheel.start(veh, 12, function(job, dt, speed)
		if speed > 1.5 then job.t = job.t + dt end
		if job.t > 3.5 or wheel.crashed(job, dt, speed) or wheel.stuck(job, dt, speed) then return wheel.finish(veh, job) end
		power(veh, 2.2)
		wheel.ease_off(veh, job, dt, speed)
		wheel.order(veh, job, speed, 0, math.max(30, speed * 2.5), 42)
	end) ~= nil
end

-- Picks up speed, then the wheel is pulled round: side 1 to the left, -1 to the right.
wheel.swerve = function(veh, side)
	return wheel.start(veh, 12, function(job, dt, speed)
		if speed > 1.5 then job.t = job.t + dt end
		if job.t > 4.5 or wheel.crashed(job, dt, speed) or wheel.stuck(job, dt, speed) then return wheel.finish(veh, job) end
		wheel.ease_off(veh, job, dt, speed)
		if job.t < 0.9 or speed < 4 then
			power(veh, 1.6)
			job.from = heading_of(veh)
			wheel.order(veh, job, speed, 0, math.max(20, speed * 2), math.max(16, speed + 3))
			return
		end
		power(veh, 1.0)
		local turned = (heading_of(veh) - job.from + PI) % (2 * PI) - PI
		if turned * side > 1.3 then return wheel.finish(veh, job) end
		job.turn = clamp(job.turn + dt / 0.5, 0, 1) -- half a second to bring the wheel round
		wheel.order(veh, job, speed, side * 0.9 * job.turn, math.max(7, speed * 0.8), clamp(speed, 8, 16))
	end) ~= nil
end

-- You drive, over the camera: W pulls away, letting go rolls out, S brakes and then backs up, A and D steer.
wheel.remote = function(veh)
	return wheel.start(veh, 3600, function(job, dt, speed)
		if S.mode ~= "drive" or S.ride ~= veh then return wheel.finish(veh, job) end
		local push, steer = ctl.drive()
		job.turn = job.turn + (steer - job.turn) * clamp(dt * 6, 0, 1)
		if push < 0 then
			job.want, job.at = 0, nil
			if speed > 1.5 and (job.back or 0) == 0 then
				if job.braked == nil or S.clock - job.braked > 0.4 then
					job.braked = S.clock
					brake(job.ped, veh, 700)
				end
				return
			end
			-- The game has no proven order for backing up, so this is done by hand, at the pace of someone parking.
			job.back = math.min(4.5, (job.back or 0) + 3 * dt)
			roll(veh, -job.back)
			if math.abs(job.turn) > 0.05 then
				call("ENTITY::SET_ENTITY_HEADING", "h,f32->", veh, (heading_of(veh) - job.turn * job.back / 13 * dt) % (2 * PI))
			end
			return
		end
		job.back, job.braked = 0, nil
		if push > 0 then
			job.want = clamp(math.max(job.want, speed) + 14 * push * dt, 6, math.min(42, speed + 14))
			power(veh, 1.6)
			wheel.ease_off(veh, job, dt, speed)
		else
			job.want = math.max(0, math.min(job.want, speed) - 2 * dt)
			power(veh, 1.0)
			if job.want < 1.5 then
				if job.rest == nil or S.clock - job.rest > 1 then
					job.rest = S.clock
					brake(job.ped, veh, 1500)
				end
				job.at = nil
				return
			end
		end
		job.rest = nil
		wheel.order(veh, job, speed, job.turn * clamp(1 - speed / 45, 0.3, 0.9), math.max(7, speed * 0.8), job.want)
	end) ~= nil
end

-- Whether someone sits in a car, and whether they are at the wheel. One that rolls along by itself counts as taken too, in
-- case the game does not say who drives it.
-- sitting: only whether somebody sits in it.
wheel.taken = function(veh, sitting)
	if not exists(veh) then return false, false end
	for seat = -1, 2 do
		local ok, ped = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, seat, false)
		if ok and exists(ped) and ped ~= player() and not wheel.ghosts[ped] and not is_dead(ped) then return true, seat == -1 end
	end
	return not sitting and wheel.jobs[veh] == nil and speed_of(veh) > 2, false
end

-- Whether a car is yours: you are in it or have driven it. Nothing in the game is known to say who owns one.
wheel.yours = function(veh)
	if S.mine[veh] or veh == my_car() then return true end
	local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
	return ok and last == veh
end

-- Called now and then with the car you are in. It starts for you, also when a hack has switched it off.
wheel.keep = function(veh)
	if stalled[veh] ~= nil then engine(veh, true) end
	if S.mine[veh] then return end
	for old in pairs(S.mine) do
		if not exists(old) then S.mine[old] = nil end
	end
	S.mine[veh] = true
end

near.dead = is_dead

-- Whether someone can be told what to do: on their feet, and nobody else has a use for them.
near.free = function(ped)
	if not exists(ped) or is_dead(ped) or is_floored(ped) or in_car(ped) or is_sent(ped) then return false end
	local ok, theirs = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped)
	return ok and theirs ~= true
end

near.health = function(ped)
	local ok, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
	return ok and type(health) == "number" and health or nil
end

near.flee = function(ped)
	local me = player()
	return me ~= nil and call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", ped, me, 0, "0x0000000000000000")
end

-- Who is around you or, without scanner and app, the Kite.
near.folk = function(most)
	local x, y, z = coords(player())
	if not S.scanning and not S.deck and kite.state ~= nil then x, y = kite.x, kite.y end
	return z ~= nil and area_people(x, y, z, most) or nil
end
near.kit = { S = S, call = call, exists = exists, coords = coords, folk = near.folk, free = near.free, deaf = ignore_world, redo = clear_then, lying = patrol.lying, log = log }

-- They notice the world again. scared: and run.
near.release = function(ped, scared)
	if S.acting[ped] == nil then return end
	S.acting[ped] = nil
	if not exists(ped) or is_dead(ped) then return end
	ignore_world(ped, false)
	if scared then near.flee(ped) end
end

-- Nobody stays on their phone next to a shot or a blast.
near.startle = function(x, y, z)
	for ped in pairs(S.acting) do
		local px, py, pz = coords(ped)
		if px ~= nil and (px - x) * (px - x) + (py - y) * (py - y) + (pz - z) * (pz - z) < 40 * 40 then near.release(ped, true) end
	end
end

near.listen = function()
	local me = nil
	for _ in pairs(S.acting) do
		me = player()
		break
	end
	if me == nil then return end
	local ok, shot = call("PED::IS_PED_SHOOTING", "h->b", me)
	if not ok or shot ~= true then return end
	local x, y, z = coords(me)
	if x ~= nil then near.startle(x, y, z) end
end

-- Someone acts something out, one of the game's scenarios after the other, then goes on with their day. It starts after
-- "first" seconds and each part takes "each". The latest one counts, and whoever runs off meanwhile is left alone.
-- All that time they take no notice of anything, unless they are hurt or it bangs.
near.perform = function(ped, acts, first, each)
	local t, at, mine, look, health = 0, 0, {}, math.random() * 0.5, near.health(ped)
	S.acting[ped] = mine
	ignore_world(ped, true) -- you included
	effect(first + each * #acts, function(dt)
		if S.acting[ped] ~= mine then return end
		t, look = t + dt, look + dt
		if look > 0.5 then
			look = 0
			if not near.free(ped) then return near.release(ped) end
			local left = near.health(ped)
			if left ~= nil and health ~= nil and left < health then return near.release(ped, true) end
		end
		local now = math.floor((t - first) / each) + 1
		if now <= at or now > #acts then return end
		at = now
		if not near.free(ped) or (now > 1 and speed_of(ped) > 1) then return near.release(ped) end
		call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, vise.joaat(acts[now]),
			math.floor(each * 1000) + 1000, true, 0, heading_of(ped), false)
		if now < 2 or (near.told or 0) >= 3 then return end
		near.told = (near.told or 0) + 1
		effect(3, nil, function()
			if S.acting[ped] == mine and exists(ped) then
				log("distracted: " .. acts[now] .. ", after 3 s they move at " .. math.floor(speed_of(ped) * 10) / 10 .. " m/s")
			end
		end)
	end, function()
		if S.acting[ped] ~= mine then return end
		near.release(ped)
		if near.free(ped) then wander(ped) end
	end, true)
end

end -- of the part about sending people

-- exp = true: call signature read from the public native list but not proven in a working script.
-- These stay hidden until "Experimental" is switched on in SETTINGS.
-- only: when a hack is offered. Unlock comes last, so that the others keep their numbers when it is not.
local CAR = {
	{ id = "stall", name = "Stall", cost = 1, run = function(t)
		stall(t.ent)
		return true
	end },
	{ id = "surge", name = "Accelerate", cost = 1, run = function(t)
		-- Held to a side, it goes that way.
		local held = axis(KEY.right, KEY.left, "LX", true)
		if held > 0.3 or held < -0.3 then
			return swerve(t.ent)
		end
		return wheel.surge(t.ent) or drive_on(t.ent, 3.2, 8.5)
	end },
	{ id = "flash", name = "Distraction", cost = 1, run = function(t) return wheel.distract(t.ent) end },
	{ id = "drive", name = "Take the wheel", cost = 3, run = function(t)
		-- Along for the ride until you touch the controls (run_camera).
		if not ride_on("drive", t.ent) then return false end
		S.riding = true
		return true
	end },
	{ id = "overload", name = "Overload", cost = 4, trace = 25, run = function(t)
		if not exists(t.ent) then return false end
		blink(t.ent, 2)
		effect(2, nil, function()
			local bx, by, bz
			if exists(t.ent) then bx, by, bz = coords(t.ent) end
			if bx ~= nil then blast(bx, by, bz, 1.0) end
		end)
		return true
	end },
	{ id = "open", name = "Unlock & wipe tracker", cost = 1, run = function(t)
		engine(t.ent, true)
		local open, tracker = open_up(t.ent)
		toast(tracker and "Unlocked, tracker wiped" or "Unlocked, it had no tracker")
		return open
	end, only = function(t) return not (S.opened[t.ent] or wheel.yours(t.ent) or wheel.taken(t.ent)) end },
}

-- Their balances run down, then the whole sum arrives in yours. list: their profiles.
near.siphon = function(list)
	if buckme(0) == nil then
		toast("You have no BuckMe account yet", true)
		return false
	end
	local total, passed, had = 0, 0, {}
	for i, info in ipairs(list) do
		had[i] = info.bank
		total = total + info.bank
		info.drain = true
	end
	effect(1.6, function(dt)
		passed = passed + dt
		for i, info in ipairs(list) do info.bank = math.floor(had[i] * clamp(1 - passed / 1.6, 0, 1)) end
	end, function()
		local paid = pay(total)
		for i, info in ipairs(list) do
			info.drain = false
			info.bank = paid and 0 or had[i]
		end
		if paid then
			toast("+" .. dollars(paid) .. " in BuckMe from " .. (#list == 1 and list[1].name or tostring(#list) .. " people"))
		else
			toast("BuckMe did not take it", true)
		end
	end, true)
	return true
end

-- Their phone acts up. The names are scenarios of the game, from the list in VISE's menu; what makes a suspect kneel is one too.
near.DISTRACT = 20 -- seconds
near.MOODS = {
	{ "stand_cellphone", "stand_stressed", "stand_cellphone" }, -- bad news
	{ "stand_cellphone", "stand_cellphone_camera", "stand_cellphone_camera_overhead" }, -- something to film
	{ "stand_cellphone", "stand_checkmap", "stand_stressed" }, -- no signal, and lost
	{ "stand_cellphone", "stand_cheer", "stand_dance_hiphop_cringe_med" }, -- they have won something
	{ "stand_cellphone", "stand_tweak", "stand_cellphone" }, -- it will not stop
}

-- First they stop and fuss with it. Again while they do, and they have had enough.
near.bother = function(ped)
	local before = S.bothered[ped]
	if before == nil or S.clock - before > near.DISTRACT + 5 then
		S.bothered[ped] = S.clock
		if not near.free(ped) then return call("TASK::TASK_STAND_STILL", "h,i32->", ped, 7000) end
		near.perform(ped, near.MOODS[math.random(1, #near.MOODS)], 0.7 + math.random() * 1.1, near.DISTRACT / 3)
		-- They drop everything, also what they were doing about you.
		clear_then(ped, function(p) call("TASK::TASK_STAND_STILL", "h,i32->", p, near.DISTRACT * 1000) end)
		return true
	end
	S.bothered[ped] = nil
	near.release(ped)
	return near.flee(ped)
end

local DRIVE_BY_CHANCE = 0.5 -- how often a hit is a drive-by; otherwise they come on foot

local PERSON = {
	{ id = "siphon", name = "Siphon", cost = 1, run = function(t)
		local info = t.info
		if info.drain then return false end
		if info.bank <= 0 then
			toast("Their account is empty", true)
			return false
		end
		return near.siphon({ info })
	end },
	{ id = "still", name = "Distract", cost = 1, run = function(t) return near.bother(t.ent) end },
	{ id = "police", name = "Call the police", cost = 3, trace = 5, run = function(t) return send_squad("police", t.ent) end },
	{ id = "crew", name = "Order a hit", cost = 4, trace = 25, run = function(t)
		return send_squad(math.random() < DRIVE_BY_CHANCE and "driveby" or "crew", t.ent)
	end },
	{ id = "watch", name = "Phone view", cost = 1, only = function(t) return t.info.duty ~= nil end,
		run = function(t) return ride_on("watch", t.ent) end },
	{ id = "hands", name = "Hands up", cost = 2, exp = true, run = function(t)
		local me = player()
		if me == nil then return false end
		return call("TASK::TASK_HANDS_UP", "h,i32,h,i32,i32->", t.ent, 6000, me, -1, 0)
	end },
}

ctl.ABOUT = {
	open = "Opens it, starts it, takes the tracker out", stall = "Switches the engine off for good",
	surge = "Floors it. Hold left or right to swerve", flash = "Sets off the alarm, people come to look", drive = "Ride along, steer to take over",
	overload = "Blows up after 2 seconds", siphon = "Their bank account into your BuckMe",
	watch = "See what they see", police = "Officers come and arrest them", crew = "Hitmen come for them",
	still = "Their phone acts up, 20 s. Again: they run", hands = "They put their hands up",
}

near.HACKABLE = { car = CAR, person = PERSON, camera = Cams.hacks, panel = Cams.panel_hacks }

-- Keeps the list of cameras around you up to date, for as long as somebody wants to know.
near.cams = function()
	if not can_see then return end
	local x, y, z = coords(player())
	if x ~= nil then
		Cams.sweep(x, y, z)
		Cams.recall(x, y)
	end
	Cams.look(eye())
end

-- From the app: the nearest camera, or the nearest car if there is none.
near.CAMERAS = { name = "Cameras", cost = 1, trace = 3 }
near.first_cam = function()
	if S.clock >= (near.cam_at or 0) then near.cam_at, near.cam_n, near.cam_first = S.clock + 0.3, near.find_cam() end
	return near.cam_n, near.cam_first
end
near.find_cam = function()
	local x, y, z = coords(player())
	if x == nil then return 0, nil end
	local n, best = Cams.around(x, y, RADIUS)
	if best ~= nil then return n, best end
	local least = RADIUS
	for _, veh in ipairs(area_cars(x, y, z) or {}) do
		local cx, cy = coords(veh)
		local d = cx ~= nil and math.sqrt((cx - x) * (cx - x) + (cy - y) * (cy - y)) or least
		if d < least and veh ~= my_car() then best, least = { ent = veh, car = true }, d end
	end
	return 0, best
end

local function usable(list, t)
	local out = {}
	for _, h in ipairs(list) do
		if (save.experimental or not h.exp) and (h.only == nil or h.only(t)) and #out < 9 then table.insert(out, h) end
	end
	return out
end

-- price: what it costs this time, if that is not what it says.
local function spend(h, price)
	price = price or h.cost
	if S.charge < price then
		toast("Not enough charge", true)
		return false
	end
	S.charge = S.charge - price
	return true
end

-- However it is used, every hack needs a moment before it can be used again: 3 seconds, or as long as its own "cool" says.
local cool = { LEAST = 3 }
cool.left = function(h) return math.max(0, math.ceil((S.cool[h.id or h.name] or 0) - S.clock)) end
cool.share = function(h) return clamp(((S.cool[h.id or h.name] or 0) - S.clock) / math.max(cool.LEAST, h.cool or 0), 0, 1) end
cool.start = function(h) S.cool[h.id or h.name] = S.clock + math.max(cool.LEAST, h.cool or 0) end
cool.busy = function(h)
	if cool.left(h) == 0 then return false end
	toast(h.name .. ": ready in " .. cool.left(h) .. " s", true)
	return true
end

local function hack_target(t, h)
	if not exists(t.ent) then
		toast("Signal lost", true)
		return
	end
	if cool.busy(h) then return end
	if S.charge < h.cost then
		toast("Not enough charge", true)
		return
	end
	if h.run(t) then
		cool.start(h)
		spend(h)
		add_trace(h.trace or 7)
	end
end

---------------------------------------------------------------- the app: everything around you

-- The app itself: its pages, buttons and looks.
local can_app, App = pcall(require, "patchbay_app")
if can_app and App.version ~= 1 then can_app, App = false, "lib/patchbay_app.luau is another version" end
if not can_app then
	log("no app: " .. tostring(App))
	App = { make = function() end, fired = function() end, say = function() end, WAVE = 60 }
end

-- The NEARBY page works on all that is within near.reach of you, whichever way you look; while you fly the Kite, of the
-- Kite, and of the camera while you look through one. A small circle costs less. near.cars and near.people: what is there, nearest first; near.lists: what each hack would take.
near.REACHES, near.reach = { 15, 25, 40, RADIUS }, RADIUS
near.price = function(h) return math.max(1, math.ceil(h.cost * near.reach / RADIUS)) end
near.look = function()
	near.at = S.clock
	local me = player()
	if me == nil then return end
	local x, y, z = coords(me)
	if x == nil then return end
	if S.mode == "kite" or S.mode == "cctv" then x, y = S.cx, S.cy end
	local reach, cars, people, seen = RADIUS, {}, {}, {}
	local function off(ent)
		local ex, ey = coords(ent)
		if ex == nil then return reach + 1, 0, 0 end
		return math.sqrt((ex - x) * (ex - x) + (ey - y) * (ey - y)), ex - x, ey - y
	end
	for _, squad in ipairs(S.squads) do -- those you sent for keep their car
		if squad.car ~= nil and squad.car.ent ~= nil then seen[squad.car.ent] = true end
	end
	local function add(veh)
		if veh == nil or seen[veh] then return end
		seen[veh] = true
		local dist, dx, dy = off(veh)
		if dist > reach or wheel.yours(veh) then return end
		local taken, driven = wheel.taken(veh)
		table.insert(cars, { ent = veh, dist = dist, dx = dx, dy = dy, taken = taken, driven = driven })
	end
	local listed = area_cars(x, y, z)
	for _, veh in ipairs(listed or {}) do add(veh) end
	if listed == nil then
		-- Without the list: what the scanner has seen, and drivers where the person lookup finds them.
		for veh in pairs(S.cars) do add(veh) end
		if seats.found ~= nil then
			for i = 0, 6 do
				local r = i == 0 and 0 or reach * 0.6
				add(driven_car(x + math.cos(i * PI / 3) * r, y + math.sin(i * PI / 3) * r, z, reach * 0.5))
			end
		end
	end
	for _, ped in ipairs(area_people(x, y, z) or {}) do
		local dist, dx, dy = off(ped)
		if dist <= reach and not near.dead(ped) and not is_sent(ped) then
			table.insert(people, { ent = ped, dist = dist, dx = dx, dy = dy, info = near.who(ped) })
		end
	end
	local function closer(a, b) return a.dist < b.dist end
	table.sort(cars, closer)
	table.sort(people, closer)
	near.cars, near.people = cars, people
	for i, h in ipairs(near.HACKS) do
		local list = {}
		for _, it in ipairs(h.people and people or cars) do
			if #list < h.most and it.dist <= near.reach and (h.fits == nil or h.fits(it)) then table.insert(list, it) end
		end
		near.lists[i] = list
	end
end

-- How many of something, in words.
near.count = function(n, one, many)
	if n == 1 then return "1 " .. one end
	return tostring(n) .. " " .. many
end

-- Does something to every one of a list, and says how many it worked on. The nearest is taken at once, which shows whether it works
-- at all, the others as the wave gets to them: a second for the furthest. By then they may be gone, or somebody may have got in or out.
near.each = function(list, fn, one, many, what)
	local done, last = 0, 0
	local function tell()
		local line = near.count(done, one, many) .. " " .. what
		toast(line)
		App.say(line)
	end
	for _, it in ipairs(list) do
		if done == 0 then
			if fn(it) then done = 1 end
		else
			last = it.dist / App.WAVE
			effect(last, nil, function()
				if not exists(it.ent) then return end
				if it.info == nil then
					local taken, driven = wheel.taken(it.ent)
					if taken ~= it.taken or driven ~= it.driven or it.ent == my_car() then return end
				elseif near.dead(it.ent) then
					return
				end
				if fn(it) then done = done + 1 end
			end)
		end
	end
	if done == 0 then
		toast("That did not work", true)
		return false
	end
	if last == 0 then tell() else effect(last + 0.1, nil, tell) end
	return true
end

-- fits: which of the cars or people a hack is for; not those it is still at work on, so that pressing twice costs nothing. most: how many at once.
near.HACKS = {
	{ name = "Stall traffic", icon = "stall", cost = 3, most = 20, none = "No cars to stall", fits = function(it) return it.taken and stalled[it.ent] == nil end,
		text = function(n) return near.count(n, "car loses", "cars lose") .. " power for 20 s" end,
		run = function(list)
			return near.each(list, function(it)
				stall(it.ent, 20)
				return true
			end, "car", "cars", "stalled")
		end },
	{ name = "Accelerate traffic", icon = "gas", cost = 4, trace = 25, most = 12, none = "No drivers to speed up", fits = function(it) return it.driven and wheel.jobs[it.ent] == nil end,
		text = function(n) return near.count(n, "driver floors", "drivers floor") .. " it" end,
		run = function(list) return near.each(list, function(it) return wheel.surge(it.ent) end, "driver", "drivers", "on the gas") end },
	{ name = "Set off car alarms", icon = "alarm", cost = 2, most = 12, none = "No alarms to set off", fits = function(it) return S.clock - (near.rang[it.ent] or -99) > 10 end,
		text = function(n) return near.count(n, "alarm goes", "alarms go") .. " off, people come to look" end,
		run = function(list)
			local busy = {}
			for veh, at in pairs(near.rang) do
				if S.clock - at > 10 then near.rang[veh] = nil end
			end
			return near.each(list, function(it)
				near.rang[it.ent] = S.clock
				return wheel.distract(it.ent, busy)
			end, "alarm", "alarms", "set off")
		end },
	{ name = "Unlock parked cars", icon = "unlock", cost = 2, most = 20, none = "No locked cars", fits = function(it) return not it.taken and not S.opened[it.ent] end,
		text = function(n) return near.count(n, "parked car opens", "parked cars open") .. ", trackers wiped" end,
		run = function(list) return near.each(list, function(it) return open_up(it.ent) end, "car", "cars", "unlocked") end },
	{ name = "Siphon everyone", icon = "siphon", cost = 4, cool = 45, trace = 20, most = 30, people = true, none = "Nobody with money",
		fits = function(it) return it.info.bank > 0 and not it.info.drain end,
		text = function(n, list)
			local sum = 0
			for _, it in ipairs(list) do sum = sum + it.info.bank end
			return dollars(sum) .. " from " .. near.count(n, "person", "people") .. " into your BuckMe"
		end,
		run = function(list)
			local infos = {}
			for i, it in ipairs(list) do infos[i] = it.info end
			return near.siphon(infos)
		end },
	{ name = "Distract everyone", icon = "distract", cost = 2, most = 30, people = true, none = "Nobody to distract",
		fits = function(it) -- people a mission needs are left alone
			local ok, theirs = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", it.ent)
			return ok and theirs ~= true
		end,
		text = function(n) return near.count(n, "phone acts", "phones act") .. " up for 20 s. Again: they run" end,
		run = function(list) return near.each(list, function(it) return near.bother(it.ent) end, "person", "people", "distracted") end },
}

near.nothing = function(h) return h.none .. " within " .. tostring(near.reach) .. " m" end

near.stars = function()
	local me = player()
	if me == nil then return 0 end
	local ok, stars = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
	return ok and type(stars) == "number" and stars or 0
end

local function end_jam()
	if S.jammed ~= nil then
		if exists(S.jammed) then call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", S.jammed, false) end
		S.jammed = nil
	end
end

-- off: why it is of no use at this moment, or nil. state: how things stand, in a word, and as a bar from 0 to 1 if there is one.
local TOOLS = {
	{ name = "Lose the police", icon = "police", cost = 4, trace = 0, text = "clears your stars, police ignore you for 20 s", state = function()
		local stars = near.stars()
		return stars > 0 and string.rep("*", stars) or S.jammed ~= nil and "HIDDEN" or "CLEAR"
	end, lock = function()
		-- The more stars, the harder.
		local stars = near.stars()
		return stars >= 4 and 3 or stars == 3 and 2 or 1
	end, run = function()
		local me = player()
		if me == nil or not call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me) then return false end
		S.trace = 0
		if S.jammed == nil and call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, true) then
			S.jammed = me
			effect(20, nil, end_jam)
		end
		return true
	end },
	{ name = "Blackout", icon = "dark", cost = 3, state = function()
		if S.dark == nil then return "LIGHTS ON" end
		return "DARK", (S.dark - S.clock) / 120
	end, lock = function() return math.random(1, 2) end, text = "far city lights off for 2 minutes, with lightning",
		off = function() return S.dark ~= nil and "Dark for another " .. math.ceil(S.dark - S.clock) .. " s" or nil end, run = function()
		if not call("GRAPHICS::DISABLE_LODLIGHTS", "b->", true) then return false end
		S.dark = S.clock + 120
		effect(120, nil, function()
			call("GRAPHICS::DISABLE_LODLIGHTS", "b->", false)
			S.dark = nil
		end)
		for i = 0, 4 do
			effect(0.1 + i * 0.35, nil, function() call("MISC::FORCE_LIGHTNING_FLASH", "->") end)
		end
		return true
	end },
	{ name = "Recharge", icon = "power", cost = 0, trace = 0, verb = "BUY", state = function() return "$150", S.charge / CHARGE end, text = "full charge for $150 from BuckMe",
		off = function() return S.charge > CHARGE - 0.5 and "Already full" or nil end, run = function()
		if (buckme(0) or 0) < 150 or buckme(-150) == nil then
			toast("You need $150 in BuckMe", true)
			return false
		end
		S.charge = CHARGE
		return true
	end },
}

local close_deck, toggle_kite -- set further down

local claim -- set further down

-- The app stays open, for the next one. at: the place of a NEARBY hack in its list. It is told what to work on, everyone
-- still there at this moment.
local function run_deck_hack(h, at)
	local why = h.off ~= nil and h.off() or nil
	if why ~= nil then
		toast(why, true)
		return
	end
	if cool.busy(h) then return end
	if at ~= nil then
		near.look()
		if #near.lists[at] == 0 then
			toast(near.nothing(h), true)
			return
		end
	end
	local price = at ~= nil and near.price(h) or h.cost
	if S.charge < price then
		toast("Not enough charge", true)
		return
	end
	-- free: the lock was opened fast.
	local function go(free)
		local list = at ~= nil and near.lists[at] or nil
		if h.run(list) then
			cool.start(h)
			App.fired(list, at ~= nil and near.reach or 0)
			if free then toast("Fast work: no charge used") else spend(h, price) end
			if not free then add_trace(h.trace or 12) end
		end
	end
	if h.lock == nil then
		go(false)
		if at ~= nil then near.look() end -- the line shows at once what is left
		return
	end
	-- The lock takes the app's place for as long as it is open.
	local on_phone, row = S.from_phone, S.row
	close_deck()
	lock.open(h.name, h.lock(), go)
	S.puzzle.phone, S.puzzle.back, S.puzzle.on_lost = on_phone, row, function() cool.start(h) end
	claim(on_phone)
end

local tip -- set further down

local function phone_api()
	if type(vise.gameui) ~= "table" or type(vise.gameui.phone) ~= "table" then return nil end
	return vise.gameui.phone
end

local tile = { row = 0, key = nil, id = nil, wait = 0, why = "" }

local function phone_open()
	local api = phone_api()
	if api == nil then return false end
	local ok, open = pcall(api.is_open)
	return ok and open == true
end

-- Picked in the pause menu: that is closed, as VISE does it, and the page for keys and buttons comes up by itself. Runs again as soon as scripts do.
ctl.open_door = function()
	Keys.door = nil
	if S.puzzle ~= nil then return end
	if wheel.guarded("close_state", "the pause menu can be closed") then call("UIAPPS::_CLOSE_ALL_UIAPPS", "->b") end
	if S.deck then ctl.close_app() end
	ctl.open_app(false)
	Keys.open(true)
	ctl.note("keys and buttons opened from the pause menu")
end

-- Tells VISE that something is shown over the phone's home screen, so other apps keep off it.
claim = function(on)
	local api = phone_api()
	if api == nil or on == (S.claimed ~= nil) then return end
	if on then
		S.claimed, tile.at = tile.id or 0, nil
		pcall(api.overlay_set, tile.id, true, "Patchbay")
	else
		pcall(api.overlay_set, tile.id, false)
		S.claimed = nil
	end
end

-- The home screen forgets the claim whenever it builds itself anew, and would then turn its pages under the app: it is claimed
-- again, unless another app has it. Says in vise.log when the home screen moved all the same.
tile.hold = function()
	local api = phone_api()
	if S.claimed == nil or api == nil or type(api.screen_state) ~= "function" then return end
	local ok, state = pcall(api.screen_state)
	if not ok or type(state) ~= "table" or not state.home_active then return end
	if not state.native_overlay_busy then pcall(api.overlay_set, tile.id, true, "Patchbay") end
	local at = state.focused_tile_id
	if tile.at ~= nil and at ~= tile.at then
		tile.moved = (tile.moved or 0) + 1
		if tile.moved <= 3 then log("the phone's home screen moved under the app") end
	end
	tile.at = at
end

local function open_deck(from_phone)
	if not can_app then
		toast("No app: copy the whole lib folder", true)
		return
	end
	S.deck, S.row, S.from_phone, S.deck_at, S.by_pad = true, 1, from_phone, S.clock, ctl.pad
	S.more, ctl.scan = false, false
	near.look()
	claim(from_phone)
	ctl.note(from_phone and "app opened on the phone" or "app opened on the screen")
end

close_deck = function()
	if S.deck then ctl.note("app closed") end
	claim(false)
	S.deck, S.from_phone, ctl.after, Keys.page = false, false, 0.3, nil
end

ctl.open_app, ctl.close_app, ctl.sound = open_deck, close_deck, lock.sound
local function pressed(key, button) return ctl.key(key) or ctl.again(button) end

---------------------------------------------------------------- the tile on the phone

local ICON = 64

-- The icon: a prompt, >_ in green on black.
local function icon_colour(x, y)
	local dx, dy = math.abs(x - 31.5), math.abs(y - 31.5)
	if dx * dx + dy * dy > 31 * 31 then return 0 end -- round, like the game's own icons
	local off = math.abs(y - 30)
	if off <= 13 and math.abs(x - (31 - off)) < 3.6 then return 0xFF64D63A end
	if y >= 41 and y <= 45 and x >= 35 and x <= 49 then return 0xFF64D63A end
	if y % 4 == 0 then return 0xFF0E1C08 end -- lines of the tube
	return 0xFF081204
end

local function phone_lost(why)
	if why ~= tile.why then log("phone tile: " .. why) end
	tile.why = why
end

local function run_tile(dt)
	local api = phone_api()
	if api == nil or S.clock < 2 then return end
	if tile.row < ICON then
		-- A few rows a tick, to stay well inside VISE's time limit for scripts.
		if tile.pixels == nil then tile.pixels = buffer.create(ICON * ICON * 4) end
		for y = tile.row, tile.row + 7 do
			for x = 0, ICON - 1 do buffer.writeu32(tile.pixels, (y * ICON + x) * 4, icon_colour(x, y)) end
		end
		tile.row = tile.row + 8
		return
	end
	if tile.id ~= nil then
		local ok, opened, why = pcall(api.app_poll, tile.id)
		if ok and opened == tile.id and not S.deck and S.puzzle == nil then
			open_deck(true)
		elseif ok and why == "not_found" then
			tile.id = nil
		end
		return
	end
	tile.wait = tile.wait - dt
	if tile.wait > 0 then return end
	tile.wait = 5
	if phone_open() then tile.wait = 1 end
	if tile.key == nil then
		local ok, key, why = pcall(vise.gameui.picture_rgba, "patchbay_tile", ICON, ICON, tile.pixels)
		if not ok or type(key) ~= "string" then
			phone_lost("no icon: " .. tostring(why or key))
			return
		end
		tile.key = key
	end
	local ok, id, why = pcall(api.app_add, "patchbay", "Patchbay", tile.key)
	if ok and type(id) == "number" then
		tile.id = id
		log("phone tile added")
	else
		phone_lost("waiting for the phone (" .. tostring(why or id) .. ")")
	end
end

---------------------------------------------------------------- scanner

-- Who people are, and which models are police and guards.
local can_name, People = pcall(require, "patchbay_people")
if not can_name then
	log("nobody has a name: " .. tostring(People))
	People = { duties = function() return {} end, invent = function() return { name = "Unknown", work = "No record", quirk = "", bank = 200 } end }
end
near.calm = People.calm

local function profile(ent)
	local known = S.profiles[ent]
	if known ~= nil then return known end
	known = People.invent(ent)
	near.duties = near.duties or People.duties()
	local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
	known.duty = ok and near.duties[model] or nil
	if known.duty ~= nil then known.work = known.duty end
	if S.profile_count >= 200 then
		S.profiles, S.profile_count, S.bothered = {}, 0, {}
	end
	S.profiles[ent] = known
	S.profile_count = S.profile_count + 1
	return known
end

near.who = profile

-- Fills S.cars. Where the area list does not work, only cars with a driver can be found, through the
-- person lookup, and the last car you drove.
local function find_cars(x, y, yaw, ground)
	local listed = area_cars(x, y, ground)
	if listed ~= nil then
		S.cars = {}
		for _, veh in ipairs(listed) do S.cars[veh] = true end
		return
	end
	local reach = RANGE + 15
	for veh in pairs(S.cars) do
		local cx, cy = coords(veh)
		if cx == nil or (cx - x) * (cx - x) + (cy - y) * (cy - y) > reach * reach then S.cars[veh] = nil end
	end
	if save.cars and not area.off and area.empty < 4 then return end -- the area list is still being tried
	for _ = 1, 3 do
		S.spot = (S.spot or 0) % 21
		local side, ahead = (S.spot % 3 - 1) * 0.3, 6 + math.floor(S.spot / 3) * 6
		S.spot = S.spot + 1
		local veh = driven_car(x - math.sin(yaw + side) * ahead, y + math.cos(yaw + side) * ahead, ground, 9)
		if veh ~= nil then S.cars[veh] = true end
	end
end

local function find_targets()
	local x, y, z, pitch, yaw = eye()
	if x == nil or y == nil or z == nil then
		S.targets = {}
		return
	end
	local dx, dy, dz = direction(pitch, yaw)
	local range, me, mine = RANGE, player(), my_car()
	local found, seen = {}, {}

	local function add(ent, kind, cam)
		if ent == nil or seen[ent] or ent == me or ent == mine or ent == S.ride then return end
		seen[ent] = true
		local ex, ey, ez = coords(ent)
		if ex == nil then return end
		if cam ~= nil then ez = cam.mid or cam.z end -- at the top of its pole, or in its middle
		local ox, oy, oz = ex - x, ey - y, ez - z
		local dist = math.sqrt(ox * ox + oy * oy + oz * oz)
		if dist < 0.5 or dist > range + 8 then return end
		local facing = (ox * dx + oy * dy + oz * dz) / dist
		if facing < 0.8 then return end
		local t = { ent = ent, kind = kind, dist = dist, score = facing - dist / 2000, cam = cam }
		if cam ~= nil and S.clock - (cam.seen or -9) < 3 then t.score = t.score + 0.02 end -- not hidden, as a car behind the wall is
		if kind == "person" then t.info = profile(ent) end
		table.insert(found, t)
	end

	local people = nil
	if me ~= nil then
		local _, _, ground = coords(me)
		if ground ~= nil then people = area_people(x, y, ground) end
	end
	if people ~= nil then
		for _, ped in ipairs(people) do
			if not is_sent(ped) then add(ped, "person") end
		end
	else
		for i = 1, 6 do
			local d = 4 + (range - 4) * (i / 6) * (i / 6)
			local ped = closest_person(x + dx * d, y + dy * d, z + dz * d, 3 + d * 0.22)
			if ped ~= nil then
				local veh = car_of(ped)
				if veh ~= nil then add(veh, "car") elseif not is_sent(ped) then add(ped, "person") end
			end
		end
	end
	add(S.last_car, "car")
	if me ~= nil then
		local _, _, ground = coords(me)
		if ground ~= nil then find_cars(x, y, yaw, ground) end
	end
	for veh in pairs(S.cars) do add(veh, "car") end
	for _, c in pairs(Cams.all) do
		if S.mode ~= "cctv" or c ~= Cams.now then add(c.ent, "camera", c) end
	end
	for _, p in ipairs(S.mode ~= "kite" and Cams.things() or {}) do add(p.ent, "panel", p) end
	table.sort(found, function(a, b) return a.score > b.score end)
	S.targets = found
end

local function current_target()
	for _, t in ipairs(S.targets) do
		if t.ent == S.picked then return t end
	end
	return S.targets[1]
end

local function run_scan(dt)
	near.cams()
	S.scan_timer = S.scan_timer - dt
	if S.scan_timer <= 0 then
		S.scan_timer = 0.15
		find_targets()
	end
	if #S.targets == 0 then return end
	local step = 0
	if ctl.key(KEY.next_target) or pressed("RIGHT", "DPAD_RIGHT") then step = 1 end
	if pressed("LEFT", "DPAD_LEFT") then step = -1 end
	if step ~= 0 then
		local at = 1
		local now = current_target()
		for i, t in ipairs(S.targets) do
			if t == now then at = i end
		end
		S.picked = S.targets[(at - 1 + step) % #S.targets + 1].ent
	end
	local t = current_target()
	if t.kind ~= ctl.kind then ctl.kind, ctl.pick = t.kind, nil end
	local list = usable(near.HACKABLE[t.kind], t)
	-- The cursor stays on the hack, not on the line: not every car has the same list.
	ctl.row = 1
	for i, h in ipairs(list) do
		if h.id == ctl.pick then ctl.row = i end
	end
	local move = 0
	if pressed("UP", "DPAD_UP") then move = -1 end
	if pressed("DOWN", "DPAD_DOWN") then move = 1 end
	if move ~= 0 then
		ctl.row = (ctl.row - 1 + move) % #list + 1
		ctl.pick = list[ctl.row].id
	end
	local run = nil
	for i in ipairs(list) do
		if ctl.key(DIGITS[i]) then run = i end
	end
	if ctl.key(KEY.run) or ctl.hit("A") then run = ctl.row end
	if run ~= nil then
		ctl.row, ctl.pick = run, list[run].id
		hack_target(t, list[run])
		-- Looking or driving through the target needs the buttons for itself.
		if S.mode == "watch" or S.mode == "drive" or ctl.pick == "look" then ctl.scan, ctl.after = false, 0.3 end
	end
end

-- Opens and closes the scanner. Z: held, or tapped if the settings say so. Controller: always a press.
ctl.run_scanner = function()
	if ctl.scan and (ctl.hit("B") or S.deck or phone_open()) then
		ctl.scan, ctl.after = false, 0.3
		return
	end
	if ctl.scan and ctl.pad and ctl.hit("Y") then
		ctl.scan, ctl.after = false, 0.3
		toggle_kite()
		return
	end
	if ctl.scan and ctl.pad and ctl.hit("X") and kite.state == "hover" then return kite.jam() end
	if ctl.scan_pressed() or (save.tap_scan and ctl.key(KEY.scan)) then
		if phone_open() then
			-- With only the d-pad set as the button, that is the player leafing through the phone.
			if not S.deck and (ctl.now.LB or ctl.now.RB or ctl.now.LS) then toast("Put your phone away to scan", true) end
			return
		end
		ctl.scan, ctl.after = not ctl.scan, 0.3
		ctl.edge = {} -- the same press does not also pick something
	end
end

-- Keeps the game from acting on the buttons too, and for a moment after, until they are let go.
ctl.quiet = function(dt)
	ctl.after = math.max(0, ctl.after - dt)
	local held, phone = ctl.down("A") or ctl.down("B") or ctl.down("Y") or ctl.waiting(), phone_open()
	if phone then
		-- A press the app has used must not reach the home screen either when the app closes under it.
		for _, b in ipairs(ctl.BUTTONS) do held = held or ctl.now[b] end
		for _, key in ipairs(ctl.PHONE_KEYS) do held = held or vise.input.is_down(key) end
	end
	local busy = S.scanning and "scanner" or S.puzzle ~= nil and "lock" or S.mode or S.deck and "app"
	if busy then ctl.busy_at = S.clock else ctl.busy_for = S.clock end
	if ctl.after == 0 and held and ctl.calm and S.clock - ctl.busy_at < 3 then ctl.after = 0.05 end -- one that hangs does not count for ever
	ctl.calm = busy or ctl.after > 0
	if S.clock - ctl.busy_for > 60 and not ctl.long_told then
		ctl.long_told = true
		log("controls of the game held back for 60 s: " .. busy)
	end
	if ctl.calm then
		ctl.block(ctl.QUIET)
		if phone then ctl.block(ctl.PHONE) end
		if S.mode ~= nil or S.puzzle ~= nil or Keys.page ~= nil then ctl.block(ctl.STILL) end
	elseif ctl.waiting() then
		ctl.block({ 0x4CF871D0, 0x22E0F7E7, 0x9785CE13 }) -- LB + D-pad is ours: not the phone, not the radio
	end
end

---------------------------------------------------------------- the box around the target

local sizes = {} -- model -> half width, half length, bottom and top, in metres

local function car_size(veh)
	local size = { 1.0, 2.3, -0.5, 1.0 }
	local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
	if not ok or type(model) ~= "string" then return size end
	if sizes[model] ~= nil then return sizes[model] end
	local lo, hi = buffer.create(32), buffer.create(32)
	if call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi) then
		-- The three numbers sit 4 or 8 bytes apart depending on the build: use whichever makes a sane car.
		for _, step in ipairs({ 8, 4 }) do
			local w = math.max(-buffer.readf32(lo, 0), buffer.readf32(hi, 0))
			local l = math.max(-buffer.readf32(lo, step), buffer.readf32(hi, step))
			local bottom, top = buffer.readf32(lo, step * 2), buffer.readf32(hi, step * 2)
			if w > 0.2 and w < 20 and l > 0.4 and l < 60 and top - bottom > 0.4 and top - bottom < 30 then
				size = { w, l, bottom, top }
				break
			end
		end
	end
	sizes[model] = size
	return size
end

-- The Kite is really there. Best of all it is the model made for it (drone/README.md), if somebody has put that into the
-- game; or the game's own drone, if one of the likely names for it turns out to be right (kite.guess). If not it is put
-- together from props the way a hacker would: crossed drum sticks for a frame, some box of electronics as the hull with
-- a phone and a keypad on top, pill bottles as motor pods, a drinks can as the antenna, a walkie-talkie, a torch, marker
-- pens to stand on and CDs that spin. Props are made and found the way VISE's body_prop library does it.
kite.TOUGH = 9 -- metres a second it survives
kite.REST = 45 -- seconds until there is a new one
kite.HIT = 0x06CFD29C -- the game's picture "Equipment_DroneHit"

-- What it is made of and how things are turned: lib/patchbay_kite.luau.
do
	local ok, made = pcall(require, "patchbay_kite")
	if ok and made.version == 1 then
		for name, what in pairs(made) do kite[name] = what end
	else
		log("no Kite: lib/patchbay_kite.luau is missing or another version")
		kite.guessed, kite.ready, kite.lost = true, true, true
	end
end

-- Whether its own model is in the game. Asked once, at the latest when the first Kite is launched.
kite.has_own = function()
	if kite.mine == nil then
		local ok, there = call("STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(kite.OWN[1].from[1]))
		kite.mine = ok and there == true
		if kite.mine then log("the Kite's own model is in the game") end
	end
	return kite.mine
end

kite.dress = function()
	if not kite.mine or kite.undressed or S.clock < (kite.next_dress or 0) then return end
	-- Asked again every second also when all are there: a picture the game had anyway is not held, and it may drop it.
	kite.next_dress = S.clock + (kite.dressed and 1 or 0.25)
	kite.dress_from = kite.dress_from or S.clock
	if type(vise.gameui) ~= "table" or type(vise.gameui.texture_set) ~= "function" then
		kite.undressed = true
		log("the Kite's pictures cannot be asked for: this VISE has no call for it")
		return
	end
	local there, why = 0, nil
	for _, name in ipairs(kite.PICTURES) do
		local ok, loaded, reason = pcall(vise.gameui.texture_set, vise.mm3_64(name))
		if not ok then reason = loaded end
		if ok and loaded == true then there = there + 1 elseif not ok or loaded == nil then why = tostring(reason) end
	end
	if there == #kite.PICTURES then
		if not kite.dressed then log("the Kite's pictures: all " .. there .. " loaded after " .. math.floor((S.clock - kite.dress_from) * 10) / 10 .. " s") end
		kite.dressed = true
	elseif not kite.dressed and S.clock - kite.dress_from > 30 then
		-- Not there after half a minute: no use in asking for ever. It says once what is the matter.
		kite.undressed = true
		log("the Kite's pictures: " .. there .. " of " .. #kite.PICTURES .. " loaded, " .. (why or "the game is still loading the others"))
	end
end

kite.guess = function()
	if kite.guessed or S.clock < 6 then return end
	local all = #kite.FRONT * #kite.CORE * #kite.BACK
	if kite.guess_at == nil then
		kite.guess_at = -1
		if kite.has_own() then
			kite.guessed = true
			return
		end
		-- Asked through already, and no luck: not every time again.
		if save.drone_asked == all and save.drone_model == "" then
			kite.guessed = true
			return
		end
	end
	for _ = 1, 8 do
		local at = kite.guess_at
		kite.guess_at = at + 1
		local name = save.drone_model
		if at >= 0 then
			name = kite.FRONT[math.floor(at / #kite.BACK / #kite.CORE) + 1] .. kite.CORE[math.floor(at / #kite.BACK) % #kite.CORE + 1] .. kite.BACK[at % #kite.BACK + 1]
		end
		if name ~= "" then
			local model = vise.mm3_64(name)
			local ok, there = call("STREAMING::IS_MODEL_VALID", "u64->b", model)
			if ok and there == true then
				local ok2, drives = call("STREAMING::IS_MODEL_A_VEHICLE", "u64->b", model)
				log("the game knows a model " .. name .. (ok2 and drives == true and ", a vehicle" or ""))
				if not (ok2 and drives == true) then
					kite.guessed, kite.whole = true, { name = "drone", long = { 0.1, 1.6 }, thin = 1.6, high = 0.8, from = { name } }
					save.drone_model = name
					write_save()
					return
				end
			end
		end
		if kite.guess_at >= all then
			kite.guessed, save.drone_asked = true, all
			write_save()
			log("the game knows none of " .. all .. " names a drone might have: the Kite is built from parts")
			return
		end
	end
end

-- Size and middle of a model: width, length, height, then where its middle is from its origin.
kite.box = function(model)
	local lo, hi = buffer.create(32), buffer.create(32)
	if not call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi) then return nil end
	for _, step in ipairs({ 8, 4 }) do
		local size, middle, sane = {}, {}, true
		for i = 0, 2 do
			local a, b = buffer.readf32(lo, i * step), buffer.readf32(hi, i * step)
			size[i + 1], middle[i + 1] = b - a, (a + b) / 2
			sane = sane and b - a > 0.0003 and b - a < 20
		end
		if sane then return size, middle end
	end
	return nil
end

kite.reach = function() return TETHER end

kite.off = function()
	local me = player()
	local x, y, z = nil, nil, nil
	if me ~= nil then x, y, z = coords(me) end
	if x == nil then return 0 end
	return math.sqrt((x - kite.x) * (x - kite.x) + (y - kite.y) * (y - kite.y) + (z - kite.z) * (z - kite.z))
end

kite.slots = function()
	if kite.has_own() and not kite.OWN[1].none then return kite.OWN end
	if kite.whole ~= nil and not kite.whole.none then return { kite.whole } end
	return kite.SLOTS
end

-- Looks for models that will do. Returns whether that is settled for all parts.
kite.choose = function()
	local settled = true
	for _, slot in ipairs(kite.slots()) do
		if slot.model == nil and not slot.none then
			settled = false
			slot.at = slot.at or 1
			local name = slot.from[slot.at]
			if name == nil then
				slot.none = true
				log("the Kite has no " .. slot.name .. ": nothing fits")
			else
				local model = vise.mm3_64(name)
				-- One of its own may not have been put into the game.
				local known, there = true, true
				if slot.own and slot.at == 1 then known, there = call("STREAMING::IS_MODEL_VALID", "u64->b", model) end
				if not known or there ~= true then
					slot.at = slot.at + 1
				else
					if slot.asked ~= slot.at then
						slot.asked, slot.since = slot.at, S.clock
						call("STREAMING::REQUEST_MODEL", "u64->", model)
					end
					local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", model)
					if ok and loaded == true then
						local size, middle = kite.box(model)
						local note = "no size"
						if size ~= nil then
							note = math.floor(size[1] * 1000) .. " x " .. math.floor(size[2] * 1000) .. " x " .. math.floor(size[3] * 1000) .. " mm"
							local own = slot.own and slot.at == 1
							local how, out = kite.lay(size, slot.lie)
							if own then how, out = kite.turned(0, 0, 0), size end
							local long, thin, high = out[2], out[1], out[3]
							if slot.lie == "stand" then long, thin, high = out[3], math.max(out[1], out[2]), 0 end
							-- Its own models say they are as big as the prop they were made from: they need not fit.
							if own or long >= slot.long[1] and long <= slot.long[2] and thin <= slot.thin and high <= (slot.high or 1) then
								slot.model, slot.how, slot.w, slot.l, slot.h, slot.middle = model, how, out[1], out[2], out[3], own and { 0, 0, 0 } or middle
							end
						end
						log("the Kite's " .. slot.name .. ": " .. name .. ", " .. note .. (slot.model == nil and ", does not fit" or ""))
						if slot.model == nil then slot.at = slot.at + 1 end
					elseif S.clock - slot.since > 6 then
						slot.at = slot.at + 1
					end
				end
			end
		end
	end
	return settled
end

-- Where everything goes, from the sizes that were found: middle of each part in metres to the right, ahead and up, how
-- it is turned, and which way it spins.
kite.plan = function()
	local list = {}
	-- o: turn to the left, lean to the right, lean back; from: 1 if x, y, z is its lower end, -1 its upper one.
	local function put(slot, x, y, z, o)
		if slot == nil or slot.model == nil then return end
		o = o or {}
		local m = kite.turned(o.back or 0, o.right or 0, o.turn or 0)
		local up = (o.from or 0) * slot.h / 2
		table.insert(list, { slot = slot, ox = x + m[3] * up, oy = y + m[6] * up, oz = z + m[9] * up, how = kite.mul(m, slot.how), spin = o.spin or 0, n = #list + 1, tries = 0 })
	end
	local slots = kite.slots()
	if slots == kite.OWN then
		put(slots[1], 0, 0, 0)
		put(slots[4], 0, 0, 0)
		put(slots[5], 0, 0, 0)
		for i, hub in ipairs(kite.HUBS) do
			put(slots[hub[4] > 0 and 2 or 3], hub[1], hub[2], hub[3], { spin = hub[4], turn = i * 0.9 })
		end
		return list
	end
	if #slots == 1 then
		put(kite.whole, 0, 0, 0)
		return list
	end
	local by, none = {}, { w = 0, l = 0, h = 0 }
	for _, slot in ipairs(slots) do by[slot.name] = slot end
	local function of(name) return by[name].model ~= nil and by[name] or none end
	-- The frame: two crossed sticks, everything else is strapped to it.
	local half = (by.arm.model ~= nil and by.arm.h or 0.01) / 2
	local d = clamp(by.arm.model ~= nil and by.arm.l / 2 - 0.012 or 0.17, 0.09, 0.25) * 0.7071
	put(by.arm, 0, 0, 0, { turn = PI / 4 })
	put(by.arm, 0, 0, 0, { turn = -PI / 4 })
	local hull, battery, screen, keypad = of("hull"), of("battery"), of("screen"), of("keypad")
	local deck = half - 0.003 + hull.h
	put(by.hull, 0, 0, deck - hull.h / 2)
	put(by.battery, 0, -0.01, -half - battery.h / 2 + 0.003)
	put(by.eye, 0, math.max(hull.l, battery.l, 0.08) / 2 + of("eye").l / 2 - 0.012, 0)
	-- On its back: the screen to the front, the keypad behind it, or on top of it when there is no room.
	local front = screen.l > hull.l and 0 or hull.l / 2 - screen.l / 2
	put(by.screen, 0, front, deck + screen.h / 2 - 0.001, { turn = -0.07 })
	local back, stacked = front - screen.l / 2 - keypad.l / 2 - 0.003, screen.model ~= nil
	if screen.model == nil then back = 0 end
	if back - keypad.l / 4 > -hull.l / 2 then stacked = false else back = -hull.l / 2 + keypad.l / 2 end
	put(by.keypad, 0, back, deck + (stacked and screen.h - 0.001 or 0) + keypad.h / 2 - 0.001, { turn = 0.09 })
	-- At its sides, resting on the arms: the radio to the left, the can to the right. The lamp hangs beside the battery.
	local radio, can, lamp = of("radio"), of("can"), of("lamp")
	local pod = by.motor.model ~= nil and by.motor.h - 0.003 or 0.05
	put(by.radio, -(hull.w + radio.w) / 2 + 0.002, 0, math.max(deck - hull.h / 2, half + radio.h / 2 - 0.002))
	put(by.can, (hull.w + can.w) / 2 - 0.002, 0.004, math.min(math.max(deck - hull.h / 2, half + can.h / 2 - 0.002), half + pod - can.h / 2 - 0.002)) -- below the rotors
	put(by.lamp, -(battery.w + lamp.w) / 2 + 0.002, 0.012, -half - lamp.h / 2 + 0.003)
	-- At the end of each arm a motor pod with its rotor, and a leg that stands a little outwards.
	for _, at in ipairs({ { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }) do
		put(by.motor, at[1] * d, at[2] * d, half - 0.003, { from = 1, turn = at[1] * at[2] * PI / 4 })
		put(by.rotor, at[1] * d, at[2] * d, half + (by.motor.model ~= nil and pod or 0.008) + 0.006 + of("rotor").h / 2, { spin = at[1] * at[2] })
		put(by.foot, at[1] * d * 0.93, at[2] * d * 0.93, -half + 0.004, { from = -1, right = -at[1] * 0.2, back = at[2] * 0.2 })
	end
	-- Two aerials at the tail, raked back and apart.
	local apart = clamp(hull.w / 2 - 0.018, 0.022, 0.042)
	for _, side in ipairs({ 1, -1 }) do put(by.whip, side * apart, -hull.l / 2 + 0.01, deck - 0.012, { from = 1, right = side * 0.15, back = 0.4 }) end
	return list
end

kite.drop_part = function(h)
	if not exists(h) then return end
	local b = buffer.create(16)
	buffer.writestring(b, 0, h, 16)
	call("OBJECT::DELETE_OBJECT", "buf->", b)
	S.removed[h] = S.clock
end

-- Takes the drone out of the world.
kite.scrap = function()
	for _, part in ipairs(kite.parts) do
		if part.ent ~= nil then kite.drop_part(part.ent) end
	end
	kite.parts, kite.state = {}, nil
end

kite.launch = function(x, y, z, yaw)
	kite.x, kite.y, kite.z, kite.yaw, kite.roll, kite.nose, kite.state = x, y, z, yaw, 0, 0, "fly"
	kite.parts, kite.planned, kite.spin, kite.far = {}, false, 0, 0
end

-- Asks for the parts that are missing, one at a time, and takes the ones that have come. The game gives no handle and
-- may take a while, so each is asked for at a spot of its own and looked for there.
kite.build = function()
	if S.clock < (kite.next_look or 0) then return end
	kite.next_look = S.clock + 0.08
	for i = #kite.asked, 1, -1 do
		local a = kite.asked[i]
		local found = nil
		for _, mission in ipairs({ true, false }) do
			local ok, h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", a.x, a.y, a.z, 0.12, a.model, "0x0000000000000000", mission)
			if found == nil and ok and exists(h) then found = h end
		end
		-- One that is on the drone already, passing by just there.
		for _, part in ipairs(kite.parts) do
			if found ~= nil and part.ent == found then found = nil end
		end
		if found ~= nil then
			table.remove(kite.asked, i)
			local wanted = false
			for _, part in ipairs(kite.parts) do wanted = wanted or (part == a.part and part.ent == nil) end
			if wanted then
				a.part.ent = found
				call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", found, false, false, false)
				call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", found, true)
				kite.learn_turns(found)
			else
				kite.drop_part(found) -- came too late for its drone
			end
		elseif S.clock - a.at > 60 then
			table.remove(kite.asked, i)
		end
	end
	if kite.state == nil or not kite.choose() then return end
	if not kite.planned then kite.parts, kite.planned = kite.plan(), true end
	local dx, dy = direction(0, kite.yaw)
	for _, part in ipairs(kite.parts) do
		if part.ent == nil and part.slot.model ~= nil and part.tries < 3 and S.clock > (part.again or 0) then
			-- Behind the camera, in rows, so that nobody sees them come.
			local row = math.floor((part.n - 1) / 6)
			local ahead, right = -1.2 - row * 0.5, (part.n - 1 - row * 6) * 0.5 - 1.25
			local x, y, z = kite.x + dx * ahead + dy * right, kite.y + dy * ahead - dx * right, kite.z + 1.2
			local ok, taken = call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", part.slot.model, x, y, z, false)
			part.again = S.clock + 4
			if ok and taken ~= 0 then
				part.tries = part.tries + 1
				table.insert(kite.asked, { part = part, x = x, y = y, z = z, model = part.slot.model, at = S.clock })
			end
			return
		end
	end
end

-- Whether the game turns things in degrees or in the measure it uses for headings: found out on the first part, by turning
-- it and asking back. 0: neither, so nothing is tilted.
kite.learn_turns = function(ent)
	if kite.unit ~= nil then return end
	call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, 1.0)
	local ok, _, _, z = call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", ent, 2)
	kite.unit = 0
	if ok and type(z) == "number" then
		if math.abs(z - 1) < 0.05 then kite.unit = 1 elseif math.abs(z - 57.3) < 2 then kite.unit = 180 / PI end
	end
	log("turning the Kite: " .. (kite.unit == 0 and "headings only" or kite.unit == 1 and "radians" or "degrees"))
end

-- Puts one part where it belongs: the drone at x, y, z, turned the way tilt says.
kite.place = function(part, x, y, z, tilt, spin)
	local how, mid = part.how, part.slot.middle
	if part.spin ~= 0 then how = kite.mul(kite.turned(0, 0, part.spin * spin), how) end
	local m = kite.mul(tilt, how)
	local px = tilt[1] * part.ox + tilt[2] * part.oy + tilt[3] * part.oz - m[1] * mid[1] - m[2] * mid[2] - m[3] * mid[3]
	local py = tilt[4] * part.ox + tilt[5] * part.oy + tilt[6] * part.oz - m[4] * mid[1] - m[5] * mid[2] - m[6] * mid[3]
	local pz = tilt[7] * part.ox + tilt[8] * part.oy + tilt[9] * part.oz - m[7] * mid[1] - m[8] * mid[2] - m[9] * mid[3]
	call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", part.ent, x + px, y + py, z + pz, false, false, false)
	-- The three angles the game takes. With a part's length straight up or down two of them do the same: one is enough.
	local flat = math.sqrt(m[2] * m[2] + m[5] * m[5])
	local a, b, h = math.atan2(m[8], flat), 0, 0
	if flat > 0.0005 then
		b, h = math.atan2(-m[7], m[9]), math.atan2(-m[2], m[5])
	else
		h = math.atan2(m[4], m[1])
	end
	if kite.unit == nil or kite.unit == 0 then
		call("ENTITY::SET_ENTITY_HEADING", "h,f32->", part.ent, h % (2 * PI))
	else
		call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", part.ent, a * kite.unit, b * kite.unit, h * kite.unit, 2, true)
	end
end

-- Whether something solid is in the way of the next step, felt with a line a little longer than the step.
kite.blocked = function(f, dt)
	if f.speed < 0.3 then return false end
	local long = f.speed * dt + 0.45
	local k = long / f.speed
	return blocked(S.cx, S.cy, S.cz, S.cx + f.vx * k, S.cy + f.vy * k, S.cz + f.vz * k)
end

-- Left alone, for whatever reason the camera closed: it stays where it is.
kite.let_go = function()
	if kite.state ~= "fly" then return end
	kite.state, kite.x, kite.y, kite.z, kite.yaw, kite.far = "hover", S.cx, S.cy, S.cz, S.yaw, 0
	toast("The Kite stays there. " .. (ctl.pad and ctl.name("Y") .. " in the scanner" or ctl.say("kite")) .. " takes you back")
end

-- Packed up: nothing left behind, no waiting.
kite.home = function()
	kite.scrap()
	if S.mode == "kite" then close_cam() end
	kite.ready_at = math.max(kite.ready_at, S.clock + 3) -- as long as any hack
	toast("The Kite is back")
end

kite.crash = function()
	local f = S.fly
	kite.state, kite.fell_at, kite.ready_at = "broken", S.clock, S.clock + kite.REST
	kite.x, kite.y, kite.z, kite.floor = S.cx, S.cy, S.cz, f.ground or S.cz - 30
	for _, part in ipairs(kite.parts) do
		part.x, part.y, part.z = nil, nil, nil
		part.tumble = math.random() * 14 - 7
		part.vx, part.vy, part.vz = -0.2 * f.vx + math.random() * 4 - 2, -0.2 * f.vy + math.random() * 4 - 2, 1 + math.random() * 2.5
	end
	call("GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32->", kite.HIT)
	log("the Kite broke at " .. math.floor(f.speed * 3.6) .. " km/h")
	toast("Kite broken, a new one in " .. kite.REST .. " s", true)
end

-- The last second of the broken drone's camera: it tumbles down, then you are back.
kite.last_picture = function(dt)
	local t = S.clock - kite.fell_at
	S.cz = math.max(kite.floor + 0.2, S.cz - 9 * t * dt)
	S.roll, S.pitch = S.roll + 3.5 * dt, clamp(S.pitch - 0.9 * dt, -1.5, 1.5)
	if t > 1.1 then
		call("GRAPHICS::_STOP_ANIMPOSTFX_STACKHASH", "u32->", kite.HIT)
		close_cam()
	else
		place_cam()
	end
end

-- Every frame: where the parts are.
kite.run = function(dt)
	if kite.state == nil and #kite.asked == 0 then return end
	kite.build()
	if kite.state == nil then return end
	if kite.state == "broken" then
		for _, part in ipairs(kite.parts) do
			if part.ent ~= nil and exists(part.ent) and part.vx ~= nil then
				if part.x == nil then part.x, part.y, part.z = coords(part.ent) end
				if part.x ~= nil and part.z > kite.floor + 0.04 then
					part.vz = part.vz - 9.8 * dt
					part.x, part.y, part.z = part.x + part.vx * dt, part.y + part.vy * dt, math.max(kite.floor + 0.04, part.z + part.vz * dt)
					call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", part.ent, part.x, part.y, part.z, false, false, false)
					if kite.unit ~= nil and kite.unit ~= 0 then
						local a = part.tumble * (S.clock - kite.fell_at)
						call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", part.ent, math.sin(a) * 1.2 * kite.unit, math.sin(a * 0.7) * kite.unit, math.sin(a * 0.4) * 3 * kite.unit, 2, true)
					end
				end
			end
		end
		if S.clock - kite.fell_at > 8 then kite.scrap() end
		return
	end
	local x, y, z = 0, 0, 0
	local roll, nose = 0, 0
	if kite.state == "fly" then
		if S.mode ~= "kite" then return end
		-- Just behind and below the camera, so that it is not in its own picture.
		kite.yaw = S.yaw
		local dx, dy = direction(0, S.yaw)
		kite.x, kite.y, kite.z = S.cx, S.cy, S.cz
		x, y, z = S.cx - dx * 0.35, S.cy - dy * 0.35, S.cz - 0.14
		roll, nose = S.roll, clamp((S.fly.vx * dx + S.fly.vy * dy) / 26 * 0.45, -0.45, 0.45)
	else
		x, y, z = kite.x, kite.y, kite.z + math.sin(S.clock * 1.7) * 0.05
		roll = math.sin(S.clock * 1.1) * 0.04
		-- You walked off: it does not hang there for ever.
		if kite.off() > kite.reach() * 1.5 then kite.far = kite.far + dt else kite.far = 0 end
		if kite.far > 3 then
			kite.scrap()
			toast("The Kite lost your signal and flew home")
			return
		end
	end
	kite.roll, kite.nose = kite.roll + (roll - kite.roll) * clamp(dt * 6, 0, 1), kite.nose + (nose - kite.nose) * clamp(dt * 6, 0, 1)
	kite.spin = (kite.spin + dt * 41) % (2 * PI)
	-- Hanging a long way off it need not be moved every frame.
	if kite.state == "hover" and kite.off() > 70 then
		kite.skip = ((kite.skip or 0) + 1) % 6
		if kite.skip ~= 0 then return end
	end
	local level = kite.unit == nil or kite.unit == 0
	local tilt = kite.turned(level and 0 or -kite.nose, level and 0 or kite.roll, kite.yaw)
	for _, part in ipairs(kite.parts) do
		if part.ent ~= nil then
			if exists(part.ent) then
				kite.place(part, x, y, z, tilt, kite.spin)
			else
				part.ent = nil -- the game took it: another is asked for
			end
		end
	end
	-- Its lights: green ahead, a red one behind that flashes, and the glow of its screen. Not while you look through its
	-- camera.
	if kite.state == "hover" and #kite.parts > 0 then
		local dx, dy = direction(0, kite.yaw)
		call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x + dx * 0.19, y + dy * 0.19, z - 0.03, 50, 214, 92, 1.4, 5.0)
		call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z + 0.16, 70, 235, 200, 0.5, 2.5)
		if S.clock % 1.1 < 0.13 then call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x - dx * 0.18, y - dy * 0.18, z + 0.05, 255, 40, 30, 3.0, 14.0) end
	end
end

-- How far a model reaches from its origin, in metres: across, ahead and up, the least and the most. car_size takes anything flat for a misreading.
ctl.extent = function(model)
	local lo, hi = buffer.create(32), buffer.create(32)
	if not call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi) then return nil end
	for _, step in ipairs({ 8, 4 }) do
		local least, most, fine = {}, {}, true
		for i = 1, 3 do
			least[i], most[i] = buffer.readf32(lo, (i - 1) * step), buffer.readf32(hi, (i - 1) * step)
			fine = fine and most[i] - least[i] > (i == 3 and 0.01 or 0.03) and most[i] - least[i] < 60
		end
		if fine then return least, most end
	end
	return nil
end

-- Its width, length and height.
ctl.measure = function(model)
	local least, most = ctl.extent(model)
	if least == nil then return nil end
	return most[1] - least[1], most[2] - least[2], most[3] - least[3]
end

-- The target's outline on screen as left, top, right, bottom (0..1), or nil when it is out of view.
local function screen_box(t)
	local x, y, z = coords(t.ent)
	if x == nil then return nil end
	local left, top, right, bottom, seen = 1, 1, 0, 0, 0
	local function add(px, py, pz)
		local sx, sy = project(px, py, pz)
		if sx == nil or sy == nil then return end
		seen = seen + 1
		left, right = math.min(left, sx), math.max(right, sx)
		top, bottom = math.min(top, sy), math.max(bottom, sy)
	end
	-- A thing whose size is known, or a car.
	local least, most = nil, nil
	if t.cam ~= nil then
		least, most = t.cam.least, t.cam.most
	elseif t.kind ~= "person" then
		local size = car_size(t.ent)
		least, most = { -size[1], -size[2], size[3] }, { size[1], size[2], size[4] }
	end
	if least ~= nil then
		local h = heading_of(t.ent)
		local c, s = math.cos(h), math.sin(h)
		for _, w in ipairs({ least[1], most[1] }) do
			for _, l in ipairs({ least[2], most[2] }) do
				add(x + c * w - s * l, y + s * w + c * l, z + least[3])
				add(x + c * w - s * l, y + s * w + c * l, z + most[3])
			end
		end
	elseif t.cam ~= nil then
		local _, _, _, _, yaw = eye()
		local rx, ry = math.cos(yaw or 0) * 0.35, math.sin(yaw or 0) * 0.35
		for _, dz in ipairs({ -0.35, 0.35 }) do
			add(x - rx, y - ry, t.cam.z + dz)
			add(x + rx, y + ry, t.cam.z + dz)
		end
	else
		-- A person's position is at the hips. Spread the box along the camera's sideways direction.
		local _, _, _, _, yaw = eye()
		local rx, ry = math.cos(yaw or 0) * 0.38, math.sin(yaw or 0) * 0.38
		for _, dz in ipairs({ -1.0, 0.95 }) do
			add(x - rx, y - ry, z + dz)
			add(x + rx, y + ry, z + dz)
		end
	end
	if seen < 2 then return nil end
	return left, top, right, bottom
end

---------------------------------------------------------------- what to show this tick

local function build_view()
	local v = {
		charge = S.charge, charge_max = CHARGE, trace = S.trace, trace_on = save.trace_on,
		money = S.money ~= nil and dollars(S.money) or "no BuckMe", mode = S.mode, toasts = {}, marks = {},
		active = S.scanning or S.deck or S.mode ~= nil or S.puzzle ~= nil, jam = kite.jammer ~= nil and kite.jammer.on, tags = #kite.tags.list > 0,
	}
	for _, t in ipairs(S.toasts) do
		table.insert(v.toasts, { text = t.text, bad = t.bad, alpha = clamp(t.left, 0, 1) })
	end

	if S.scanning and #S.targets > 0 then
		local now = current_target()
		if now.ent ~= S.boxed then S.boxed, S.boxed_at = now.ent, S.clock end
		local left, top, right, bottom = screen_box(now)
		if left ~= nil then
			v.box = { left, top, right, bottom, age = S.clock - S.boxed_at }
		end
		for i, t in ipairs(S.targets) do
			if t ~= now and save.markers and i <= 12 then
				local x, y, z = coords(t.ent)
				if x ~= nil then
					local sx, sy = project(x, y, t.cam ~= nil and (t.cam.mid or t.cam.z) or z + 0.6)
					if sx ~= nil then
						table.insert(v.marks, { x = sx, y = sy, person = t.kind == "person", cam = t.cam ~= nil })
					end
				end
			end
		end
		-- An address to go with it: two bytes of the handle, always the same for the same one.
		local id, who = 0, now.ent
		for i = 1, #who do id = (id * 31 + string.byte(who, i)) % 65536 end
		local hex, digits = "", "0123456789ABCDEF"
		for _ = 1, 4 do
			hex, id = string.sub(digits, id % 16 + 1, id % 16 + 1) .. hex, math.floor(id / 16)
		end
		local card = { title = "VEHICLE", lines = {}, hacks = {}, id = "0x" .. hex, age = S.clock - (S.boxed_at or 0) }
		if now.kind == "person" then
			card.title = now.info.name
			card.lines = { now.info.work, now.info.quirk, "Bank " .. dollars(now.info.bank) }
			card.bank = now.info.bank
		elseif now.cam ~= nil then
			card.title, card.id = now.cam.title or now.kind == "panel" and "ALARM PANEL" or "CAMERA", "0x" .. now.cam.id
		end
		card.dist = math.floor(now.dist)
		for _, h in ipairs(usable(near.HACKABLE[now.kind], now)) do
			table.insert(card.hacks, { name = h.name, cost = h.cost, wait = h.busy and 0 or cool.left(h), ready = h.busy or S.charge >= h.cost and cool.left(h) == 0, about = h.about or ctl.ABOUT[h.id] })
		end
		card.row = clamp(ctl.row, 1, #card.hacks)
		v.card = card
	end

	if S.deck then
		v.deck = App.view()
		if S.page == 1 then
			-- The ones the picked hack would take are marked in the picture.
			for i, it in ipairs(near.lists[S.row] or {}) do
				local x, y, z = coords(it.ent)
				if x ~= nil and i <= 12 then
					local sx, sy = project(x, y, z + 0.6)
					if sx ~= nil then table.insert(v.marks, { x = sx, y = sy, person = it.info ~= nil }) end
				end
			end
		end
	end
	if S.puzzle ~= nil and S.puzzle.code ~= nil then
		local p = S.puzzle
		v.lock = p.title .. (ctl.pad and " - D-pad:  " or " - type the code:  ")
		for i = p.at, #p.code do v.lock = v.lock .. (ctl.pad and ctl.CODE_NAMES[p.code[i]] or p.code[i]) .. " " end
	elseif S.puzzle ~= nil then
		v.puzzle = { p = S.puzzle, phone = S.puzzle.phone == true and phone_open() }
	end
	view = v
end

---------------------------------------------------------------- text mode (the game's own subtitles and tips)

-- What the buttons do right now.
ctl.hint = function(mode)
	return kite.jammer ~= nil and kite.jammer.hint(ctl, mode, S.riding, S.scanning and kite.state == "hover") or ""
end

tip = function(value, seconds)
	if type(vise.gameui) ~= "table" then return false end
	local ok, id = pcall(vise.gameui.notice, "tip", "", value, nil, seconds)
	return ok and type(id) == "number"
end

local function text_line(v)
	if v.lock ~= nil then return v.lock end
	local line, rows = "", nil
	if v.deck ~= nil then
		line, rows = v.deck.page .. ":", v.deck.rows
	elseif v.card ~= nil then
		line, rows = v.card.title .. ":", v.card.hacks
	elseif S.scanning then
		return "Scanning... nothing in range. Aim at a person, a car or a camera"
	elseif v.mode ~= nil then
		return ctl.hint(v.mode)
	else
		return ""
	end
	if ctl.pad then
		-- One at a time: the whole list with numbers is of no use on a controller.
		local row = rows[clamp(v.deck ~= nil and v.deck.row or v.card.row, 1, #rows)]
		line = line .. "  " .. row.name .. (row.cost ~= nil and "  (" .. row.cost .. ")" or "") .. "  " .. (row.about or row.note or "")
		return line .. "   [charge " .. math.floor(v.charge) .. "]   " .. ctl.hint()
	end
	for i, row in ipairs(rows) do line = line .. "  " .. i .. " " .. row.name end
	if v.deck ~= nil then line = line .. "  (" .. ctl.say("page_prev") .. " " .. ctl.say("page_next") .. " page)" end
	return line .. "  [charge " .. math.floor(v.charge) .. "]"
end

local function run_text(dt)
	if hud.frames ~= hud.seen then
		hud.seen, hud.age = hud.frames, 0
	else
		hud.age = hud.age + dt
	end
	-- "game" draws in the game's frame. "overlay" only counts while the overlay is really running.
	local way = "none"
	if drawable then way = Draw.backend() or "none" end
	local on = save.text_mode or not (way == "game" or (way == "overlay" and hud.age < 1.5))
	if on ~= hud.text or way ~= hud.way then
		hud.text, hud.way = on, way
		if on then log("display: subtitles (drawing: " .. way .. ")") else log("display: drawing with " .. way) end
	end
	if not hud.greeted and S.clock > 3 then
		hud.greeted = true
		Keys.show()
		if not tip("Patchbay ready. " .. (ctl.there and ctl.scan_names() .. " or " or "") .. (save.tap_scan and "Tap " or "Hold ") .. ctl.say("scan")
			.. " to scan people and cars. The app is on your phone.", 9) then log("the game refused the welcome tip") end
	end
	for _, t in ipairs(S.toasts) do
		if on and not t.told then tip(t.text, 4) end
		t.told = true
	end
	local line = ""
	if on then line = text_line(view) end
	hud.hold = hud.hold - dt
	if type(vise.subtitle) ~= "table" or (line == hud.line and (line == "" or hud.hold > 0)) then return end
	if hud.line ~= "" then pcall(vise.subtitle.clear) end
	if line ~= "" then
		local ok, id, why = pcall(vise.subtitle.show, string.sub(line, 1, 240), 4000)
		if (not ok or id == nil or id == 0) and not hud.refused then
			hud.refused = true
			log("subtitle refused: " .. tostring(why or id))
		end
	end
	hud.line, hud.hold = line, 3
end

---------------------------------------------------------------- drawing

-- Positions are in ui_kit_draw's units: the screen is 1080 high. The game shows about 400 pieces a
-- frame for all mods together and each letter is one, so the text here is kept short.
-- One colour, like the tube of an old terminal: hot for bars and marks, text for reading, and red when it matters.
local C = { hot = { 58, 214, 100 }, text = { 160, 220, 176 }, bad = { 255, 72, 66 }, back = { 2, 9, 5 } }

-- Its own letters. Without them the game's do.
local can_write, FONT = pcall(require, "patchbay_font")
if not can_write then
	log("no letters of its own: " .. tostring(FONT))
	FONT = { make = function() end }
end

local function rect(x, y, w, h, c, a)
	Draw.rect(x, y, w, h, { c[1], c[2], c[3], a or 1 })
end

-- On a PlayStation controller the names of its four buttons become their signs, where the letters are our own.
local signs, signs_many = {}, 0
local function signed(value)
	if not ctl.sony or FONT.key == nil or FONT.SIGNS == nil then return value end
	local out = signs[value]
	if out == nil then
		out = value
		for name, code in pairs(FONT.SIGNS) do out = string.gsub(out, name, string.char(code)) end
		if signs_many > 300 then signs, signs_many = {}, 0 end
		signs[value], signs_many = out, signs_many + 1
	end
	return out
end

-- How wide a line comes out. size is in the units of the game's font: 20 makes dots of 2.
local function wide(value, size)
	return #signed(value) * (size or 20) * 0.6
end

-- Writes a line, or several within wrap. Returns the height used.
local function text(x, y, value, c, a, size, wrap)
	size = size or 20
	local ink = { c[1], c[2], c[3], a or 1 }
	-- VISE's overlay can only fill boxes, so there the letters are the library's.
	if FONT.key == nil or Draw.backend() == "overlay" then
		Draw.text(value, x, y, { size = size, color = ink, wrap = wrap })
		return size * 1.3 * (wrap ~= nil and math.ceil(wide(value, size) / wrap) or 1)
	end
	value = signed(value)
	local dot, step = size / 10, size * 0.6
	local lines = { value }
	if wrap ~= nil and wide(value, size) > wrap then
		lines = {}
		local room, line = math.floor(wrap / step), ""
		for word in string.gmatch(value, "%S+") do
			if line ~= "" and #line + 1 + #word > room then
				table.insert(lines, line)
				line = word
			else
				line = line == "" and word or line .. " " .. word
			end
		end
		table.insert(lines, line)
	end
	local across, down = FONT.COLS * 8, (FONT.ROWS or 6) * 10
	for n, line in ipairs(lines) do
		local top = y + (n - 1) * size * 1.15
		for i = 1, #line do
			local code = string.byte(line, i)
			if code ~= 32 then
				if code < 33 or code > (FONT.LAST or 126) then code = 63 end
				local gx, gy = (code - 32) % FONT.COLS * 8, math.floor((code - 32) / FONT.COLS) * 10
				-- The signs of a PlayStation controller are drawn larger, or a cross would pass for an x. They sit three rows below the top.
				local k = code > 126 and 1.5 or 1
				Draw.image(FONT, x + (i - 1) * step - dot - 3.5 * dot * (k - 1), top - dot - 4.5 * dot * (k - 1), 7 * dot * k, 9 * dot * k, ink,
					{ gx / across, gy / down, (gx + 7) / across, (gy + 9) / down })
			end
		end
	end
	return #lines * size * 1.15
end

-- Letters come out of the noise when something new comes up.
local NOISE = "#%&@$*+=<>/0123456789ABCDEF"

local function decode(value, age)
	if age >= 0.3 then return value end
	local shown = math.floor(#value * math.max(0, age) / 0.3)
	local out = string.sub(value, 1, shown)
	for i = shown + 1, #value do
		local k = math.floor(S.clock * 25 + i * 7) % #NOISE + 1
		out = out .. (string.sub(value, i, i) == " " and " " or string.sub(NOISE, k, k))
	end
	return out
end

-- A window: dark glass with its title in reverse, black on a lit bar.
local function window(x, y, w, h, title, right)
	rect(x, y, w, h, C.back, 0.82)
	rect(x, y, w, 26, C.hot, 0.92)
	text(x + 12, y + 7, title, C.back, 1, 18)
	if right ~= nil then text(x + w - 12 - wide(right, 18), y + 7, right, C.back, 1, 18) end
end

-- A line of text on a strip of its own, so that it can be read over a bright street.
local function strip(x, y, value, c, a, size)
	rect(x - 10, y - 6, wide(value, size) + 18, (size or 20) * 0.7 + 12, C.back, 0.72 * (a or 1))
	text(x, y, value, c, a, size)
end

local function caret(x, y, size, c)
	if math.floor(S.clock * 2.4) % 2 == 0 then rect(x, y, size * 0.5, size * 0.7, c) end
end

-- Four corners around the target, its address above. They close in for a moment when the target changes.
local function draw_box(b, w, h, id)
	local cx, cy = (b[1] + b[3]) / 2 * w, (b[2] + b[4]) / 2 * h
	local grow = 1 + 0.6 * (1 - clamp(b.age / 0.18, 0, 1))
	local hw = clamp((b[3] - b[1]) * w / 2 + 6, 16, w * 0.45) * grow
	local hh = clamp((b[4] - b[2]) * h / 2 + 6, 16, h * 0.45) * grow
	local arm = clamp(math.min(hw, hh) * 0.4, 9, 34)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			local x, y = cx + sx * hw, cy + sy * hh
			local ax, ay = math.min(x, x - sx * arm), math.min(y, y - sy * arm)
			local bx, by = math.min(x, x - sx * 3), math.min(y, y - sy * 3)
			rect(ax + 1, by + 1, arm, 3, C.back, 0.7)
			rect(bx + 1, ay + 1, 3, arm, C.back, 0.7)
			rect(ax, by, arm, 3, C.hot)
			rect(bx, ay, 3, arm, C.hot)
		end
	end
	if id ~= nil then strip(cx - hw + 10, cy - hh - 22, id, C.hot, 1, 14) end
	return cx + hw, cy - hh
end

-- A line for the Kite under the panel on the left, while it hangs somewhere or you wait for one. With its jammer on it is always there.
kite.line = function(v)
	local wait, line = kite.ready_at - S.clock, nil
	if wait > 0 then line = "KITE ready in " .. math.ceil(wait) .. " s"
	elseif kite.state == "hover" then line = "KITE " .. math.floor(kite.off()) .. " m" end
	if kite.jammer ~= nil then line = kite.jammer.line(line) end
	if line ~= nil then strip(40, 536 + v.charge_max * 11, line, wait > 0 and C.bad or C.hot, 1, 15) end
end

-- On the left: your power as a stack of blocks, the next one filling up as it comes back, with the number beside it; under
-- that how close the police are to you.
local function draw_status(v)
	local x, y, high = 44, 512, v.charge_max * 11 - 4
	rect(x - 14, y - 14, 178, high + 28, C.back, 0.6)
	for _, e in ipairs({ { -14, -14, 26, 2 }, { -14, -14, 2, 26 }, { 138, high + 12, 26, 2 }, { 162, high - 12, 2, 26 } }) do
		rect(x + e[1], y + e[2], e[3], e[4], C.hot, 0.9)
	end
	for i = 1, v.charge_max do
		local across, at, full = 22 + i * 3, y + high - i * 11 + 4, clamp(v.charge - i + 1, 0, 1)
		if full < 1 then rect(x, at, across, 7, C.text, 0.15) end
		if full > 0 then rect(x, at, across * full, 7, C.hot, full < 1 and 0.45 or 1) end
	end
	text(x + 74, y, tostring(math.floor(v.charge)), v.charge < 1 and C.bad or C.text, 1, 46)
	text(x + 75, y + 42, "POWER", C.hot, 0.8, 13)
	if v.trace_on then
		local hot = v.trace > 60
		text(x + 75, y + high - 24, hot and "TRACED" or "TRACE", hot and C.bad or C.hot, hot and 1 or 0.8, 13)
		rect(x + 75, y + high - 7, 74, 7, C.text, 0.15)
		if v.trace > 0 then rect(x + 75, y + high - 7, 74 * clamp(v.trace / 100, 0, 1), 7, hot and C.bad or C.hot) end
	end
	kite.line(v)
end

-- The list. The one that is picked is in reverse, with the caret behind it.
local function draw_rows(x, y, w, gap, rows, picked, size)
	local costs = false
	for _, row in ipairs(rows) do costs = costs or (row.cost or 0) > 0 end
	if costs then text(x + w - 20 - wide("PWR", 12), y - gap / 2 - 9, "PWR", C.hot, 0.7, 12) end
	for i, row in ipairs(rows) do
		local at, ink = y + (i - 1) * gap, C.text
		if i == picked then
			rect(x + 8, at - (gap - size * 0.7) / 2 + 1, w - 16, gap - 2, C.hot, 0.92)
			ink = C.back
		end
		local a = row.ready == false and (i == picked and 0.55 or 0.36) or 1
		local left = x + 18
		if not ctl.pad then
			text(left, at, tostring(i), ink, a * (i == picked and 1 or 0.55), size)
			left = left + size * 1.2
		end
		text(left, at, row.name, ink, a, size)
		if i == picked then caret(left + wide(row.name, size) + 4, at, size, C.back) end
		-- What it costs, or how long until it is ready.
		local right = (row.wait or 0) > 0 and row.wait .. "s" or (row.cost or 0) > 0 and tostring(row.cost) or nil
		if right ~= nil then text(x + w - 20 - wide(right, size), at, right, ink, a, size) end
	end
end

local function draw_card(card, w, box_x, box_y)
	local width = 440
	local x, y = w - width - 36, 300
	local head = 48 + #card.lines * 24
	local height = head + #card.hacks * 29 + 74
	if box_x ~= nil and box_x < x - 20 then
		-- From the target to its window.
		local bend = x - 18
		rect(box_x, box_y, bend - box_x, 2, C.hot, 0.65)
		rect(bend, math.min(box_y, y + 12), 2, math.abs(box_y - y - 12) + 2, C.hot, 0.65)
		rect(bend, y + 12, 18, 2, C.hot, 0.65)
	end
	window(x, y, width, height, card.id .. " " .. decode(card.title, card.age), card.dist .. " m")
	for i, value in ipairs(card.lines) do
		text(x + 18, y + 14 + i * 24, decode(value, card.age - 0.05 * i), C.text, i < #card.lines and 0.72 or 1, 16)
	end
	if card.bank ~= nil then
		-- The balance as a bar too: Siphon can be watched at work.
		rect(x + 180, y + 15 + #card.lines * 24, 236, 8, C.text, 0.16)
		rect(x + 180, y + 15 + #card.lines * 24, 236 * clamp(card.bank / 2100, 0, 1), 8, C.hot)
	end
	draw_rows(x, y + head + 12, width, 29, card.hacks, card.row, 20)
	local now = card.hacks[card.row]
	local about = "# " .. (now.about or "")
	if now.wait > 0 then
		about = "! Ready in " .. now.wait .. " s"
	elseif not now.ready then
		about = "! Needs " .. now.cost .. " charge, you have " .. math.floor(S.charge)
	end
	text(x + 18, y + height - 54, about, now.ready and C.text or C.bad, now.ready and 0.8 or 1, 15)
	text(x + 18, y + height - 26, ctl.hint(), C.hot, 0.85, 15)
end

---------------------------------------------------------------- the phone's own display

-- The app is laid out flat, APP_W by APP_H, then every piece is moved onto the display of the phone in
-- the player's hand: the four corners of that display are looked up in the world each tick.
local APP_W, APP_H = 330, 578

-- The display's edges in metres from the phone's middle, measured on a screenshot of the app in place,
-- and where the display usually is on screen (corners clockwise from the top left, 0..1) when the phone
-- is in neither hand, as in a car. First measured by sylvester for VICEHUSTLING (CC BY-NC 4.0).
local FACE = { left = -0.0388, right = 0.0410, bottom = -0.0583, top = 0.0808 }
local USUAL = { 0.4107, 0.1722, 0.5968, 0.1893, 0.5446, 0.8315, 0.3544, 0.7827 }

local held = { ent = nil, look = 0, quad = nil, until_ = 0 }

local function held_phone()
	if held.ent ~= nil and exists(held.ent) and S.clock < held.look then return held.ent end
	held.ent, held.look = nil, S.clock + 0.5
	local me = player()
	if me == nil then return nil end
	local ok, model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", me)
	if not ok or type(model) ~= "number" or model == 0 then return nil end
	for _, hand in ipairs({ "RIGHT", "LEFT" }) do
		local ok1, ent
		if hand == "RIGHT" then
			ok1, ent = call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "h->h", me)
		else
			ok1, ent = call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND", "h->h", me)
		end
		if ok1 and exists(ent) then
			local ok2, this = call("ENTITY::GET_ENTITY_MODEL", "h->u32", ent)
			if ok2 and this == model then
				held.ent = ent
				return ent
			end
		end
	end
	return nil
end

-- The display's corners in drawing units, clockwise from the top left. Held close, the display runs off
-- the screen, and the game gives no position for points out of view. So each long edge is sampled, and
-- its ends are worked out from the parts that can be seen.
local SAMPLES = 8

local function display_edge(ent, side, w, h)
	local ok1, x1, y1, z1 = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ent, side, 0, FACE.top)
	local ok2, x2, y2, z2 = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ent, side, 0, FACE.bottom)
	if not (ok1 and ok2 and type(x1) == "number" and type(x2) == "number") then return nil end
	local first, last
	for i = 0, SAMPLES do
		local v = i / SAMPLES
		local sx, sy = project(x1 + (x2 - x1) * v, y1 + (y2 - y1) * v, z1 + (z2 - z1) * v)
		if sx ~= nil and sy ~= nil then
			last = { v, sx * w, sy * h }
			first = first or last
		end
	end
	if first == nil or last[1] - first[1] < 0.2 then return nil end
	local dx = (last[2] - first[2]) / (last[1] - first[1])
	local dy = (last[3] - first[3]) / (last[1] - first[1])
	local tx, ty = first[2] - dx * first[1], first[3] - dy * first[1]
	return tx, ty, tx + dx, ty + dy
end

local function display_corners(w, h)
	local ent = held_phone()
	if ent ~= nil then
		local x1, y1, x4, y4 = display_edge(ent, FACE.left, w, h)
		local x2, y2, x3, y3
		if x1 ~= nil then x2, y2, x3, y3 = display_edge(ent, FACE.right, w, h) end
		-- Only a display of some size, the right way up, counts.
		if x2 ~= nil and x2 - x1 > w * 0.03 and y4 - y1 > h * 0.08 then
			if not held.found then
				held.found = true
				log("app drawn on the phone in hand")
			end
			held.quad, held.until_ = { x1, y1, x2, y2, x3, y3, x4, y4 }, S.clock + 1.5
			return held.quad
		end
	end
	if held.quad ~= nil and S.clock < held.until_ then return held.quad end
	if not held.lost then
		held.lost = true
		local why = "not in hand"
		if ent ~= nil then why = "found, but its display is out of view" end
		log("app drawn where the phone usually is (phone " .. why .. ")")
	end
	local q = {}
	for i = 1, 4 do q[i * 2 - 1], q[i * 2] = USUAL[i * 2 - 1] * w, USUAL[i * 2] * h end
	return q
end

local function on_quad(q, u, v)
	local tx, ty = q[1] + (q[3] - q[1]) * u, q[2] + (q[4] - q[2]) * u
	local bx, by = q[7] + (q[5] - q[7]) * u, q[8] + (q[6] - q[8]) * u
	return tx + (bx - tx) * v, ty + (by - ty) * v
end

---------------------------------------------------------------- the phone's own screen

-- The app goes on a surface that the phone object shows in place of its home screen. How is in lib/patchbay_screen.luau;
-- without it, or switched off, the app is drawn over the picture where the display is.
local can_glow, Screen = pcall(require, "patchbay_screen")
if can_glow and Screen.version ~= 1 then can_glow, Screen = false, "lib/patchbay_screen.luau is another version" end
if can_glow then
	Screen.start({ call = call, exists = exists, log = log, W = APP_W, H = APP_H, GAME = drawable and Draw.GAME or nil,
		clock = function() return S.clock end,
		-- On disk before the first picture: if the game goes down over it, the next start knows.
		trying = function(on)
			save.screen_state = on and "?" or ""
			write_save()
		end })
else
	log("the app is drawn over the phone: " .. tostring(Screen))
	Screen = { fails = 2, tend = function() end, leave = function() end, hold = function() end }
end

-- Runs paint(), which draws in the flat layout, and puts what it drew on the phone. paint is told true if that goes over the picture,
-- where every big piece has to be cut into strips and there is less room for the rest.
local function draw_on_phone(w, h, paint)
	local kit = Draw.state
	if kit.skipped then
		Screen.hold() -- a second tick in the same game frame
		return
	end
	-- "record" makes the library keep its pieces in a list instead of drawing them.
	local backend = kit.backend
	kit.backend = "record"
	for i = #kit.record, 1, -1 do kit.record[i] = nil end
	local ent = held_phone()
	local own = ent ~= nil and save.phone_screen and Screen.fails < 2
	local ok, why = pcall(paint, not own)
	kit.backend = backend
	if not ok then
		log("app drawing failed: " .. tostring(why))
		return
	end
	if own then
		if Screen.take(ent) then Screen.draw(ent, kit.record) end -- else the last surface is still being given back
		if Screen.fails < 2 then return end
	end
	local q, left = display_corners(w, h), Draw.GAME.max_per_frame - 20
	for _, p in ipairs(kit.record) do
		local px, py, pw, ph = p[2], p[3], p[4], p[5]
		-- The game turns pieces anticlockwise, screen angles run clockwise: hence the minus below.
		-- The display leans, so big flat pieces go down as thin strips that follow its edges.
		local strips, over = 1, 0
		if p[1] == "rect" and ph > 18 and pw > 40 then strips = math.ceil(ph / 24) end
		if strips > 1 and p[9] > 0.98 then over = 1 end
		for i = 1, strips do
			local v = (py + (i - 0.5) * ph / strips) / APP_H
			local half = ph / strips / APP_H / 2
			local x1, y1 = on_quad(q, px / APP_W, v)
			local x2, y2 = on_quad(q, (px + pw) / APP_W, v)
			local mid = (px + pw / 2) / APP_W
			local x3, y3 = on_quad(q, mid, v - half)
			local x4, y4 = on_quad(q, mid, v + half)
			local wide = math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))
			local tall = math.sqrt((x4 - x3) * (x4 - x3) + (y4 - y3) * (y4 - y3)) + over
			left = left - 1
			if left < 0 then return end
			call(Draw.GAME.native, Draw.GAME.sig, p[10], p[11], (x1 + x2) / 2 / w, (y1 + y2) / 2 / h, wide / w, tall / h,
				-math.atan2(y2 - y1, x2 - x1), math.floor(p[6] + 0.5), math.floor(p[7] + 0.5), math.floor(p[8] + 0.5),
				math.floor(p[9] * 255 + 0.5), p[12], p[13], p[14], p[15])
		end
	end
end

-- The phone's clock, as the game writes it.
local function phone_time()
	if S.clock >= (S.time_at or 0) then
		S.time_at = S.clock + 1
		local ok, h = call("CLOCK::GET_CLOCK_HOURS", "->i32")
		local ok2, m = call("CLOCK::GET_CLOCK_MINUTES", "->i32")
		if ok and ok2 and type(h) == "number" and type(m) == "number" then
			local half, pad = "am", ""
			if h >= 12 then half = "pm" end
			if m < 10 then pad = "0" end
			S.time = ((h + 11) % 12 + 1) .. ":" .. pad .. m .. " " .. half
		end
	end
	return S.time or ""
end

-- The screen every page shares: a status bar, the app's name and the charge.
local function draw_shell(v, x, y, where)
	rect(x, y, APP_W, APP_H, C.back)
	text(x + 14, y + 12, phone_time(), C.text, 0.8, 15)
	local cell = "pwr " .. math.floor(v.charge) .. "/" .. v.charge_max
	text(x + APP_W - 14 - wide(cell, 15), y + 12, cell, C.text, 0.8, 15)
	rect(x, y + 32, APP_W, 32, C.hot)
	local line = "patchbay:~/" .. where .. "$"
	text(x + 14, y + 41, line, C.back, 1, 19)
	caret(x + 18 + wide(line, 19), y + 41, 19, C.back)
end

-- A lock, laid out like a page of the app: its board is 280 wide. On the screen itself it is a window, a third larger.
lock.draw = function(v, w, h)
	local p, k, x, y = v.puzzle.p, 1, 0, 0
	if v.puzzle.phone then
		draw_shell(v, 0, 0, p.kind .. "/level" .. p.level)
	else
		k = 1.3
		x, y = (w - APP_W * k) / 2, (h - APP_H * k) / 2
		window(x, y + 34 * k, APP_W * k, (APP_H - 34) * k, "patchbay:~/" .. p.kind .. "/level" .. p.level .. "$")
	end
	Locks.page(p, { hot = C.hot, ink = C.text, bad = C.bad, back = C.back, wide = wide,
		rect = function(px, py, pw, ph, c, a) rect(x + px * k, y + py * k, pw * k, ph * k, c, a) end,
		text = function(px, py, value, c, a, size, wrap) text(x + px * k, y + py * k, value, c, a, size * k, wrap ~= nil and wrap * k or nil) end },
		Locks.help(p, ctl.pad, ctl.pad and ctl.name("A") or ctl.say("run"), ctl.pad and ctl.name("B") or ctl.say("abort")))
end

-- The library assumes a 16:9 screen until it is told the real size.
local function read_screen()
	if S.clock < (hud.screen_at or 0) then return end
	hud.screen_at = S.clock + 5
	local bw, bh = buffer.create(16), buffer.create(16)
	if not call("GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", bw, bh) then return end
	local w, h = buffer.readi32(bw, 0), buffer.readi32(bh, 0)
	if w >= 320 and w <= 16384 and h >= 200 and h <= 16384 then Draw.set_screen(w, h) end
end

local function draw_all(dt)
	if not drawable or S.clock < 2 then return end
	local v = view
	-- The library picks how to draw on its first frame. After that, idle frames cost nothing.
	-- The first pictures of a session are one speck: NVIDIA's driver can fall over a hundred new pieces at once (lib/patchbay_screen.luau).
	local way = Draw.backend()
	local gentle = way == nil or (way == "game" and not hud.text and hud.warmed < 16)
	if not gentle and (hud.text or not (v.active or v.jam or v.tags or #v.toasts > 0)) then return end
	Draw.begin_frame(dt)
	read_screen()
	if gentle then
		if way ~= nil then
			hud.warmed = hud.warmed + 1
			rect(0, 0, 2, 2, C.back, 0.02)
		end
		Draw.end_frame()
		return
	end
	if not hud.text and Keys.page ~= nil and not S.from_phone and Keys.full ~= nil and Keys.full(Draw) then
		Draw.end_frame()
		return
	end
	if not hud.text then
		local w, h = Draw.width(), 1080
		kite.tags.draw(w, h)
		-- The newest messages, as many as there is room for: every letter counts towards what the game can draw.
		local room = (v.card ~= nil or v.deck ~= nil or v.puzzle ~= nil) and 56 or 110
		for i = #v.toasts, 1, -1 do
			local t = v.toasts[i]
			room = room - #t.text
			if i == #v.toasts or (room > 0 and #v.toasts - i < 3) then
				strip(40, 484 - 32 * (#v.toasts - i), (t.bad and "! " or "> ") .. t.text, t.bad and C.bad or C.hot, t.alpha, 18)
			end
		end
		if v.jam and not v.active then kite.line(v) end
		if v.active then
			local on_phone = (v.deck ~= nil and v.deck.phone and not save.panel) or (v.puzzle ~= nil and v.puzzle.phone)
			if v.deck == nil and not on_phone then draw_status(v) end -- the app shows the same itself
			for _, m in ipairs(v.marks) do
				rect(m.x * w - 3, m.y * h - 3, 6, 6, m.person and C.text or C.hot, 0.8)
				if m.cam then rect(m.x * w - 9, m.y * h + 8, 18, 3, C.hot, 0.8) end -- a camera is underlined
			end
			if kite.state == "hover" then
				local sx, sy = project(kite.x, kite.y, kite.z + 0.25)
				-- Not where the target's window is.
				if sx ~= nil and (v.card == nil or sx * w < w - 510) then strip(sx * w - 20, sy * h - 24, "KITE", C.hot, 0.9, 13) end
			end
			local box_x, box_y = nil, nil
			if v.box ~= nil then box_x, box_y = draw_box(v.box, w, h, v.card ~= nil and v.card.id or nil) end
			if v.lock ~= nil then
				strip(w / 2 - wide(v.lock, 20) / 2, h * 0.4, v.lock, C.hot)
			elseif v.puzzle ~= nil and on_phone then
				draw_on_phone(w, h, function() lock.draw(v, APP_W, APP_H) end)
			elseif v.puzzle ~= nil then
				lock.draw(v, w, h)
			elseif v.deck ~= nil and on_phone then
				draw_on_phone(w, h, function(lean) App.draw(v, 0, 0, lean) end)
			elseif v.deck ~= nil then
				App.draw(v, w - APP_W - 60, h - APP_H - 40)
			elseif v.card ~= nil then
				draw_card(v.card, w, box_x, box_y)
			elseif S.scanning then
				window(w - 476, 300, 440, 66, "scan", "no target")
				text(w - 458, 340, "Aim at a person, car or camera", C.text, 0.9, 18)
				caret(w - 452 + wide("Aim at a person, car or camera", 18), 340, 18, C.text)
			end
			if v.mode == "cctv" and Cams.now ~= nil and not on_phone and v.puzzle == nil then
				Cams.draw({ rect = rect, strip = strip, wide = wide, hot = C.hot, ink = C.text, bad = C.bad, back = C.back, time = phone_time(),
					jump = ctl.pad and ctl.name("A") or ctl.say("run") }, w, h, v.card ~= nil or v.deck ~= nil)
			end
			if v.mode == "kite" and kite.state == "broken" then
				-- The picture breaks up.
				for i = 1, 14 do
					local k = math.floor(S.clock * 24) * 37 + i * 101
					rect(k * 7 % w, k * 13 % h, 120 + k % 460, 3 + k % 22, i % 3 == 0 and C.hot or C.back, 0.25 + (k % 5) * 0.12)
				end
				strip(w / 2 - wide("SIGNAL LOST", 40) / 2, h / 2 - 14, "SIGNAL LOST", C.bad, 1, 40)
			elseif v.mode == "kite" and v.card == nil and v.deck == nil then
				local f = S.fly
				-- A drone pilot's cross in the middle of the picture.
				for _, d in ipairs({ { -26, 0, 14, 2 }, { 12, 0, 14, 2 }, { 0, -26, 2, 14 }, { 0, 12, 2, 14 } }) do rect(w / 2 + d[1], h / 2 + d[2], d[3], d[4], C.hot, 0.8) end
				local line = math.floor(f.speed * 3.6) .. " km/h   " .. math.floor(math.max(0, f.up)) .. " m up   " .. math.floor(f.off) .. " of "
					.. TETHER .. " m out"
				strip(w / 2 - wide(line, 18) / 2, h - 108, line, C.text, 1, 18)
			end
			if v.mode ~= nil and v.card == nil and v.deck == nil and v.puzzle == nil and kite.state ~= "broken" then
				local line = ctl.hint(v.mode)
				strip(w / 2 - wide(line, 16) / 2, h - 70, line, C.hot, 1, 16)
			end
		end
	end
	Draw.end_frame()
end

-- Only counts frames, to tell whether VISE's overlay is really running.
vise.ui.on_hud(function()
	local w = vise.ui.viewport_size()
	if w > 0 then hud.frames = hud.frames + 1 end
end)

---------------------------------------------------------------- main loop

if can_see then
	Cams.start({ S = S, call = call, exists = exists, coords = coords, player = player, measure = ctl.measure, extent = ctl.extent, project = project,
		direction = direction, heading = heading_of, blocked = blocked, probe = probe, open = open_cam, sound = lock.sound, log = log, toast = toast, TETHER = TETHER, ctl = ctl,
		guard = wheel.guarded, save = save, write = write_save,
		pay = pay, drop = kite.drop_part, crowd = function(thing, most) return wheel.crowd(thing, nil, most, 1.2, 2.0) end,
		lock = function(title, level, kind, won, lost)
			if kind ~= nil then table.insert(lock.bag, kind) end -- the next one
			lock.open(title, level, won)
			if kind ~= nil and S.puzzle.code ~= nil then table.remove(lock.bag) end
			S.puzzle.on_lost = lost
		end,
		cars = function(x, y)
			local _, _, z = coords(player())
			return z ~= nil and area_cars(x, y, z) or {}
		end,
		press = function() return ctl.key(KEY.run) or ctl.hit("A") end,
		zoom = function() return clamp(axis(KEY.back, KEY.fwd) + ctl.stick("RT") - ctl.stick("LT"), -1, 1) end })
end

ctl.plain, ctl.text = function() return hud.text == true end, text
if can_app then
	App.start({ S = S, near = near, save = save, ctl = ctl, cool = cool, kite = kite, TOOLS = TOOLS, KEY = KEY, DIGITS = DIGITS, RADIUS = RADIUS, C = C, can_see = can_see,
		rect = rect, text = text, wide = wide, caret = caret, decode = decode, time = phone_time, image = drawable and Draw.image or nil,
		pictures = function(p) return p.key ~= nil and Draw.backend() ~= "overlay" end,
		sound = lock.sound, toast = toast, write_save = write_save, Keys = Keys, plain = function() return ctl.plain() or not can_set end, run = run_deck_hack, close = close_deck, phone_open = phone_open,
		tip = function(value, seconds) tip(value, seconds) end,
		counting = function() return folk.i ~= nil end,
		yaw = function()
			local _, _, _, _, yaw = eye()
			return yaw or 0
		end,
		launch = function()
			close_deck()
			toggle_kite()
		end,
		look = function(h, cam)
			if cool.busy(h) or cam == nil then return end
			if S.charge < h.cost then
				toast("Not enough charge", true)
				return
			end
			close_deck()
			if not Cams.open(cam) then return end
			cool.start(h)
			spend(h)
			add_trace(h.trace)
		end })
end

-- What the Kite carries: its jammer, and tags for people.
do
	local given = { S = S, KEY = KEY, ctl = ctl, kite = kite, call = call, blocked = blocked, exists = exists, coords = coords, player = player, eye = eye, direction = direction, area = area_people, who = profile,
		project = project, rect = rect, strip = strip, wide = wide, log = log, toast = toast, sound = lock.sound, cool = cool, spend = spend,
		people = near.folk,
		drone = function() return kite.state, kite.x, kite.y, kite.z end }
	kite.tags = { list = {}, run = function() end, draw = function() end, leave = function() end }
	for name, version in pairs({ jammer = 2, tags = 1 }) do
		local ok, tool = pcall(require, "patchbay_" .. name)
		if ok and tool.version == version then
			kite[name] = tool
			tool.start(given)
		else
			log("no " .. name .. ": lib/patchbay_" .. name .. ".luau is missing or another version")
		end
	end
end
kite.jam = function()
	if kite.jammer ~= nil then kite.jammer.toggle() end
end

-- Launches the Kite, goes back to the one that hangs in the air, or packs it up while it is flown.
toggle_kite = function()
	if S.mode == "kite" then return kite.home() end
	if S.mode ~= nil then
		close_cam()
		return
	end
	local me = player()
	if me == nil then return end
	if kite.lost then
		toast("No Kite: copy the whole lib folder", true)
		return
	end
	if S.clock < kite.ready_at then
		toast("Kite: ready in " .. math.ceil(kite.ready_at - S.clock) .. " s", true)
		return
	end
	if kite.state == "hover" then
		if kite.off() > kite.reach() then
			toast("The Kite is too far off", true)
		elseif open_cam("kite", kite.x, kite.y, kite.z, -0.1, kite.yaw) then
			kite.state = "fly"
		end
		return
	end
	kite.scrap()
	local x, y, z = coords(me)
	if x == nil then return end
	local h = heading_of(me)
	if open_cam("kite", x - math.sin(h) * 1.5, y + math.cos(h) * 1.5, z + 2.5, -0.1, h) then kite.launch(S.cx, S.cy, S.cz, h) end
end

-- Runs a part of the tick and logs it when it was slow enough to see, so that a stutter has a name.
local slow_parts = 0

local function timed(name, part, dt)
	if type(vise.perf) ~= "table" or slow_parts >= 8 then
		part(dt)
		return
	end
	local before = vise.perf.now_ms()
	part(dt)
	local took = vise.perf.now_ms() - before
	if took > 20 then
		slow_parts = slow_parts + 1
		local stage = ""
		if S.squads[1] ~= nil and S.squads[1].car ~= nil then stage = ", squad car: " .. S.squads[1].car.stage end
		log("slow moment: " .. name .. " took " .. math.floor(took) .. " ms" .. stage)
	end
end

-- What the buttons and keys do while no lock and no page for keys is open.
ctl.run_buttons = function(dt)
	if ctl.key(KEY.deck) or ctl.app_pressed() then
		ctl.after = 0.3
		if S.deck then
			close_deck()
		elseif phone_open() then
			open_deck(true)
		elseif hud.text or save.panel then
			open_deck(false)
		else
			toast("Take out your phone to open Patchbay")
		end
	end
	if ctl.key(KEY.kite) then toggle_kite() end
	if ctl.key(KEY.jam) and (S.mode == "kite" or (S.scanning and kite.state == "hover")) and not S.deck then kite.jam() end
	ctl.run_scanner()
	local was = S.scanning
	S.scanning = (ctl.scan or (vise.input.is_down(KEY.scan) and not save.tap_scan)) and not S.deck
	if S.scanning and not was then ctl.note("scanner opened") end
	if S.deck then
		App.run()
	elseif S.scanning then
		timed("scan", run_scan, dt)
	else
		S.targets, S.picked, S.scan_timer = {}, nil, 0
	end
end

vise.on_tick(function(dt)
	if not vise.native.available() or player() == nil then return end
	dt = clamp(dt, 0, 0.1)
	S.clock = S.clock + dt
	ctl.update(dt)
	S.charge = math.min(CHARGE, S.charge + dt * REFILL)
	S.trace = math.max(0, S.trace - dt * 1.5)
	for i = #S.toasts, 1, -1 do
		S.toasts[i].left = S.toasts[i].left - dt
		if S.toasts[i].left <= 0 then table.remove(S.toasts, i) end
	end
	timed("effects", run_effects, dt)
	run_stalled(dt)
	near.listen()
	timed("squads", run_squads, dt)
	timed("radio", run_radio, dt)
	S.car_timer = (S.car_timer or 0) - dt
	if S.car_timer <= 0 then
		S.car_timer = 0.5
		local car = my_car()
		if car ~= nil then
			S.last_car = car
			wheel.keep(car)
		end
	end

	if S.puzzle ~= nil then
		S.scanning = false
		local p = S.puzzle
		lock.run(dt)
		if S.puzzle == nil then
			claim(false)
			if p.back ~= nil and (not p.phone or phone_open()) then
				open_deck(p.phone)
				S.row = p.back
			end
		end
	else
		run_camera(dt)
		timed("phone tile", run_tile, dt)
		if Keys.door and can_app then ctl.open_door() end
		if Keys.page ~= nil then
			S.scanning, ctl.scan = false, false -- all presses are for the page: one of them may be the new key
			App.run()
		else
			ctl.run_buttons(dt)
		end
	end
	S.money_at = (S.money_at or 0) - dt
	if S.money_at <= 0 and (S.scanning or S.deck) then
		S.money_at = 2
		if buckme(0) ~= nil and save.credits > 0 and pay(save.credits) then
			toast("Your " .. save.credits .. " credits are now in BuckMe")
			save.credits = 0
			write_save()
		end
	end
	kite.guess()
	if kite.guessed and not kite.ready then kite.ready = kite.choose() end -- its parts are looked up before you need them
	kite.dress()
	kite.run(dt)
	if kite.jammer ~= nil then kite.jammer.run(S.clock) end
	kite.tags.run(S.clock)
	Cams.tend(dt)
	Keys.tend()
	tile.hold()
	ctl.quiet(dt)
	FONT.make(S.clock, log)
	if FONT.key ~= nil or FONT.make == nil or (FONT.fails or 3) >= 3 then App.make(S.clock, log) end
	build_view()
	timed("drawing", draw_all, dt)
	Screen.tend()
	run_text(dt)
end)

vise.on_unload(function(reason)
	-- A proper end of the session: whatever was being tried did no harm.
	for _, key in ipairs({ "roam_state", "alarm_state", "code_state", "disarm_state", "safe_state", "atm_state", "close_state", "screen_state" }) do
		if save[key] == "?" then save[key] = "" end
	end
	if save.cuff_state == "a?" or save.cuff_state == "b?" then save.cuff_state = string.sub(save.cuff_state, 1, 1) end
	write_save()
	if reason == "shutdown" or not vise.native.available() then return end
	-- Undo everything still running. Blasts still counting down are dropped.
	for _, e in ipairs(S.effects) do
		if e.undo then e.finish() end
	end
	for veh in pairs(stalled) do
		if exists(veh) then engine(veh, true) end
	end
	if S.dark then call("GRAPHICS::DISABLE_LODLIGHTS", "b->", false) end
	end_jam()
	close_cam()
	Cams.leave()
	if kite.jammer ~= nil then kite.jammer.stop(nil) end
	if hud.line ~= "" then pcall(vise.subtitle.clear) end
	kite.scrap()
	kite.tags.leave()
	close_deck()
	Keys.leave()
	for i = #S.squads, 1, -1 do dismiss(i) end
	if near.calm ~= nil then near.calm(near.kit, true) end
	wheel.clean()
	if cast ~= nil then run_leaving(true) end
	ctl.hush()
	drop_box()
	if area.set ~= nil then call("ITEMSETS::DESTROY_ITEMSET", "i32->", area.set) end
	if folk.set ~= nil then call("ITEMSETS::DESTROY_ITEMSET", "i32->", folk.set) end
	Screen.leave()
	if tile.id ~= nil then pcall(phone_api().app_remove, tile.id) end
	if tile.key ~= nil then pcall(vise.gameui.picture_release, tile.key) end
	if FONT.key ~= nil then pcall(vise.gameui.picture_release, FONT.key) end
	if App.key ~= nil then pcall(vise.gameui.picture_release, App.key) end
	S.effects = {}
end)

load_save()
Keys.load()
for key, what in pairs({ alarm_state = "a car alarm was tried", code_state = "a shop was looked for", disarm_state = "an alarm was switched off", safe_state = "a safe was opened", atm_state = "people ran to a cash machine", close_state = "the pause menu was closed", roam_state = "drivers were sent on their way" }) do
	if save[key] == "?" then
		save[key] = "none"
		log("the game went down while " .. what .. ", so that stays off")
		write_save()
	end
end
if save.screen_state == "?" then
	save.screen_state, save.phone_screen = "", false
	log("the game went down as the app came up on the phone, so it is drawn over the phone from now on")
	toast("App drawn over the phone: safer after that crash")
	write_save()
end
S.charge = CHARGE
log("0.71.3 loaded; " .. (save.tap_scan and "tap " or "hold ") .. ctl.say("scan") .. " or press " .. ctl.scan_names() .. " to scan, open the app on the phone")
