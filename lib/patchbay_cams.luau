-- The security cameras of the city, for Patchbay. This file belongs in scripts/lib. Original code, no game files.
--
-- Finds the cameras that hang around you, by looking for them, shows what they see, and jumps from one to the next. The dashcam of a car is a
-- camera too, one that moves. patchbay.luau hands in what this needs to reach the game: see Cams.start.

local Cams = { first_version = 25, all = {}, count = 0, marks = {}, now = nil, pick = nil, fov = 60, static = 0, WIDE = 60, CLOSE = 12 }
local PI = math.pi
local kit = nil
-- The safes are found the same way, and share the talk with the shops (lib/patchbay_safes.luau). Without that file there are none.
local safe_file, Safes = pcall(require, "patchbay_safes")
if not safe_file or Safes.version ~= 1 then safe_file, Safes = false, nil end
-- And so are the cash machines (lib/patchbay_atms.luau).
local atm_file, Atms = pcall(require, "patchbay_atms")
if not atm_file or Atms.version ~= 1 then atm_file, Atms = false, nil end

-- The game's own models, by name from the catalogues in VISE's menu and ViceMenu. On a pole the camera is at the top.
Cams.NAMES = {
	"prop_am_cctv_camera_01a", "prop_am_cctv_camera_01b", "prop_am_cctv_camera_02a", "prop_am_cctv_camera_03a", "prop_am_cctv_camera_04a",
	"prop_am_cctv_camera_04b", "prop_am_cctv_camera_05a", "prop_am_cctv_camera_06a", "prop_am_cctv_camera_07a", "prop_am_cctv_camera_07b", "prop_am_cctv_camera_07c",
	"prop_am_cctv_camera_08a", "prop_am_cctv_camera_09a", "prop_am_cctv_camera_10a", "prop_am_cctv_camera_12a",
	"prop_am_cctv_camera_residential_01a", "prop_am_cctv_camprison_01a", "prop_am_cctv_pole_01a", "prop_am_cctv_pole_02a", "prop_am_cctv_pole_03a", "prop_am_cctv_pole_03b", "prop_am_cctv_pole_04a", "prop_am_cctv_pole_06a", "prop_am_cctv_pole_07a",
}
local MODELS, BY_KEY = {}, {}
local PANEL = "prop_am_alarm_keypad_01a" -- see "alarm panels"

local function prepare()
	for i = #MODELS + 1, #Cams.NAMES do
		local name = Cams.NAMES[i]
		MODELS[i] = { name = name, key = vise.mm3_64(name), pole = string.find(name, "_pole_", 1, true) ~= nil }
		BY_KEY[MODELS[i].key] = MODELS[i]
		if i == 1 then
			BY_KEY[vise.mm3_64(PANEL)] = { name = PANEL, panel = true }
			for _, m in ipairs(safe_file and Safes.MODELS or {}) do BY_KEY[vise.mm3_64(m.name)] = { name = m.name, safe = m } end
			for _, m in ipairs(atm_file and Atms.MODELS or {}) do BY_KEY[vise.mm3_64(m.name)] = { name = m.name, atm = m } end
		end
	end
end

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

-- Four digits that are always the same for the same thing.
Cams.tag = function(value)
	local id, out, digits = 0, "", "0123456789ABCDEF"
	for i = 1, #value do id = (id * 31 + string.byte(value, i)) % 65536 end
	for _ = 1, 4 do
		out, id = string.sub(digits, id % 16 + 1, id % 16 + 1) .. out, math.floor(id / 16)
	end
	return out
end

-- given: S, the mod's state; call, exists, coords, player, measure, project, direction and heading, its ways to ask the game;
-- blocked, whether something is between two points; probe, what is there and where; cars, those around a point; open and close, its camera; press and
-- zoom, your buttons; sound, log and toast, its ways to tell you; guard, whether something no other mod is seen to do may be tried, by the name it is kept under; save and
-- write, its settings; TETHER, how far from you a camera may be.
Cams.start = function(given)
	kit = given
	Cams.listen()
	if atm_file then Atms.start(kit, Cams.tag, Cams.frame) else kit.log("no cash machines: lib/patchbay_atms.luau is missing or another version") end
	if safe_file then Safes.start(kit, Cams.shops()) else kit.log("no safes: lib/patchbay_safes.luau is missing or another version") end
end

-- Where a safe or a cash machine begins and ends, for the frame around it, and its middle, which is what you aim at: they stand on their origin. And that it was
-- just seen, as what is in plain sight goes before a car behind the wall.
Cams.frame = function(p, name, hz)
	p.seen = kit.S.clock
	if p.mid ~= nil then return end
	p.least, p.most = kit.extent(vise.mm3_64(name))
	p.mid = p.least ~= nil and p.z + (p.least[3] + p.most[3]) / 2 or hz
end

-- The list of the scanner. trace: what a hack adds to the police trace.
-- There was a "Disable" too, from 0.35.0 to 0.45.0. It is out: what records you is the shop, not its cameras, and to keep the shop quiet took
-- things that got in the way of its doors.
Cams.hacks = {
	{ id = "look", name = "Look through", about = "See through it, and jump on from there", cost = 1, trace = 3,
		run = function(t) return Cams.open(t.cam) end },
}

---------------------------------------------------------------- alarm panels

-- The small box with buttons on the wall of a shop's back room, "Disarm Security" to the game. What the game does there is done by the game
-- itself and not by one of its scripts: twelve calls for shops were listened to while one was pressed by hand (2026-12-23) and none was made. But
-- 0.8 s after the press the shop put the mark 28 on them.
-- What was tried since: 0.47.0 to 0.49.0 stood you in front of it and had Y pressed by a second controller. The game never felt that press, and being
-- moved about spoiled the fun, so nobody is moved any more. 0.50.0 sent 120 likely events to the devices of the shop: none did it.
-- Then patchbay-panel.asi compared the shop before and after a press by hand (2026-12-24): a flag of the shop, and all its devices of kind 0 switched off.
-- To set the mark alone does nothing (0.55.0), so the plugin makes the same changes, wherever you stand. With 0.56.0 neither the police nor the sign of
-- the cameras came in a robbery (2026-12-24): the devices are the shop's cameras. With 0.59.0 the alarm went off all the same in another shop: the
-- panel itself has to be switched off too.
Cams.panels = {}
local REACH, OFF_MARK = 40, 28

-- What the helper last said. On the way: "listening", "ready". At the end: "off" when it is off and stayed so for a moment, or why not: "none", "blind",
-- "failed"; "told" when it has said where the devices of a shop are. An order reaches it a turn or more later, not at once.
local helper, spots = nil, {}
local function ask(what, value) pcall(function() vise.events.emit("patchbay.alarm." .. what, value) end) end
Cams.listen = function()
	pcall(function() vise.events.on("patchbay.alarm.state", function(answer) helper = answer end) end)
	pcall(function() vise.events.on("patchbay.alarm.spot", function(text)
		local list = {}
		for word in string.gmatch(tostring(text), "%S+") do table.insert(list, tonumber(word)) end
		if #list == 4 and #spots < 40 then table.insert(spots, { panel = list[1] == 1, x = list[2], y = list[3], z = list[4] }) end
	end) end)
end

-- A panel is found by sight, as the cameras are. A list of all things around you, walls or not, was tried in 0.47.0: with it the lists of the cars
-- and the people stayed empty in the game, and it found nothing itself. So each panel that was seen once is kept, with the last bit of the way
-- your eye had to it. Along that a ray finds it again, from wherever you are, also behind walls and in another session. Since 0.58.0 nobody has to see
-- it first: see "looking it up".
local known = { loaded = false, at = 0, i = 0, notes = 0 }

local function load_panels()
	if known.loaded then return end
	known.loaded = true
	for _, p in ipairs(kit.save.panels) do
		if type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" and type(p.sx) == "number" and type(p.sy) == "number" and type(p.sz) == "number" then
			table.insert(Cams.panels, { x = p.x, y = p.y, z = p.z, sx = p.sx, sy = p.sy, sz = p.sz, id = Cams.tag(math.floor(p.x) .. ":" .. math.floor(p.y)) })
		end
	end
end

-- ent was hit at hx, hy, hz by a ray that went along dx, dy, dz.
local function note_panel(ent, hx, hy, hz, dx, dy, dz, how)
	load_panels()
	local p = nil
	for _, it in ipairs(Cams.panels) do
		if math.abs(it.x - hx) < 0.6 and math.abs(it.y - hy) < 0.6 and math.abs(it.z - hz) < 0.6 then p = it end
	end
	if p == nil then
		-- Its middle, if that is where the game says it is.
		local x, y, z = kit.coords(ent)
		if x == nil or math.abs(x - hx) + math.abs(y - hy) + math.abs(z - hz) > 0.4 then x, y, z = hx, hy, hz end
		p = { x = x, y = y, z = z, sx = hx - dx * 0.5, sy = hy - dy * 0.5, sz = hz - dz * 0.5 }
		if #kit.save.panels >= 60 then table.remove(kit.save.panels, 1) end
		table.insert(kit.save.panels, { x = p.x, y = p.y, z = p.z, sx = p.sx, sy = p.sy, sz = p.sz })
		kit.write()
		p.id = Cams.tag(math.floor(p.x) .. ":" .. math.floor(p.y))
		table.insert(Cams.panels, p)
		kit.log("panel: " .. p.id .. " " .. (how or "seen") .. ", kept, " .. #kit.save.panels .. " in all")
	end
	p.ent, p.seen = ent, kit.S.clock
end

-- Looks for the kept ones near you again, one at a time.
Cams.recall = function(x, y)
	load_panels()
	if #Cams.panels == 0 or kit.S.clock < known.at then return end
	known.at = kit.S.clock + 0.1
	local p, far = nil, 0
	for _ = 1, math.min(12, #Cams.panels) do
		known.i = known.i % #Cams.panels + 1
		local it = Cams.panels[known.i]
		far = (it.x - x) * (it.x - x) + (it.y - y) * (it.y - y)
		if far > 150 * 150 then it.ent, it.off = nil, it.ours and it.off or nil end -- by then the shop has forgotten too; ours: see "complete"
		if far < 60 * 60 then
			p = it
			break
		end
	end
	if p == nil or (p.ent ~= nil and kit.exists(p.ent)) then return end
	p.ent = nil
	local hit, ent = kit.probe(p.sx, p.sy, p.sz, p.sx + (p.x - p.sx) * 1.3, p.sy + (p.y - p.sy) * 1.3, p.sz + (p.z - p.sz) * 1.3, 4)
	if not hit or not kit.exists(ent) then return end
	local ok, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
	if not ok or model ~= vise.mm3_64(PANEL) then return end
	p.ent = ent
	known.notes = known.notes + 1
	if known.notes <= 12 then kit.log("panel: " .. p.id .. " found again, " .. math.floor(math.sqrt(far)) .. " m away") end
end

-- What the shop marks you with, as text and as one number.
local function all_marks(me, site)
	local text, sum, value = "", 0, 1
	for bit = 0, 31 do
		local ok, yes = kit.call("SCRIPT::_HAS_PED_ROBBERY_SITE_FLAG", "h,u32,i32->b", me, site, bit)
		if ok and yes == true then text, sum = text .. " " .. bit, sum + value end
		value = value * 2
	end
	return text == "" and " none" or text, sum
end

local function is_off(me, site)
	local ok, yes = kit.call("SCRIPT::_HAS_PED_ROBBERY_SITE_FLAG", "h,u32,i32->b", me, site, OFF_MARK)
	return ok and yes == true
end

local function shop_of(p)
	local ok, site = kit.call("SCRIPT::_GET_NEAREST_ROBBERY_SITE", "v3,f32,b,b->u32", p.x, p.y, p.z, 40.0, false, false)
	return ok and type(site) == "number" and site ~= 0 and site or nil
end

local function count_of(site, kind)
	local ok, n = kit.call("SCRIPT::_GET_ENTITY_FIXTURE_TYPE_COUNT", "u32,i32->i32", site, kind)
	return ok and type(n) == "number" and n or 0
end

-- How the helper gets to know where the shop is: an event that nothing listens to is sent to a device or two, and it sees them go by with the shop. First
-- it is told which numbers will come, and only when it says that it listens they are sent. 1 is the safe, that is left out. Those of which there are one
-- or two come first: they are the ones that got such events in the real game before.
local function announce(site)
	local out, more = {}, {}
	for kind = 2, 8 do
		local n = count_of(site, kind)
		if n > 0 then table.insert(n <= 2 and out or more, { kind = kind, code = vise.joaat("patchbay_probe_" .. kind) }) end
	end
	if #out == 0 then out = more end
	while #out > 3 do table.remove(out) end
	helper = nil
	ask("shop", site)
	for _, d in ipairs(out) do ask("device", d.code) end
	ask("listen")
	return out
end

local function send_events(site, devices, me)
	for _, d in ipairs(devices) do kit.call("SCRIPT::_TRIGGER_ROBBERY_ITEM_EVENT", "u32,i32,i32,h,u32->", site, d.kind, 0, me, d.code) end
end

local function all_devices(site)
	local all = 0
	for kind = 0, 16 do all = all + count_of(site, kind) end
	return all
end

-- Looking it up: near a shop whose panel is not known yet, while the scanner is open, the helper says where the shop's devices are, the panel first. There
-- short rays look for the thing itself, from all around and at a few heights, as the shop only knows the spot on the floor. So it is a target through
-- walls before anybody has seen it. If the shop is not there yet, because it is only made when you come closer, it is tried again.
local HEIGHTS = { 1.13, 1.0, 1.26, 0.87, 1.4, 0, 0.13 }
local look_up = { at = 0, step = nil, site = nil, t = 0, i = 0, tries = {}, done = {} }

local function end_look_up(why)
	if why ~= nil then
		look_up.tries[look_up.site] = (look_up.tries[look_up.site] or 0) + 1
		if look_up.tries[look_up.site] == 1 then kit.log("panel: shop " .. look_up.site .. ", not found yet: " .. why) end
		look_up.at = kit.S.clock + 4
	end
	look_up.step = nil
end

local function tend_look_up(dt)
	local L = look_up
	if not kit.S.scanning then
		L.step = nil
		return
	end
	local me = kit.player()
	if L.step == nil then
		if kit.S.clock < L.at then return end
		L.at = kit.S.clock + 1
		local x, y, z = kit.coords(me)
		if x == nil then return end
		local site = shop_of({ x = x, y = y, z = z })
		if site == nil or L.done[site] or (L.tries[site] or 0) >= 8 then return end
		load_panels()
		for _, p in ipairs(Cams.panels) do
			if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) < 80 * 80 then
				p.site = p.site or shop_of(p)
				if p.site == site then L.done[site] = true end
			end
		end
		if L.done[site] or not kit.guard("code_state") then return end
		spots = {}
		L.site, L.step, L.t, L.i, L.found, L.shown, L.asked, L.devices = site, "ask", 0, 0, false, false, false, announce(site)
		return
	end
	L.t = L.t + dt
	if L.step == "ask" then
		if helper == "listening" and not L.shown then
			L.shown = true
			send_events(L.site, L.devices, me)
		elseif helper == "ready" and not L.asked then
			L.asked = true
			ask("where", all_devices(L.site))
		elseif helper == "told" then
			L.step = "rays"
			if #spots == 0 then end_look_up("the helper knows of no devices") end
		elseif helper == "none" or L.t > (helper == nil and 1.5 or 4) then
			L.tries[L.site] = helper == nil and 99 or L.tries[L.site]
			end_look_up("no answer, " .. tostring(helper))
		elseif helper == "blind" then
			end_look_up("blind")
		end
		return
	end
	-- Eight rays a tick. Once a panel was found where one should be, the other devices are not looked at.
	for _ = 1, 8 do
		local n = math.floor(L.i / (8 * #HEIGHTS)) + 1
		local s = spots[n]
		if s == nil or L.found and not s.panel then
			if L.found then
				L.done[L.site] = true
				return end_look_up(nil)
			end
			return end_look_up("not at any of " .. #spots .. " spots")
		end
		local dx, dy = kit.direction(0, (L.i % 8) * PI / 4)
		local z = s.z + HEIGHTS[math.floor(L.i / 8) % #HEIGHTS + 1]
		L.i = L.i + 1
		local hit, ent, hx, hy, hz = kit.probe(s.x + dx * 0.9, s.y + dy * 0.9, z, s.x - dx * 0.25, s.y - dy * 0.25, z, 4)
		if hit and ent ~= nil and kit.exists(ent) then
			local ok, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
			if ok and model == vise.mm3_64(PANEL) then
				note_panel(ent, hx, hy, hz, -dx, -dy, 0, s.panel and "looked up" or "looked up at another device")
				L.found, L.i = true, n * 8 * #HEIGHTS -- the next spot
			end
		end
	end
end

local HACK = { id = "disarm", name = "Disarm alarm", cost = 2, trace = 6, only = function(t) return not t.cam.off and t.cam.title == nil end }
local ABOUT = "Turns the shop's alarm and cameras off"
HACK.about = ABOUT
-- One that is off stays a target close by, so that you see that it is.
Cams.panel_hacks = { HACK, { id = "disarmed", name = "Alarm is off", about = "Nothing left to do here", cost = 0, trace = 0, only = function(t) return t.cam.off == true end,
	run = function()
		kit.toast("This alarm is off already", true)
		return false
	end } }
for _, h in ipairs(safe_file and Safes.hacks or {}) do table.insert(Cams.panel_hacks, h) end
for _, h in ipairs(atm_file and Atms.hacks or {}) do table.insert(Cams.panel_hacks, h) end
Cams.shown = function(p)
	if not p.off then return true end
	local x, y = kit.coords(kit.player())
	return x ~= nil and (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) < 10 * 10
end

-- What there is to choose from: panels, safes and cash machines.
Cams.things = function()
	local out = {}
	for _, p in ipairs(Cams.panels) do
		if Cams.shown(p) then table.insert(out, p) end
	end
	if safe_file then Safes.shown(out) end
	if atm_file then Atms.shown(out) end
	return out
end

local job = nil -- while one is being switched off
Cams.shops = function()
	return { of = shop_of, count = count_of, announce = announce, send = send_events, ask = ask, devices = all_devices, marks = all_marks, tag = Cams.tag, frame = Cams.frame, helper = function() return helper end,
		busy = function() return job ~= nil end }
end

local function finish(text, bad)
	if job == nil then return end
	if job.silent then
		if bad then kit.log("panel: " .. job.p.id .. ", not completed: " .. tostring(text)) end
		ask("stop")
		job = nil
		return
	end
	if bad then kit.S.charge = kit.S.charge + HACK.cost end
	if text ~= nil then kit.toast(bad and text .. ", charge returned" or text, bad) end
	ask("stop")
	job, HACK.about, HACK.busy = nil, ABOUT, false
end

local function begin(p, me, site, silent)
	look_up.step = nil -- one at a time
	job = { p = p, me = me, site = site, silent = silent, t = 0, shown = false, sent = false, devices = announce(site) }
end

HACK.run = function(t)
	if safe_file and Safes.job ~= nil then return false end
	if job ~= nil then
		if not job.silent then return false end
		finish("something else first", true)
	end
	local p, me = t.cam, kit.player()
	local x, y = kit.coords(me)
	if x == nil then return false end
	local far, site, why = math.sqrt((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)), shop_of(p), nil
	if far > REACH then why = "Too far: get within " .. REACH .. " m"
	elseif site == nil then why = "No shop belongs to this one"
	elseif is_off(me, site) then
		p.off, why = true, "This alarm is off already"
	else
		if not (kit.guard("code_state") and kit.guard("disarm_state")) then why = "Off since it took the game down" end
	end
	if why ~= nil then
		kit.toast(why, true)
		kit.log("panel: " .. p.id .. ", " .. why)
		return false
	end
	kit.log("panel: " .. p.id .. ", " .. math.floor(far) .. " m away, shop " .. site .. ", marks" .. all_marks(me, site))
	begin(p, me, site, false)
	HACK.busy, HACK.about = true, "Getting into the shop" -- busy: the scanner shows this instead of when it can be used again
	return true
end

local WHY = { none = "Needs the new patchbay-panel.asi", blind = "I cannot get into this shop", failed = "It did not work here" }

local function tend_job(dt)
	local me, site = job.me, job.site
	job.t = job.t + dt
	if kit.player() ~= me or not kit.exists(me) then return finish("Signal lost", true) end
	local ok, dead = kit.call("ENTITY::IS_ENTITY_DEAD", "h->b", me)
	if ok and dead == true then return finish("Signal lost", true) end
	if helper == "listening" and not job.shown then
		job.shown = true
		send_events(site, job.devices, me)
	elseif helper == "ready" and not job.sent then
		job.sent = true
		if not job.silent then HACK.about = "Switching it off" end
		local _, sum = all_marks(me, site)
		ask("off", sum .. " " .. count_of(site, 0) .. " " .. all_devices(site))
	elseif helper == "off" then
		kit.log("panel: " .. job.p.id .. (job.silent and " completed inside, marks" or " is off, marks") .. all_marks(me, site))
		job.p.off, job.p.ours = true, true
		if not job.silent then kit.sound("won") end
		finish("Alarm and cameras off", false)
	elseif WHY[helper] ~= nil or job.t > (helper == nil and 1.5 or 8) then
		kit.log("panel: " .. job.p.id .. " stays on: " .. tostring(helper) .. " after " .. math.floor(job.t * 10) / 10 .. " s, marks" .. all_marks(me, site))
		finish(WHY[helper] or helper == nil and WHY.none or WHY.failed, true)
	end
end

-- What was switched off from the street is only half done: the shop did not know you yet, so it could not be marked that it was you, and the player still had
-- to press the panel inside (2026-12-24). As soon as the shop knows you, the rest is done, without a word. When you are far away the helper lets it go.
local function complete(x, y, me)
	for _, p in ipairs(Cams.panels) do
		if p.ours then
			local far = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)
			if far > 150 * 150 then
				p.ours, p.off, p.tries = nil, nil, nil
				ask("release")
			elseif far < REACH * REACH and (p.tries or 0) < 6 and kit.S.clock >= (p.next or 0) then
				local site = shop_of(p)
				local _, sum = "", 0
				if site ~= nil then _, sum = all_marks(me, site) end
				if sum > 0 and not is_off(me, site) then
					p.tries, p.next = (p.tries or 0) + 1, kit.S.clock + 4
					return begin(p, me, site, true)
				end
			end
		end
	end
end

-- Now and then while you are within 12 m of a panel: whether it was switched off by hand, and in the log what the shop marks you with.
local watch = { at = 0, last = nil, told = 0 }
Cams.tend = function(dt)
	if atm_file then Atms.tend(dt) end
	if job ~= nil then return tend_job(dt) end
	if safe_file and Safes.job ~= nil then
		look_up.step = nil
		return Safes.tend(dt)
	end
	tend_look_up(dt)
	if kit.S.clock < watch.at then return end
	watch.at = kit.S.clock + 0.5
	load_panels()
	if #Cams.panels == 0 then return end
	local me, near = kit.player(), nil
	local x, y = kit.coords(me)
	if x == nil then return end
	complete(x, y, me)
	if job ~= nil then return end
	for _, p in ipairs(Cams.panels) do
		if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) < 12 * 12 then near = p end
	end
	local site = near ~= nil and shop_of(near) or nil
	if site == nil then
		watch.last = nil
		return
	end
	if is_off(me, site) then near.off = true end
	local text = all_marks(me, site)
	if text ~= watch.last and watch.told < 40 then
		watch.told = watch.told + 1
		kit.log("panel: near " .. near.id .. ", marks" .. text)
	end
	watch.last = text
end

Cams.leave = function()
	finish(nil, false)
	if safe_file then Safes.leave() end
	if atm_file then Atms.leave() end
end

---------------------------------------------------------------- finding them by asking

-- In the game this has not found a single camera yet: see "by sight" below. It is kept for places where it does.
-- The game only tells the nearest one of a model around a point. So first it is asked for the whole circle, which
-- shows what models there are at all, and then for those at points all over it. A few questions a tick.
local REACH = 110
local SPOTS = {}
for i = 0, 5 do table.insert(SPOTS, { math.cos(i * PI / 3) * 45, math.sin(i * PI / 3) * 45, 42 }) end
for i = 0, 11 do table.insert(SPOTS, { math.cos(i * PI / 6) * 88, math.sin(i * PI / 6) * 88, 40 }) end
local scan = { at = -99, x = 0, y = 0, z = 0, i = nil, spot = 0, here = {}, empty = 0 }

-- hx, hy, hz: where it was hit by a ray. That is on the camera itself, while its origin may be up in the ceiling.
local function note(ent, model, hx, hy, hz)
	local x, y, z = kit.coords(ent)
	if x == nil then return nil end
	local key = math.floor(x + 0.5) .. ":" .. math.floor(y + 0.5) .. ":" .. math.floor(z + 0.5)
	local c = Cams.all[key]
	if c == nil then
		local up = 0
		if model.pole then
			local _, _, high = kit.measure(model.key)
			up = math.max(0, (high or 4.8) - 0.3)
		end
		c = { x = x, y = y, z = z + up, id = Cams.tag(key) }
		if hx ~= nil and not model.pole then c.x, c.y, c.z = hx, hy, hz end
		Cams.all[key], Cams.count = c, Cams.count + 1
	end
	c.ent = ent -- the game may have made it anew
	return c
end

local function swept()
	scan.i, scan.at = nil, kit.S.clock
	for key, c in pairs(Cams.all) do
		local d = (c.x - scan.x) * (c.x - scan.x) + (c.y - scan.y) * (c.y - scan.y)
		-- Far away, or broken off.
		if d > 300 * 300 or (d < 60 * 60 and not kit.exists(c.ent)) then
			Cams.all[key], Cams.count = nil, Cams.count - 1
		end
	end
	if #scan.here > 0 and not scan.told then
		scan.told = true
		local names = ""
		for i, model in ipairs(scan.here) do
			if i <= 4 then names = names .. " " .. string.sub(model.name, 14) end
		end
		kit.log("cameras: " .. Cams.count .. " around you," .. names)
	elseif #scan.here == 0 and not scan.told then
		local px, py = scan.px, scan.py
		if px == nil or (px - scan.x) * (px - scan.x) + (py - scan.y) * (py - scan.y) > 60 * 60 then
			scan.px, scan.py, scan.empty = scan.x, scan.y, scan.empty + 1
			if scan.empty == 5 then kit.log("cameras: the game names none of " .. #MODELS .. " models in 5 places") end
		end
	end
end

-- Looks around a point, a bit further each time it is called.
Cams.sweep = function(x, y, z)
	prepare()
	if scan.i == nil then
		local moved = (x - scan.x) * (x - scan.x) + (y - scan.y) * (y - scan.y) > 15 * 15
		if kit.S.clock - scan.at < (moved and 0.5 or 5) then return end
		scan.x, scan.y, scan.z, scan.i, scan.spot, scan.here = x, y, z, 1, 0, {}
	end
	for _ = 1, 16 do
		local spot, all = SPOTS[scan.spot], scan.spot == 0
		local model = all and MODELS[scan.i] or scan.here[scan.i]
		if all and scan.i > #MODELS then model = nil end
		if model == nil then
			scan.spot, scan.i = scan.spot + 1, 1
			if #scan.here == 0 or SPOTS[scan.spot] == nil then return swept() end
		else
			scan.i = scan.i + 1
			local ok, ent = kit.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", scan.x + (all and 0 or spot[1]),
				scan.y + (all and 0 or spot[2]), scan.z, all and REACH or spot[3], model.key, "0x0000000000000000", false)
			if ok and kit.exists(ent) then
				if all then table.insert(scan.here, model) end
				note(ent, model)
			end
		end
	end
end

---------------------------------------------------------------- finding them by sight

-- What belongs to the map itself is not found by the question above: VICEHUSTLING's mod had the right door on its list and still
-- found it only with rays (seen in its saved doors, 2026-12-23), and no camera ever turned up here. But whatever a ray hits can be
-- asked for its model. So rays go out from your eye: one down the middle of the picture, four close around it, where you aim, five
-- all over it, and one all around. In a shop the camera under the ceiling is found in a second or two, further off by aiming at it.
Cams.SIGHT = 120 -- metres
-- How far from the middle each ray goes at most, in radians. The last one goes all around.
local CONES = { 0, 0.02, 0.02, 0.07, 0.07, 0.5, 0.5, 0.5, 0.5, 0.5, -1 }
local rays = { n = 0, tick = 0, each = #CONES, turn = {}, hits = 0, things = 0, cams = 0, odd = 0, told = {}, seen = {}, count = 0, slow = 0 }

-- What is hit is asked only once: a camera's model from the list, the number of any other, or false for a wall.
local function what_is(ent)
	local known = rays.seen[ent]
	if known ~= nil then return known end
	if rays.count >= 400 then rays.seen, rays.count = {}, 0 end
	rays.count, rays.things, known = rays.count + 1, rays.things + 1, false
	if kit.exists(ent) then
		local ok, thing = kit.call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
		if ok and thing == true then
			local ok2, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
			if ok2 and type(model) == "string" then known = BY_KEY[model] or model end
		end
	end
	rays.seen[ent] = known
	return known
end

-- Something small, high up, that you aim at and that is no camera the mod knows: vise.log gets its number, so that it can be added.
local function odd_one(key, hz)
	local _, _, z = kit.coords(kit.player())
	if rays.odd >= 12 or rays.told[key] or z == nil or hz < z + 1 then return end
	rays.told[key] = true
	local w, l, h = kit.measure(key)
	if w == nil or w > 1.2 or l > 1.2 or h > 1.2 then return end
	rays.odd = rays.odd + 1
	kit.log("cameras: you aimed at something small up high, model " .. key .. ", " .. math.floor(w * 100) .. " x " .. math.floor(l * 100) .. " x "
		.. math.floor(h * 100) .. " cm")
end

Cams.look = function(x, y, z, pitch, yaw)
	if kit.probe == nil or x == nil then return end
	prepare()
	local before = type(vise.perf) == "table" and vise.perf.now_ms() or nil
	rays.tick = rays.tick + 1
	for i = 1, rays.each do
		rays.n = rays.n + 1
		-- Two numbers that fill a square evenly, and with it the circle. That takes a count of its own for each circle, and two
		-- numbers that have nothing to do with each other: otherwise the rays keep to a few lines and miss what is between them.
		local cone = CONES[i]
		local n = (rays.turn[cone] or 0) + 1
		rays.turn[cone] = n
		local turn, part = n * 0.7548776662 % 1 * 2 * PI, n * 0.5698402910 % 1
		local off = cone * math.sqrt(part)
		local dx, dy, dz
		if cone < 0 then
			dx, dy, dz = kit.direction(part * 1.2 - 0.1, turn)
		else
			dx, dy, dz = kit.direction(pitch + math.sin(turn) * off, yaw + math.cos(turn) * off / math.max(0.3, math.cos(pitch)))
		end
		-- Every other tick through windows.
		local hit, ent, hx, hy, hz = kit.probe(x + dx * 0.6, y + dy * 0.6, z + dz * 0.6, x + dx * Cams.SIGHT, y + dy * Cams.SIGHT, z + dz * Cams.SIGHT,
			rays.tick % 2 == 0 and 7 or 0)
		if hit then
			rays.hits = rays.hits + 1
			if vise.native.handle_valid(ent) then
				local model = what_is(ent)
				if type(model) == "table" and model.panel then
					note_panel(ent, hx, hy, hz, dx, dy, dz)
				elseif type(model) == "table" and model.atm then
					Atms.note(ent, model.atm, hz, dx, dy)
				elseif type(model) == "table" and model.safe then
					Safes.note(ent, model.safe, hx, hy, hz)
				elseif type(model) == "table" then
					local c = note(ent, model, hx, hy, hz)
					if c ~= nil then
						c.seen, c.hx, c.hy, c.hz, c.dx, c.dy, c.dz = kit.S.clock, hx, hy, hz, dx, dy, dz
						if not c.told and rays.cams < 8 then
							rays.cams = rays.cams + 1
							kit.log("cameras: seen " .. string.sub(model.name, 14) .. ", " .. math.floor(math.sqrt((hx - x) * (hx - x) + (hy - y) * (hy - y))) .. " m away")
						end
						c.told = true
					end
				elseif model and i == 1 then
					odd_one(model, hz)
					if safe_file then Safes.odd(model, hx, hy, hz) end
				end
			end
		end
	end
	if rays.tick == 200 or rays.tick == 2000 then
		kit.log("cameras: " .. rays.n .. " rays, " .. rays.hits .. " hit something, " .. rays.things .. " things, " .. Cams.count .. " cameras")
	end
	-- Never more than the picture can spare.
	if before ~= nil and vise.perf.now_ms() - before > 2 then
		rays.slow = rays.slow + 1
		if rays.slow % 5 == 0 and rays.each > 4 then rays.each = rays.each - 1 end
	end
end

-- How many there are within reach of a point, and the nearest.
Cams.around = function(x, y, reach)
	local n, best, least = 0, nil, reach * reach
	for _, c in pairs(Cams.all) do
		local d = (c.x - x) * (c.x - x) + (c.y - y) * (c.y - y)
		if d < reach * reach then
			n = n + 1
			if d < least then best, least = c, d end
		end
	end
	return n, best
end

---------------------------------------------------------------- looking through one

-- Nothing says which way a camera points. It looks where there is most to see, and if there is a wall right behind it,
-- it cannot turn all the way round.
local function aim(c)
	if c.yaw ~= nil then return end
	local sx, sy, shut = 0, 0, 0
	for i = 0, 11 do
		local dx, dy = kit.direction(0, i * PI / 6)
		local far = 0
		for _, reach in ipairs({ 2, 8, 25 }) do
			if kit.blocked(c.x + dx * 0.5, c.y + dy * 0.5, c.z, c.x + dx * reach, c.y + dy * reach, c.z - reach * 0.1) then break end
			far = reach
		end
		if far == 0 then shut = shut + 1 end
		sx, sy = sx + dx * far, sy + dy * far
	end
	if sx * sx + sy * sy < 9 then
		-- The same on all sides: at you.
		local x, y = kit.coords(kit.player())
		sx, sy = (x or c.x) - c.x, (y or c.y + 1) - c.y
	end
	c.yaw, c.wall = math.atan2(-sx, sy) % (2 * PI), shut >= 3
	local dx, dy = kit.direction(0, c.yaw)
	c.ex, c.ey, c.ez = c.x + dx * 0.45, c.y + dy * 0.45, c.z - 0.1
end

-- Just above the bonnet, as the live view of a car.
local function dashcam(car)
	local x, y, z = kit.coords(car)
	if x == nil then return nil end
	local h = kit.heading(car)
	local dx, dy = kit.direction(0, h)
	return x + dx * 0.9, y + dy * 0.9, z + 1.3, h
end

local function zoom(fov)
	if fov == Cams.fov then return end
	Cams.fov = fov
	kit.call("CAMERA::SET_CAM_FOV", "i32,f32->", kit.S.cam, fov)
end

-- c: a camera of the list, or { ent = a car, car = true }. From one to the next the picture just jumps.
Cams.open = function(c)
	local S = kit.S
	local x, y, z, yaw, pitch = nil, nil, nil, nil, -0.05
	if c.car then
		x, y, z, yaw = dashcam(c.ent)
		if x == nil then return false end
	else
		aim(c)
		x, y, z, yaw, pitch = c.ex, c.ey, c.ez, c.yaw, -0.3
	end
	if S.mode ~= "cctv" then
		Cams.fov = Cams.WIDE
		if not kit.open("cctv", x, y, z, pitch, yaw) then return false end
	else
		S.cx, S.cy, S.cz, S.pitch, S.yaw, S.look = x, y, z, pitch, yaw, 0
		zoom(Cams.WIDE)
	end
	S.ride = c.car and c.ent or nil
	Cams.now, Cams.pick, Cams.marks, Cams.static, Cams.look_at = c, nil, {}, 0.35, 0
	kit.sound("turn")
	return true
end

-- The others that are in the picture. The one nearest to its middle can be jumped to.
local function look_for_more()
	local S = kit.S
	local dx, dy, dz = kit.direction(S.pitch, S.yaw)
	local mx, my = kit.coords(kit.player())
	local best, top = nil, 0.92 + 0.07 * (1 - Cams.fov / Cams.WIDE)
	local marks, first = {}, nil
	local function consider(c, x, y, z, reach, gain)
		local ox, oy, oz = x - S.cx, y - S.cy, z - S.cz
		local dist = math.sqrt(ox * ox + oy * oy + oz * oz)
		if dist < 3 or dist > reach then return end
		if mx ~= nil and (x - mx) * (x - mx) + (y - my) * (y - my) > kit.TETHER * kit.TETHER then return end
		local facing = (ox * dx + oy * dy + oz * dz) / dist
		if facing < 0.6 then return end
		local mark = { c = c, x = x, y = y, z = z }
		if facing + gain > top then
			-- The best so far makes room for a better one.
			if first ~= nil and #marks < 11 then table.insert(marks, first) end
			best, top, first, c.dist = c, facing + gain, mark, dist
		elseif #marks < 11 then
			table.insert(marks, mark)
		end
	end
	for _, c in pairs(Cams.all) do
		if c ~= Cams.now then consider(c, c.x, c.y, c.z, 130, 0.015) end
	end
	for _, car in ipairs(kit.cars(S.cx, S.cy)) do
		if car ~= S.ride then
			local x, y, z = kit.coords(car)
			if x ~= nil then consider({ ent = car, car = true }, x, y, z + 0.8, 70, 0) end
		end
	end
	table.insert(marks, first)
	Cams.pick, Cams.marks = best, marks
end

-- Once a tick while you look through one. busy: the scanner or the app has the buttons. Returns false when it is lost.
Cams.run = function(dt, busy)
	local S, c = kit.S, Cams.now
	Cams.static = math.max(0, Cams.static - dt)
	if c.car then
		local x, y, z, h = dashcam(c.ent)
		if x == nil then return false end
		S.cx, S.cy, S.cz, S.yaw = x, y, z, (h + S.look) % (2 * PI)
	elseif c.wall then
		S.look = clamp(S.look, -1.9, 1.9)
		S.yaw = (c.yaw + S.look) % (2 * PI)
	end
	Cams.sweep(S.cx, S.cy, S.cz)
	Cams.look(S.cx, S.cy, S.cz, S.pitch, S.yaw)
	if busy then
		Cams.pick, Cams.marks = nil, {}
		return true
	end
	local push = kit.zoom()
	if push ~= 0 then zoom(clamp(Cams.fov - push * 45 * dt, Cams.CLOSE, Cams.WIDE)) end
	if S.clock >= (Cams.look_at or 0) then
		Cams.look_at = S.clock + 0.12
		look_for_more()
	end
	if Cams.pick ~= nil and kit.press() and not Cams.open(Cams.pick) then return false end
	return true
end

-- What lies over the picture. b: rect and strip as in the mod, wide, the colours hot, ink, bad and back, the time as text,
-- and what the button for a jump is called. plain: only the frame, something else is on screen.
Cams.draw = function(b, w, h, plain)
	local S, c = kit.S, Cams.now
	for _, sx in ipairs({ 0, 1 }) do
		for _, sy in ipairs({ 0, 1 }) do
			local x, y = 40 + sx * (w - 80), 40 + sy * (h - 80)
			b.rect(x - sx * 60, y - sy * 3, 60, 3, b.ink, 0.7)
			b.rect(x - sx * 3, y - sy * 60, 3, 60, b.ink, 0.7)
		end
	end
	if plain then return end
	if Cams.static > 0 then
		for i = 1, 12 do
			local k = math.floor(S.clock * 24) * 37 + i * 101
			b.rect(k * 7 % w, k * 13 % h, 160 + k % 520, 4 + k % 26, i % 3 == 0 and b.hot or b.back, 0.3 + (k % 5) * 0.12)
		end
	end
	b.strip(66, 62, (c.car and "DASHCAM " .. Cams.tag(c.ent) or "CAM " .. c.id), b.hot, 1, 22)
	if S.clock % 1.2 < 0.7 then b.rect(66, 98, 12, 12, b.bad, 1) end
	b.strip(94, 98, "REC " .. b.time, b.ink, 1, 16)
	if Cams.fov < Cams.WIDE then
		local value = "x" .. math.floor(Cams.WIDE / Cams.fov * 10) / 10
		b.strip(w - 66 - b.wide(value, 22), 62, value, b.ink, 1, 22)
	end
	for _, m in ipairs(Cams.marks) do
		local same = Cams.pick ~= nil and (m.c == Cams.pick or (m.c.car and m.c.ent == Cams.pick.ent))
		local x, y, z = m.x, m.y, m.z
		if m.c.car then
			local cx, cy, cz = kit.coords(m.c.ent) -- it has moved on since
			if cx ~= nil then x, y, z = cx, cy, cz + 0.8 end
		end
		local px, py = kit.project(x, y, z)
		if px ~= nil then
			px, py = px * w, py * h
			if same then
				for _, e in ipairs({ { -20, -20, 14, 3 }, { -20, -20, 3, 14 }, { 6, 17, 14, 3 }, { 17, 6, 3, 14 } }) do b.rect(px + e[1], py + e[2], e[3], e[4], b.hot, 1) end
				local what = (m.c.car and "DASHCAM  " or "CAM " .. m.c.id .. "  ") .. math.floor(m.c.dist or 0) .. " m   " .. b.jump .. " jump"
				b.strip(px + 30, py - 7, what, b.hot, 1, 16)
			elseif m.c.car then
				b.rect(px - 2, py - 2, 5, 5, b.ink, 0.6)
			else
				b.rect(px - 6, py - 6, 12, 12, b.hot, 0.9)
				b.rect(px - 3, py - 3, 6, 6, b.back, 0.9)
			end
		end
	end
end

return Cams
