-- PATCHBAY safes: finds the safes of shops and opens those with a keypad by finding out their code. Original code, no game files.
--
-- A safe is found by sight, as cameras and alarm panels are (lib/patchbay_cams.luau), by its model. The lock in front of it is "crack" in
-- lib/patchbay_locks.luau. What opens it then is what the game's own missions send to a safe: the event "unlocksafe", to the shop's device of kind 1. They
-- have two calls for it, one with the safe itself and one without. The one without is the one Patchbay has used since 0.50.0, so it goes first; the other
-- only if the safe has not stirred after a second. That is seen by patchbay-panel.asi 2.7, which also says which of several safes it is. Without it both are sent, to
-- all safes of the shop. There is a call too that sets the state of a safe, but the missions use it to say "empty_safe": that would be the money gone.

local Safes = { version = 1, all = {}, job = nil }

-- level: how hard the code is, 3 to 5 digits; 0 opens with a key and has none. All there are in the catalogue of the game's things in ViceMenu.
Safes.MODELS = {
	{ name = "prop_am_rob_safe_small_keypad_01a", level = 1 }, { name = "prop_am_rob_safe_medium_keypad_01a", level = 2 }, { name = "prop_am_rob_safe_large_keypad_01a", level = 3 },
	{ name = "prop_am_rob_safe_reinforced_small_01a", level = 2 }, { name = "prop_am_rob_safe_reinforced_medium_01a", level = 3 }, { name = "prop_am_rob_safe_reinforced_large_01a", level = 3 },
	{ name = "prop_am_rob_safe_small_keylock_01a", level = 0 }, { name = "prop_am_rob_safe_medium_keylock_01a", level = 0 },
}
local KIND, REACH, SHUT = 1, 40, 20 -- the kind of device; metres; seconds a keypad stays shut after a wrong code
local kit, shop = nil, nil

-- given: what lib/patchbay_cams.luau was given, with lock(title, level, kind, won, lost). shops: its ways to talk to a shop.
Safes.start = function(given, shops) kit, shop = given, shops end

local seen = 0

Safes.note = function(ent, model, hx, hy, hz)
	local x, y, z = kit.coords(ent)
	if x == nil then return end
	local key = math.floor(x * 2 + 0.5) .. ":" .. math.floor(y * 2 + 0.5) .. ":" .. math.floor(z * 2 + 0.5)
	local p = Safes.all[key]
	if p == nil then
		p = { x = x, y = y, z = z, hz = hz, id = shop.tag(key), level = model.level, name = string.sub(model.name, 18), title = "SAFE", safe = true }
		Safes.all[key], seen = p, seen + 1
		if seen <= 12 then kit.log("safe: seen " .. p.id .. ", " .. p.name) end
	end
	p.ent = ent -- the game may have made it anew
	shop.frame(p, model.name, hz)
end

-- Something about as big as a safe that you aim at in a shop that has one, and that is none the mod knows: its number goes into the log, a few times.
local odd, odds = {}, 0
Safes.odd = function(model, hx, hy, hz)
	if odds >= 10 or odd[model] then return end
	odd[model] = true
	local x, y, z = kit.coords(kit.player())
	if x == nil or (hx - x) * (hx - x) + (hy - y) * (hy - y) > 36 or math.abs(hz - z) > 1.5 then
		odd[model] = nil -- asked again from close by
		return
	end
	local w, l, h = kit.measure(model)
	if w == nil or math.min(w, l, h) < 0.25 or math.max(w, l, h) > 1.6 then return end
	local site = shop.of({ x = hx, y = hy, z = hz })
	if site == nil or shop.count(site, KIND) == 0 then return end
	odds = odds + 1
	kit.log("safe: you aimed at model " .. model .. ", " .. math.floor(w * 100) .. " x " .. math.floor(l * 100) .. " x " .. math.floor(h * 100) .. " cm, in a shop with a safe")
end

-- Those to choose from. One that is open only while you are close, so that you see that it is.
Safes.shown = function(out)
	local x, y = kit.coords(kit.player())
	if x == nil then return end
	for key, p in pairs(Safes.all) do
		local far = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)
		if far > 150 * 150 or not kit.exists(p.ent) then
			if far > 150 * 150 or kit.S.clock > (p.gone or kit.S.clock) + 5 then Safes.all[key] = nil else p.gone = p.gone or kit.S.clock end
		elseif not p.open or far < 100 then
			p.gone = nil
			table.insert(out, p)
		end
	end
end

local ABOUT = "Finds the code by listening to the keypad"
local CRACK = { id = "crack", name = "Crack code", cost = 3, trace = 8, about = ABOUT, only = function(t) return t.cam.safe and t.cam.level > 0 and not t.cam.open end }

local function no(text)
	kit.toast(text, true)
	return false
end

CRACK.run = function(t)
	local p, me = t.cam, kit.player()
	local x, y = kit.coords(me)
	if x == nil then return false end
	if Safes.job ~= nil or shop.busy() then return no("One thing at a time") end
	local left = math.ceil((p.shut or 0) - kit.S.clock)
	if left > 0 then return no("The keypad is locked for another " .. left .. " s") end
	if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) > REACH * REACH then return no("Too far: get within " .. REACH .. " m") end
	if kit.save.safe_state == "none" then return no("Off since it took the game down") end
	local site = shop.of(p)
	local many = site ~= nil and shop.count(site, KIND) or 0
	kit.log("safe: " .. p.id .. ", " .. p.name .. ", shop " .. tostring(site) .. " with " .. many .. " safes")
	if many == 0 then return no("This safe belongs to no shop") end
	kit.lock("Crack code", p.level, "crack", function(free)
		if free then
			kit.S.charge = kit.S.charge + CRACK.cost
			kit.toast("Fast work: charge returned")
		end
		Safes.job = { p = p, me = me, site = site, many = many, free = free, t = 0, step = "wait" }
		CRACK.busy, CRACK.about = true, "The code is right, it opens"
	end, function()
		p.shut = kit.S.clock + SHUT
		kit.toast("The keypad locks itself for " .. SHUT .. " s", true)
	end)
	return true
end

Safes.hacks = { CRACK,
	{ id = "keylock", name = "Key lock", about = "This one has no code, it needs its key", cost = 0, trace = 0, only = function(t) return t.cam.safe and t.cam.level == 0 end,
		run = function() return no("No code to crack: this safe opens with a key") end },
	{ id = "safeopen", name = "Safe is unlocked", about = "Help yourself", cost = 0, trace = 0, only = function(t) return t.cam.safe and t.cam.open == true end,
		run = function() return no("This safe is unlocked already") end } }

local function finish(text, bad)
	local job = Safes.job
	if job == nil then return end
	Safes.job, CRACK.busy, CRACK.about = nil, false, ABOUT
	shop.ask("stop")
	if text == nil then return end
	if bad and not job.free then kit.S.charge = kit.S.charge + CRACK.cost end
	kit.toast(bad and text .. ", charge returned" or text, bad)
end

local function send(job, with)
	local first, last = 0, math.min(job.many, 8) - 1
	if job.index ~= nil then first, last = job.index, job.index end
	for i = first, last do
		if with then
			kit.call("SCRIPT::_TRIGGER_ROBBERY_ITEM_EVENT_WITH_ENTITY", "u32,i32,i32,h,h,u32->", job.site, KIND, i, job.p.ent, job.me, vise.joaat("unlocksafe"))
		else
			kit.call("SCRIPT::_TRIGGER_ROBBERY_ITEM_EVENT", "u32,i32,i32,h,u32->", job.site, KIND, i, job.me, vise.joaat("unlocksafe"))
		end
	end
	kit.log("safe: " .. job.p.id .. ", unlocksafe sent to " .. (job.index ~= nil and "number " .. first or "all " .. last + 1) .. (with and ", with the safe itself" or ""))
end

local function next_step(job, name) job.step, job.t = name, 0 end

-- Every tick while there is a job. dt: seconds.
Safes.tend = function(dt)
	local job = Safes.job
	local p, helper = job.p, shop.helper()
	job.t = job.t + dt
	if kit.player() ~= job.me or not kit.exists(job.me) or not kit.exists(p.ent) then return finish("Signal lost", true) end
	if job.step == "wait" then
		job.marks = shop.marks(job.me, job.site)
		job.devices = shop.announce(job.site)
		next_step(job, "find")
	elseif job.step == "find" then
		-- Which one it is. Whoever has no helper, or an old one, does without.
		if helper == "listening" and not job.shown then
			job.shown = true
			shop.send(job.site, job.devices, job.me)
		elseif helper == "ready" and not job.asked then
			job.asked, job.t = true, 0
			local function short(v) return math.floor(v * 1000 + 0.5) / 1000 end
			shop.ask("safe", shop.devices(job.site) .. " " .. job.many .. " " .. short(p.x) .. " " .. short(p.y) .. " " .. short(p.z))
		elseif type(helper) == "string" and string.sub(helper, 1, 5) == "safe " then
			local i = tonumber(string.sub(helper, 6))
			job.watched = true
			if i ~= nil and i >= 0 and i < job.many then job.index = i end
			next_step(job, "calm")
		elseif helper == "none" or helper == "blind" or job.t > (helper == nil and 1.5 or job.asked and 1 or 4) then
			next_step(job, "calm")
		end
	elseif job.step == "calm" then
		-- A moment in which the helper sees what changes there by itself.
		if job.watched and job.t < 0.6 then return end
		if not kit.guard("safe_state") then return finish("Off since it took the game down", true) end
		send(job, false)
		next_step(job, "first")
	elseif helper == "changed" and job.index ~= nil or job.step == "second" and job.t > 2.5 or job.step == "first" and job.t > 1.2 then
		local stirred = helper == "changed" and job.index ~= nil
		if job.step == "first" and not stirred then
			send(job, true)
			return next_step(job, "second")
		end
		local marks = shop.marks(job.me, job.site)
		kit.log("safe: " .. p.id .. (stirred and " has stirred" or job.index ~= nil and " has not stirred" or ", nobody saw whether it stirred") .. ", marks" .. job.marks .. ", now" .. marks)
		if job.index ~= nil and not stirred then
			p.shut = kit.S.clock + 5
			return finish("The code is right, but it stays shut", true)
		end
		p.open = true
		finish("Safe unlocked", false)
	end
end

Safes.leave = function() finish(nil, false) end

return Safes
