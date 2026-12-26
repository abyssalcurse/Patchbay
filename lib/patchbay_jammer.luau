-- PATCHBAY jammer: the Kite's cell jammer, and what the buttons do right now. Original code.
--
-- While it is on and the Kite is out, flown or hanging, no phone works within RADIUS of the Kite: whoever sees you do something there cannot call it in.
-- The game has no switch on the phones, only on whoever is reported. So it is on while you are inside the circle, and off as soon as you or the Kite have
-- left it. In 0.62.0 that was only LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED ("witnesses stop phoning in your crimes" in VISE's own menu), and a shop still got
-- through to the police (2026-12-24): two stars came a while later, with no witnesses, so most likely the game had opened an incident by itself. So now, unless an officer sees you or you have stars:
--   1. nobody reports you, as before;
--   2. nothing you do becomes an incident (the two calls Patchbay 0.40.0 to 0.45.0 made each tick in the real game);
--   3. if there is an incident all the same, nobody is sent to it (what the dispatch slider of VISE's menu does at zero).

local Jammer = { version = 2, RADIUS = 60, on = false, inside = false, seen = false, count = 0 }

local REPORTS = "LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED"
local ROBBERY = vise.joaat("crime_robbery")
local EYES = 40 -- metres at which an officer on foot who has a clear view of you counts
local HACK = { id = "jammer", name = "Cell jammer", cost = 2, cool = 3 }
Jammer.hack = HACK

local kit = nil
-- given: call, exists, coords, blocked (whether something is between two points), player, log, toast, sound; cool and spend, what every hack goes through; people, those on foot around you as a list that
-- is made anew while it is asked for; drone, the Kite's state and place.
Jammer.start = function(given) kit = given end

local who = nil -- whose reports are held back right now

local function hold_back(me)
	if who ~= nil and who ~= me then
		if kit.exists(who) then kit.call(REPORTS, "h,b->", who, false) end
		who = nil
	end
	if me ~= nil and kit.call(REPORTS, "h,b->", me, true) then who = me end
end

local stars, next_count, last, next_look = 0, 0, nil, 0
local after = 0 -- officers who are after you, for the log

-- Officers. Those in cars are not in the list of people, so they do not count until they get out.
local duties = nil
local kinds, known, officers, seen_at = {}, 0, {}, -99

local function is_officer(ped)
	if kinds[ped] == nil then
		if duties == nil then
			local ok, people = pcall(require, "patchbay_people")
			duties = ok and people.duties() or {}
		end
		if known >= 300 then kinds, known = {}, 0 end
		local ok, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
		local duty = ok and duties[model] or nil
		kinds[ped], known = duty == "Police officer" or duty == "Officer on duty", known + 1
	end
	return kinds[ped]
end

local function look_for_eyes(me, clock)
	local x, y, z = kit.coords(me)
	if x == nil then return end
	for i, ped in ipairs(officers) do
		if i <= 4 and kit.exists(ped) then
			local px, py, pz = kit.coords(ped)
			if px ~= nil and (px - x) * (px - x) + (py - y) * (py - y) < EYES * EYES and not kit.blocked(px, py, pz + 0.7, x, y, z + 0.6) then seen_at = clock end
		end
	end
end

-- The incident the game has open about you. now: the last one seen. old: one the police know of rightly, from before the jammer or because an officer saw
-- you. ours: the last one that was cut and that no officer knows of, so it is cut again when you come back into the circle. cut: one nobody is sent to. back_at: when that is undone, once you are out of the circle, so that they come again for what you do later.
local case = { now = nil, old = nil, ours = nil, cut = nil, back_at = nil, next = 0, notes = 0 }

local function incident(me)
	local ok, id = kit.call("LAW::_GET_WANTED_INCIDENT_FOR_PED", "h,i32,b->i32", me, 0, false)
	return ok and type(id) == "number" and id >= 0 and id or nil
end

local function dispatch(id, on)
	kit.call("LAW::_SET_INCIDENT_DISPATCH_ENABLED", "i32,b->", id, on)
	kit.call("LAW::_SET_USE_DISPATCH_RESPONSE", "i32,b->", id, on)
	kit.call("PLAYER::SET_DISPATCH_COPS_FOR_PLAYER", "i32,b->", id, on) -- it takes the incident, whatever its name says
end

local function reopen(me, why)
	if case.cut ~= nil and me ~= nil and incident(me) == case.cut then
		dispatch(case.cut, true)
		kit.log("jammer: police may come to incident " .. case.cut .. " again, " .. why)
	end
	case.cut, case.back_at = nil, nil
end

local function tend_case(me, clock)
	if clock < case.next then return end
	case.next = clock + 0.25
	local id = incident(me)
	if id ~= case.now then
		if id == nil then case.ours = nil end -- it is over; the game may give its number to another
		case.now, case.notes = id, case.notes + 1
		if case.notes <= 30 then kit.log("jammer: " .. (id ~= nil and "incident " .. id .. " is open" or "no incident any more") .. (Jammer.seen and ", an officer sees you" or "")) end
	end
	if Jammer.seen then
		case.old, case.ours = id, nil
		reopen(me, "an officer sees you")
	elseif id ~= nil and id ~= case.old then
		if id ~= case.cut then kit.log("jammer: nobody is sent to incident " .. id) end
		case.cut, case.ours, case.back_at = id, id, nil
		dispatch(id, false)
	end
end

-- text: what to say, nil when the mod itself is going.
Jammer.stop = function(text)
	if text == nil then reopen(kit.player(), "the mod is going") end
	if not Jammer.on then return end
	Jammer.on, Jammer.inside, Jammer.seen, Jammer.count = false, false, false, 0
	hold_back(nil)
	if text ~= nil then kit.toast(text) end
	kit.log("jammer: off")
end

local function flying(state) return state == "fly" or state == "hover" end

Jammer.toggle = function()
	if kit == nil then return end
	if Jammer.on then
		kit.sound("beep")
		return Jammer.stop("Jammer off")
	end
	if not flying(kit.drone()) then
		kit.toast("Launch the Kite first: it carries the jammer", true)
		return
	end
	if kit.cool.busy(HACK) or not kit.spend(HACK) then return end
	kit.cool.start(HACK)
	Jammer.on, stars, next_count, last, next_look, officers, seen_at, case.notes = true, nil, 0, nil, 0, {}, -99, 0
	kit.sound("won")
	kit.toast("Jammer on: no calls within " .. Jammer.RADIUS .. " m of the Kite")
	kit.log("jammer: on")
end

-- How many people are in the circle: the list is asked for until there is a new one, and again after two seconds.
local function count(x, y, clock)
	if clock < next_count then return end
	local list = kit.people()
	if list == nil or list == last then return end
	last, next_count = list, clock + 2
	local n = 0
	officers = {}
	for _, ped in ipairs(list) do
		if kit.exists(ped) then
			if is_officer(ped) then table.insert(officers, ped) end
			local px, py = kit.coords(ped)
			if px ~= nil and (px - x) * (px - x) + (py - y) * (py - y) < Jammer.RADIUS * Jammer.RADIUS then n = n + 1 end
		end
	end
	Jammer.count = n
end

-- Every tick.
Jammer.run = function(clock)
	local me = nil
	if case.cut ~= nil and not Jammer.inside then
		case.back_at = case.back_at or clock + 30
		if clock >= case.back_at then reopen(kit.player(), "you left the circle") end
	end
	if not Jammer.on then return end
	local state, x, y, z = kit.drone()
	if not flying(state) then return Jammer.stop("Jammer off: the Kite is not out any more") end
	me = kit.player()
	local px, py = nil, nil
	if me ~= nil then px, py = kit.coords(me) end
	-- A little further out than in, so that it does not flicker at the edge.
	local reach = Jammer.RADIUS + (Jammer.inside and 4 or 0)
	local inside = px ~= nil and (px - x) * (px - x) + (py - y) * (py - y) < reach * reach
	if inside ~= Jammer.inside then
		Jammer.inside = inside
		kit.log("jammer: you are " .. (inside and "inside" or "outside"))
		if inside then
			local id = incident(me)
			if id == case.cut or id == case.ours then id = nil end
			case.old, case.next, case.back_at = id, 0, nil
			if id ~= nil then kit.log("jammer: incident " .. id .. " was open before") end
		elseif state == "hover" then kit.toast("You left the jammer's range", true) end
	end
	hold_back(inside and me or nil)
	count(x, y, clock)
	Jammer.seen = inside and clock - seen_at < 4
	if inside and me ~= nil then
		if not Jammer.seen and (stars or 0) == 0 then
			kit.call("LAW::_DISABLE_INCIDENTS_THIS_FRAME", "->")
			kit.call("LAW::SUPPRESS_CRIME_THIS_FRAME", "h,u32,i32,i32,i32->", me, 0, 8, 0, 0)
			kit.call("LAW::SUPPRESS_CRIME_THIS_FRAME", "h,u32,i32,i32,i32->", me, ROBBERY, 8, 0, 0)
		end
		tend_case(me, clock)
	end
	-- A violet pulse at the Kite, so that you see from below that it is on.
	if state == "hover" and clock % 0.8 < 0.4 then kit.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z - 0.12, 150, 90, 255, 2.2, 9.0) end
	-- For the log: whether stars come all the same, and whether anybody has seen you.
	if clock >= next_look and me ~= nil then
		next_look = clock + 0.5
		if inside then look_for_eyes(me, clock) end
		local ok, level = kit.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
		if ok and type(level) == "number" then
			if stars ~= nil and level > stars then
				local ok2, seen = kit.call("LAW::ARE_WITNESSES_ACTIVE", "h->b", me)
				kit.log("jammer: stars went from " .. stars .. " to " .. level .. ", you are " .. (inside and "inside" or "outside") .. (Jammer.seen and ", an officer sees you, " or ", ") .. Jammer.count .. " people in the circle, witnesses: "
					.. (ok2 and tostring(seen) or "not known"))
			end
			stars = level
			if level > 0 then case.ours = nil end
		end
		local ok3, many = kit.call("LAW::_GET_NUM_LAW_PURSUERS", "h->u32", me)
		if ok3 and type(many) == "number" and many ~= after then
			if case.notes <= 30 then kit.log("jammer: " .. many .. " officers are after you") end
			after, case.notes = many, case.notes + 1
		end
	end
end

-- The line for the Kite on the left. text: what it says without the jammer, nil if nothing. TOO FAR: you are, so nothing you do is covered.
Jammer.line = function(text)
	if not Jammer.on then return text end
	return (text ~= nil and text .. "   " or "") .. "JAMMING " .. Jammer.count .. (Jammer.seen and "   A COP SEES YOU" or Jammer.inside and "" or "   TOO FAR")
end

-- Its line in the app.
Jammer.row = function(wait)
	local out = flying(kit.drone())
	local note = "no calls within " .. Jammer.RADIUS .. " m of the Kite, for as long as it is out"
	if Jammer.on then note = "ON, " .. Jammer.count .. (Jammer.count == 1 and " person" or " people") .. " in the circle. Run it again to switch it off"
	elseif not out then note = "launch the Kite first: it carries the jammer"
	elseif wait > 0 then note = "Ready in " .. wait .. " s" end
	local none = not Jammer.on and (not out or wait > 0)
	return { name = "Cell jammer" .. (Jammer.on and " ON" or ""), cost = not Jammer.on and HACK.cost or nil, none = none, wait = not Jammer.on and out and wait or 0, note = note, act = Jammer.toggle }
end

-- What the buttons do right now, for whichever of the two is in use. riding: along with a driver; hangs: the scanner is open and the Kite hangs somewhere.
Jammer.hint = function(ctl, mode, riding, hangs)
	local A, B, LT, RT = ctl.name("A"), ctl.name("B"), ctl.name("LT"), ctl.name("RT")
	if ctl.pad then
		if mode == "kite" then
			return "KITE   Sticks fly   " .. LT .. " " .. RT .. " height   " .. ctl.name("DPAD_RIGHT") .. " tag   " .. A .. " jammer   " .. B .. " leave it there   " .. ctl.name("Y") .. " pack up   " .. ctl.name("X") .. " picture"
		end
		if mode == "drive" and riding then return "RIDING ALONG   " .. RT .. " take over   " .. B .. " leave" end
		if mode == "drive" then return "REMOTE DRIVE   " .. RT .. " go   " .. LT .. " brake   " .. B .. " let go" end
		if mode == "watch" then return "LIVE VIEW   Right stick looks   " .. B .. " leave" end
		if mode == "cctv" then return "Right stick looks   " .. LT .. " " .. RT .. " zoom   " .. A .. " jump   " .. ctl.scan_name(ctl.way()) .. " scan   " .. B .. " leave" end
		if hangs then return "D-pad pick  " .. A .. " run  " .. B .. " close  " .. ctl.name("X") .. " jammer" end
		return "D-pad pick   " .. A .. " run   " .. B .. " close"
	end
	local say, move, look, leave = ctl.say, ctl.four("fwd", "left", "back", "right"), ctl.four("look_up", "look_left", "look_down", "look_right"), ctl.say("leave") .. " leave"
	if mode == "kite" then
		return "KITE   " .. move .. " fly   " .. say("up") .. " " .. say("down") .. " height   " .. look .. " look   " .. say("next_target") .. " tag   " .. say("jam") .. " jammer   " .. leave .. " it there   " .. say("kite") .. " pack up   " .. say("picture") .. " picture"
	end
	if mode == "drive" and riding then return "RIDING ALONG   " .. say("fwd") .. " take over   " .. leave end
	if mode == "drive" then return "REMOTE DRIVE   " .. move .. " drive   " .. say("leave") .. " let go" end
	if mode == "watch" then return "LIVE VIEW   " .. look .. " look   " .. leave end
	if mode == "cctv" then return look .. " look   " .. say("fwd") .. " " .. say("back") .. " zoom   " .. say("run") .. " jump   " .. say("scan") .. " scan   " .. leave end
	if hangs then return "Arrows + " .. say("run") .. "   " .. say("next_target") .. " next   " .. say("jam") .. " jammer" end
	return "Arrows + " .. say("run") .. " or number   " .. say("next_target") .. " next"
end

return Jammer
