-- PATCHBAY custody: from the arrest to the drive away. This file belongs in scripts/lib. Original code.
--
-- The officers walk the suspect to their car, everyone gets in at their own door, and the car drives off as a part of the traffic. Everything before that,
-- and the car itself, is in patchbay.luau. A drive-by uses the last two steps as well.
--
-- Driving off is the game's own order for driving about, with the settings it uses itself: lanes, bends, lights and other cars are its business. It is what
-- Sorry Officer, HelpMe and Leonida Dispatch send their police cars off with, and VISE's notes describe it. The way of the mod's own, along roads it worked
-- out for itself, is for when that gets nowhere. Whoever sits at a wheel always has an order: without one the game has them brake and stay where they are.

local Custody = { version = 1 }

local kit, patrol, STAGES, call = nil, nil, nil, nil
local CRUISE, LAWFUL = 14.0, 0x104083

-- How fast they go to the car: 1 is a stroll, 2 a run, and STEPS makes for quicker steps. Whoever is out of place goes a little slower or faster.
local SLOW, WALK, HURRY, STEPS = 1.3, 1.65, 2.1, 1.2

---------------------------------------------------------------- doors

-- Where one stands to get into a seat, on the ground beside the car.
local function door(car, seat)
	local side, along = 1.9, -0.9
	if seat == -1 or seat == 1 then side = -1.9 end
	if seat <= 0 then along = 0.2 end
	local ok, x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car.ent, side, along, 0)
	if ok and type(x) == "number" then return x, y, z, side, along end
	return nil
end

-- Whether someone on their way has stood still for a second.
local function stalled(squad, ped)
	local car = squad.car
	car.still = car.still or {}
	if kit.speed_of(ped) > 0.3 then
		car.still[ped] = nil
		return false
	end
	car.still[ped] = car.still[ped] or squad.age
	if squad.age - car.still[ped] < 1 then return false end
	car.still[ped] = squad.age + 0.5 -- time to get going again
	return true
end

-- Told to get in from the wrong side of the car, the game sends people through the nearest door and across the seats, so two officers would use the
-- driver's. Everyone walks around to their own side first. Returns true once they are there, or cannot get there.
local function at_door(squad, ped, seat)
	local car = squad.car
	car.round = car.round or {}
	local r = car.round[ped]
	if r == nil then
		r = { since = squad.age, halts = 0, done = false }
		car.round[ped] = r
	end
	if r.done then return true end
	local x, y = kit.coords(ped)
	local cx, cy = kit.coords(car.ent)
	local dx, dy, _, side, along = door(car, seat)
	local far = x ~= nil and cx ~= nil and (x - cx) * (x - cx) + (y - cy) * (y - cy) > 8 * 8 -- still on the way to the car
	if far then r.since = squad.age end
	if x == nil or cx == nil or dx == nil or squad.age - r.since > 7 or r.halts >= (far and 4 or 2) then
		r.done = true
		return true
	end
	-- Where they are, seen from the car: metres to its right, and metres ahead of its middle.
	local h, ox, oy = kit.heading_of(car.ent), x - cx, y - cy
	local right, ahead = ox * math.cos(h) + oy * math.sin(h), oy * math.cos(h) - ox * math.sin(h)
	local to = "door"
	if right * (side > 0 and 1 or -1) < 0.6 then
		to = ahead > 0.5 and "nose" or "tail"
	elseif not far then
		r.done = true
		return true
	end
	local halted = r.to ~= nil and stalled(squad, ped)
	if halted then r.halts = r.halts + 1 end
	if halted or r.to == nil or (to ~= r.to and (to == "door" or r.to == "door")) then
		r.to = to
		kit.escort(ped, car.ent, side, to == "door" and along or to == "nose" and 3.9 or -3.9, 2.6)
	end
	return false
end

-- Doors locked: nobody gets in any more. Those inside do not mind. Leonida Dispatch locks cars this way.
local function lock_up(car, on)
	if (car.locked == true) == on or not kit.exists(car.ent) then return end
	car.locked = on
	call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car.ent, on and 2 or 1)
end

-- Whoever sits in the car and has no business there, such as a friend of the suspect who got in along with them, is told to get out, pulled
-- out if they stay, and runs. You may stay: then the officer whose seat it is sits in the back. Notes who is where in car.taken, so that nobody is put on top
-- of somebody else. Returns true while somebody is still to be got out.
local function clear_out(squad, car, team)
	car.strange = car.strange or {}
	-- Out, and off: or they would get right back in.
	for ped, w in pairs(car.strange) do
		if w.tries > 0 and not w.ran and squad.age - w.at > 0.2 and kit.exists(ped) and not kit.in_car(ped) then
			w.ran = true
			if team[1] ~= nil and not kit.is_floored(ped) then
				call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", ped, team[1], 0, "0x0000000000000000")
				kit.keep(ped)
			end
		end
	end
	if squad.age < (car.look_at or 0) then return car.crowded == true end
	car.look_at, car.taken, car.crowded = squad.age + 0.5, {}, false
	for seat = -1, 2 do
		local ok, ped = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", car.ent, seat, false)
		if ok and kit.exists(ped) then
			car.taken[seat] = ped
			local you = ped == kit.player()
			if ped ~= squad.target and not kit.is_sent(ped) then
				local w = car.strange[ped]
				if w == nil then
					w = { at = -9, tries = 0 }
					car.strange[ped] = w
					kit.log((you and "you sit" or "somebody who does not belong there sits") .. " in seat " .. seat .. " of the squad car, at " .. car.stage)
				end
				if not you and w.tries < 4 then car.crowded = true end
				if not you and w.tries < 4 and squad.age - w.at > 2.2 then
					w.at, w.tries, w.ran = squad.age, w.tries + 1, false
					if w.tries == 1 then
						call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", ped, 0, 0)
						kit.keep(ped)
					else
						call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
					end
				end
				if you or w.tries >= 4 then
					for _, officer in ipairs(team) do
						if patrol.seat_of(squad, officer) == seat and seat == 0 and not kit.in_car(officer) then
							squad.seats[officer] = car.back == 2 and 1 or 2
							if car.round ~= nil then car.round[officer] = nil end
							kit.log("so the officer sits in the back")
						end
					end
				end
			end
		end
	end
	return car.crowded
end

-- You took their car: they let it go.
local function yours_now(car)
	if car.taken == nil or car.taken[-1] == nil or car.taken[-1] ~= kit.player() then return false end
	kit.log("you have the wheel of the squad car: they let it go")
	return true
end

-- Whether a seat is somebody else's at the moment.
local function occupied(car, ped, seat)
	local who = car.taken ~= nil and car.taken[seat] or nil
	return who ~= nil and who ~= ped and kit.exists(who) and kit.in_car(who)
end

-- Sends someone to a seat, and again whenever they are no longer on their way to it.
local function send_in(squad, ped, seat, pace, seconds)
	local car = squad.car
	local last = car.sent[ped]
	if kit.in_car(ped) or kit.is_floored(ped) or occupied(car, ped, seat) then return end
	local ok, at_it = call("PED::IS_PED_GETTING_INTO_A_VEHICLE", "h->b", ped)
	if last ~= nil and ((ok and at_it == true) or (squad.nudge ~= 0 and squad.age - last < 1.8)) then return end
	-- Asked before and no nearer since: they have gone their own way. Whoever is on their way is left to it: every new order makes people hesitate.
	local away = kit.distance(ped, car.ent)
	if last ~= nil then
		if away > (car.near[ped] or 0) - 0.5 then
			car.strays[ped] = (car.strays[ped] or 0) + 1
		else
			car.strays[ped] = 0
			if squad.nudge ~= 0 then
				car.sent[ped], car.near[ped] = squad.age, away
				return
			end
		end
	end
	car.sent[ped], car.near[ped] = squad.age, away
	call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, car.ent, math.floor(seconds * 1000), seat, pace, 0)
	kit.keep(ped)
end

---------------------------------------------------------------- to the car

-- Gets a suspect going who stays on their knees when told to come along: their pose is ended at once. The cuffs go on again, in case they went with it.
local function on_your_feet(squad)
	local ped, way = squad.target, squad.cuffed
	call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
	if way == "a" or way == "ab" then kit.use_cuffs("a", ped) end
	if way == "b" or way == "ab" then kit.use_cuffs("b", ped) end
end

-- Who gets in where. The suspect takes the back door on the side they come from, so that nobody has to walk them around the car. The officer who leads them
-- takes the front door next to it, and the other one goes around.
local function share_seats(squad, car, team)
	car.back = 1
	local x, y = kit.coords(squad.target)
	local cx, cy = kit.coords(car.ent)
	if x ~= nil and cx ~= nil then
		local h = kit.heading_of(car.ent)
		if (x - cx) * math.cos(h) + (y - cy) * math.sin(h) > 0 then car.back = 2 end
	end
	if #team == 2 and not kit.in_car(team[1]) and not kit.in_car(team[2]) then
		squad.seats = { [team[1]] = car.back == 2 and 0 or -1, [team[2]] = car.back == 2 and -1 or 0 }
	end
end

-- How they got there, for the log.
local function say_seated(squad, car)
	local function at(when) return when ~= nil and tostring(math.floor((when - car.since) * 10) / 10) or "never" end
	kit.log("suspect in their seat after " .. at(squad.age) .. " s: " .. math.floor(car.way_m or 0) .. " m, walked after " .. at(car.walked_at) .. ", at the door after " .. at(car.door_at)
		.. (car.raised and ", helped up" or "") .. (car.lost and ", sent in from afar" or "") .. (car.placed and ", put in" or "") .. ", told to go " .. (car.orders or 0) .. "x")
end

-- One officer goes in front, the suspect comes next, and the other officer after them. Each has a spot of their own at the car and is sent there once: people
-- who are told to follow somebody run, stop and run again to keep up. What keeps them together is how fast each may go, which is looked at all the time: the
-- suspect is never ahead of the police for long, and nobody is left behind. The suspect is only told to get in at the door. If the game does not manage that,
-- they are put in the seat, but only from right beside it: nobody jumps through the air.
local function load(squad, car, time, team)
	local target, lead = squad.target, team[1]
	if kit.in_car(target) then
		say_seated(squad, car)
		return patrol.next(squad, "board")
	end
	if not car.told then
		car.told, squad.nudge = true, 1
		lock_up(car, false)
		car.sent, car.near, car.strays = {}, {}, {}
		car.pace, squad.order, car.round, car.orders = { [target] = WALK, [lead] = WALK }, 0, nil, 0
		car.gain_at, car.gain, car.door_at, car.walked_at, car.beside_at = squad.age, 1000, nil, nil, nil
		car.lead, car.leading, car.led_at, car.still, car.set_off, car.raised, car.lost, car.placed = nil, nil, nil, nil, false, nil, nil, nil
		if squad.won_at ~= nil and car.again == nil then kit.log("off to the car " .. math.floor(squad.age - squad.won_at) .. " s after the arrest") end
		kit.freeze(target, false)
		call("TASK::CLEAR_PED_TASKS", "h,b->", target, true)
		if kit.distance(target, car.ent) > 25 then patrol.help_on(squad) end
		car.from_x, car.from_y = kit.coords(target)
		car.way_m = kit.distance(target, car.ent)
		car.late = 16 + car.way_m
		share_seats(squad, car, team)
		return
	end
	local x, y = kit.coords(target)
	local back = car.back or 1
	local dx, dy, _, side, along = door(car, back)
	local to_door = 1000
	if x ~= nil and dx ~= nil then to_door = math.sqrt((x - dx) * (x - dx) + (y - dy) * (y - dy)) end
	if car.walked_at == nil then
		-- Going by where they are, because a look at their speed can miss the moment they get going.
		local mx, my = (x or 0) - (car.from_x or 0), (y or 0) - (car.from_y or 0)
		if mx * mx + my * my > 0.16 then car.walked_at = squad.age end
	end
	if not car.set_off then
		squad.think = 0.1
		car.set_off = car.walked_at ~= nil or time > 3
		if not car.set_off and not car.raised and not squad.fallen and time > 1 then
			car.raised, car.led_at = true, squad.age - 1.2 -- an order in the same instant would be lost
			on_your_feet(squad)
			return
		end
	end
	if to_door < 8 then
		clear_out(squad, car, team)
		if yours_now(car) then return "on" end
	end
	local again = squad.order == 0 or lead ~= car.lead -- someone got up, or someone else leads now
	squad.order, car.lead = squad.age, lead
	if again or squad.fallen or to_door < car.gain - 0.5 then car.gain, car.gain_at = to_door, squad.age end
	if squad.fallen then
		car.led_at, car.door_at, car.beside_at = nil, nil, nil
	elseif car.door_at == nil then
		if to_door < 2.7 then
			car.door_at = squad.age
		elseif squad.age - car.gain_at > 2.8 then
			-- No nearer for a while, because they do not go or there is no way through: they are told to get in from here, and the game finds the way.
			car.door_at, car.lost = squad.age, true
		elseif car.led_at == nil or again or (not car.set_off and squad.age - car.led_at > 1.5) or (car.set_off and stalled(squad, target)) then
			car.led_at, car.orders = squad.age, car.orders + 1
			kit.escort(target, car.ent, side, along, 2.0)
		end
	end
	if car.door_at ~= nil then
		send_in(squad, target, back, 1.6, 12 + to_door)
		if to_door < 3.5 then car.beside_at = car.beside_at or squad.age end
	end
	local beside = car.beside_at ~= nil and squad.age - car.beside_at or 0
	-- An order is only given again when someone has come to a halt: every new one makes people hesitate.
	for i, officer in ipairs(team) do
		if kit.in_car(officer) then
			-- already in
		elseif squad.fallen then
			if car.leading ~= "wait" then kit.stand(officer, 20000) end
			if car.round ~= nil then car.round[officer] = nil end
		elseif i > 1 or beside > 0.2 then
			-- To their own side, and in while the suspect gets in at the back: no need to watch them do it.
			local seat = patrol.seat_of(squad, officer)
			if at_door(squad, officer, seat) and to_door < 6 then send_in(squad, officer, seat, 1.6, 14 + kit.distance(officer, car.ent)) end
		elseif again or car.leading ~= "go" or (kit.distance(officer, car.ent) > 5 and stalled(squad, officer)) then
			kit.escort(officer, car.ent, side > 0 and side + 0.9 or side - 0.9, along + 1.9, 2.0) -- in front of the back door, out of the way
			car.orders = car.orders + 1
		end
	end
	car.leading = squad.fallen and "wait" or "go"
	-- Who may go how fast.
	local s, l = kit.distance(target, car.ent), kit.distance(lead, car.ent)
	car.pace = { [target] = s < l + 0.5 and l > 4.5 and SLOW or s > l + 3.5 and WALK + 0.35 or WALK, [lead] = l > s - 0.5 and l > 4.5 and HURRY or s > l + 5 and SLOW or WALK }
	for i = 2, #team do
		local t = kit.distance(team[i], car.ent)
		car.pace[team[i]] = t < s and s > 10 and SLOW or (s < 10 or t > s + 3) and HURRY or WALK
	end
	squad.nudge = 1
	local helped = not squad.fallen and car.door_at ~= nil and (beside > 4 or (squad.age - car.door_at > 10 and squad.age - car.gain_at > 6))
	helped = helped and not occupied(car, target, back)
	if helped then car.placed = true end
	if patrol.board(squad, target, back, 1.0, helped) then
		say_seated(squad, car)
		patrol.next(squad, "board")
	elseif time > car.late + 20 then
		kit.log("suspect not at the car after " .. math.floor(time) .. " s, " .. math.floor(to_door) .. " m to go")
		patrol.next(squad, "board")
	end
end

-- Holds them to the pace they were given, every frame: "stay at this spot" orders make people hurry otherwise.
local function walk_only(squad)
	for ped, pace in pairs(squad.car.pace or {}) do
		if kit.exists(ped) then
			call("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, pace)
			call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, STEPS)
			squad.capped = squad.capped or {}
			squad.capped[ped] = true
		end
	end
end

local function free_pace(squad)
	for ped in pairs(squad.capped or {}) do
		if kit.exists(ped) then
			call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", ped)
			call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, 1.0)
		end
	end
	squad.capped = nil
end

---------------------------------------------------------------- everyone in

local function board(squad, car, time, team)
	-- Out of the car again: the suspect goes back in first. Twice at most.
	if not squad.alone and not kit.in_car(squad.target) and (car.again or 0) < 2 then
		car.again = (car.again or 0) + 1
		patrol.next(squad, "load")
		return
	end
	if not car.told then
		car.told, squad.nudge, car.late, car.look_at = true, 1, 14, nil
		lock_up(car, false)
		-- Whoever is getting in already goes on with it.
		if car.sent == nil then car.sent, car.near, car.strays = {}, {}, {} end
		for _, officer in ipairs(team) do
			car.late = math.max(car.late, 14 + kit.distance(officer, car.ent) * 0.5)
			if not kit.in_car(officer) and (car.round == nil or car.round[officer] == nil) then call("TASK::CLEAR_PED_TASKS", "h,b->", officer, true) end
		end
		return
	end
	local crowded, seated = clear_out(squad, car, team), 0
	if yours_now(car) then return "on" end
	for _, officer in ipairs(team) do
		local seat = patrol.seat_of(squad, officer)
		if kit.in_car(officer) or at_door(squad, officer, seat) then send_in(squad, officer, seat, 1.5, car.late - 1) end
		local put = (time > car.late or (car.strays[officer] or 0) >= 2) and not occupied(car, officer, seat)
		if patrol.board(squad, officer, seat, 1.5, put) then seated = seated + 1 end
	end
	squad.nudge = 1
	local missing = 0
	for _ in pairs(squad.down) do missing = missing + 1 end
	if (seated < #team or missing > 0) and time < car.late + 10 then return end
	squad.think = 0.1
	if not car.locked then
		-- Nobody else from here on, and one more look at who got in at the last moment.
		lock_up(car, true)
		car.look_at = nil
		return
	end
	if crowded and time < car.late + 10 then return end
	-- Whoever made it in, one of them has to be at the wheel.
	local ok, driver = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", car.ent, -1, false)
	if ok and kit.exists(driver) and kit.is_sent(driver) then
		squad.driver = driver
	elseif ok and kit.exists(driver) then
		kit.log("somebody else has the wheel of the squad car: they let it go")
		return "on"
	else
		squad.driver, squad.seats = team[1], { [team[1]] = -1 }
		call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", team[1], car.ent, -1)
	end
	kit.engine(car.ent, true)
	for d = 0, 3 do call("VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", car.ent, d, false) end
	if not squad.alone and not car.logged then
		car.logged = true
		kit.log("suspect in the car: " .. tostring(kit.in_car(squad.target)) .. ", officers in after " .. math.floor(time * 10) / 10 .. " s"
			.. (car.door_at ~= nil and ", " .. math.floor((squad.age - car.door_at) * 10) / 10 .. " s at the car" or "") .. ", back seat " .. (car.back or 1))
	end
	car.round, car.sent = nil, nil
	patrol.next(squad, "leave")
end

---------------------------------------------------------------- off

-- The driver goes about town like everybody else. Returns false when the game does not know the order.
local function roam(squad, ped)
	local ok = call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", ped, squad.car.ent, CRUISE, LAWFUL, false)
	kit.keep(ped)
	return ok == true
end

-- What someone does once their job is over and they stay in the game. In a car they stay in it, and it drives on: told to walk about, they would leave it
-- standing in the middle of the road.
local function send_off(squad, ped)
	if squad.car == nil or squad.car.ent == nil or not kit.exists(squad.car.ent) or not kit.in_car(ped) then
		kit.wander(ped)
	elseif ped == squad.driver then
		roam(squad, ped)
	end
end

-- The next stretch of a way of our own is worked out while this one is being driven, so the car never has to stop for it.
local function extend(car)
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

-- Along roads the mod worked out itself. Returns true when that is over: at the end of the road, or stuck.
local function own_way(squad, car, x, y, z, time)
	if car.path_out == nil then
		if car.map == nil then car.map = patrol.survey(x, y, z) end
		if not car.map.ready then return false end
		car.path, car.at, car.moved_at = patrol.way_out(car.map, x, y, kit.heading_of(car.ent), false), 1, nil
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
	extend(car)
	if patrol.follow(squad, squad.driver, time > 3 and 16 or 11) == nil then return false end
	car.path_out, car.map = nil, nil
	return true
end

-- Drives off as a part of the traffic, until you no longer see the car. Returns "gone" when it can leave the game, and "on" when it stays in it as any other
-- car. A car that stands is asked once more, then freed along a way of our own, and goes back into the traffic from there.
local function leave(squad, car, time, team)
	local far = kit.sight(car.ent)
	local x, y, z = kit.coords(car.ent)
	if x == nil then return "gone" end
	local hacked, speed = kit.jobs[car.ent] ~= nil, kit.speed_of(car.ent)
	if speed > 1.5 or hacked then
		car.rest_at = nil
		if speed > 3 then car.asked = 1 end
	else
		car.rest_at, car.rested = car.rest_at or squad.age, (car.rested or 0) + 0.25
	end
	local rest = car.rest_at ~= nil and squad.age - car.rest_at or 0
	-- Round and round in one place, such as a car park, is no way off either.
	local base = car.base
	if base == nil or not car.told or (x - base.x) * (x - base.x) + (y - base.y) * (y - base.y) > 40 * 40 then
		base = { x = x, y = y, at = squad.age }
		car.base = base
	end
	if (far > 30 or (far > 15 and rest > 20)) and kit.project(x, y, z + 0.8) == nil then car.unseen = (car.unseen or 0) + 0.25 else car.unseen = 0 end
	local over = (far > 180 or car.unseen > 2) and "gone" or (far > 60 and (time > 90 or (car.stops or 0) >= 3)) and "on" or nil
	local name = squad.kind == "police" and "squad car" or "drive-by car"
	if over ~= nil then
		-- It is not taken out of the game with a stranger in it.
		for ped in pairs(car.strange or {}) do
			if kit.exists(ped) and kit.in_car(ped) and kit.distance(ped, car.ent) < 4 then over = "on" end
		end
		kit.log(name .. (over == "on" and " drives on in the traffic" or squad.kind == "police" and " left with them" or " left") .. " after " .. math.floor(time) .. " s, "
			.. math.floor(far) .. " m away, stood for " .. math.floor(car.rested or 0) .. " s, freed " .. (car.stops or 0) .. "x"
			.. (squad.theirs and ", and stays: the suspect belongs to the game" or ""))
		return over
	end
	-- Pulled out or knocked out of the car: get back in first.
	if squad.driver == nil or not kit.exists(squad.driver) or kit.is_dead(squad.driver) or not kit.in_car(squad.driver) then
		patrol.next(squad, "board")
		return nil
	end
	if not car.told then
		-- A drive-by goes on along the road it is on.
		car.told, car.mode, car.roam_at, car.asked = true, car.path_out and "own" or "roam", nil, 1
		car.rest_at = nil
	end
	if not car.under_way and speed > 3 then
		car.under_way = true
		kit.log(name .. " under way " .. math.floor(time * 10) / 10 .. " s after that")
	end
	if car.mode == "own" then
		if own_way(squad, car, x, y, z, time) then
			car.stops = (car.stops or 0) + 1
			if not car.no_roam then car.mode, car.roam_at, car.asked, car.rest_at = "roam", nil, 1, nil end
		end
		return nil
	end
	if squad.age - base.at > 40 and not hacked then
		car.mode, car.path_out, base.at = "own", nil, squad.age
	elseif hacked then
		car.roam_at = nil -- you are hacking it: they get on with it afterwards
	elseif car.roam_at == nil then
		car.roam_at, car.map = squad.age, nil
		if not roam(squad, squad.driver) then car.mode, car.no_roam = "own", true end
	elseif car.rest_at == nil then
		car.map = nil
	else
		-- A red light may take a while. Not having got going at all may not.
		local since, patience = squad.age - math.max(car.rest_at, car.roam_at), car.under_way and 12 or 6
		if car.map == nil and (car.asked >= 2 or not car.under_way) and since > patience - 3 then car.map = patrol.survey(x, y, z) end
		if since > patience then
			if car.asked >= 2 or not car.under_way then
				car.mode, car.path_out = "own", nil
			else
				car.asked, car.roam_at = car.asked + 1, squad.age
				roam(squad, squad.driver)
			end
		end
	end
	return nil
end

-- given: patrol and STAGES, which get what is in here, and what of patchbay.luau is needed for it.
Custody.start = function(given)
	kit, patrol, STAGES, call = given, given.patrol, given.STAGES, given.call
	patrol.walk_only, patrol.free_pace, patrol.send_off, patrol.extend = walk_only, free_pace, send_off, extend
	STAGES.load, STAGES.board, STAGES.leave = load, board, leave
end

return Custody
