-- PATCHBAY cash machines: finds them, and makes them spit out their cash. Original code, no game files.
--
-- They are found by sight, as cameras, alarm panels and safes are (lib/patchbay_cams.luau). Once the lock in front of it is open, a machine throws out bundles
-- that lie on the ground until you walk over them. Each goes into your wallet, as real cash and not into BuckMe. People nearby come running, and whoever
-- gets to a bundle first keeps it, one each. The bundles are things of the game, made and moved the way the parts of the Kite are: they do not fall by themselves, and
-- nobody bumps into them.

local Atms = { version = 1, all = {}, loot = {}, jobs = {}, late = {} }

-- level: how hard the lock is and how much is in it. All there are in the catalogue of the game's things in ViceMenu.
Atms.MODELS = {}
for _, name in ipairs({ "03a", "05a", "05b", "bankofliberty_01a", "bluecourt_01a", "conv_01a", "fircroft_01a", "fleeca_01a", "fleeca_02a", "generic_01a", "generic_02a", "heath_01a",
	"hobbsmilford_01a", "leonida_01a", "lombank_01a", "mazebank_01a", "shorefront_01a" }) do table.insert(Atms.MODELS, { name = "prop_am_atm_" .. name, level = 1 }) end
for _, name in ipairs({ "drivethru_03a", "int_06a", "int_bankofliberty_01a", "int_fleeca_01a", "int_lombank_01a", "int_mazebank_01a", "int_shorefront_01a", "int_snb_01a" }) do
	table.insert(Atms.MODELS, { name = "prop_am_atm_" .. name, level = 2 })
end
local BUNDLES = { "prop_am_cs_cash_stack_01a", "prop_am_cs_cash_folded_01a", "prop_am_cs_cash_grab_01a", "prop_am_com_cash_bundle_01e" } -- the first that the game has and that fits
local WALLET = 0x96F2DE61 -- from VISE's notes
local REACH, REFILL, SHUT, LIES = 40, 600, 30, 90 -- metres; seconds until it is full again, until it can be tried again, and until a bundle is gone
local PI = math.pi
local kit, tag, frame = nil, nil, nil

-- given: what lib/patchbay_cams.luau was given, with lock, drop (takes a thing out of the world), pay (into BuckMe) and crowd (people nearby go to something).
Atms.start = function(given, tagger, framer) kit, tag, frame = given, tagger, framer end

local seen = 0

-- hz: how high up it was hit; dx, dy: the way the ray went, so that its front is on the other side.
Atms.note = function(ent, model, hz, dx, dy)
	local x, y, z = kit.coords(ent)
	if x == nil then return end
	local key = math.floor(x + 0.5) .. ":" .. math.floor(y + 0.5)
	local p = Atms.all[key]
	if p == nil then
		p = { x = x, y = y, z = z, id = tag(key), level = model.level, title = "CASH MACHINE", atm = true }
		Atms.all[key], seen = p, seen + 1
		if seen <= 8 then kit.log("cash machine: seen " .. p.id .. ", " .. string.sub(model.name, 13)) end
	end
	p.ent, p.hz, p.dx, p.dy = ent, hz, dx, dy
	frame(p, model.name, hz)
end

Atms.shown = function(out)
	local x, y = kit.coords(kit.player())
	if x == nil then return end
	for key, p in pairs(Atms.all) do
		local far = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)
		if far > 200 * 200 and (p.till or 0) < kit.S.clock then
			Atms.all[key] = nil
		elseif far < REACH * REACH and kit.exists(p.ent) then
			table.insert(out, p)
		end
	end
end

local function empty(p) return p.empty == true and p.till > kit.S.clock end
local function no(text)
	kit.toast(text, true)
	return false
end

-- Where its front is: the side of it that was seen.
local function front(p)
	local n = math.sqrt(p.dx * p.dx + p.dy * p.dy)
	local sx, sy = 0, 1
	if n > 0.01 then sx, sy = -p.dx / n, -p.dy / n end
	local fx, fy = kit.direction(0, kit.heading(p.ent))
	local much = fx * sx + fy * sy
	if math.abs(much) < 0.4 then return sx, sy end
	if much < 0 then return -fx, -fy end
	return fx, fy
end

-- The bundle: what it looks like. false: the game has none of them.
local bundle = nil
local function choose()
	if bundle ~= nil then return end
	bundle = false
	for _, name in ipairs(BUNDLES) do
		local model = vise.mm3_64(name)
		local ok, there = kit.call("STREAMING::IS_MODEL_VALID", "u64->b", model)
		if bundle == false and ok and there == true then
			local w, l, h = kit.measure(model)
			if w ~= nil and math.max(w, l, h) > 0.06 and math.max(w, l, h) < 0.6 then bundle = model end
		end
	end
	kit.log("cash machine: " .. (bundle and "bundles are model " .. bundle or "no bundle fits, so it pays right into the wallet"))
end

-- Says how much it is by now, on one line that counts up. Not only at the end: that is when the last bundle is gone, up to a minute and a half later.
local function tell(job)
	-- Without a display of its own the game says it, one after the other for 4 s each, so there it waits until no more is picked up.
	if kit.ctl.plain() and job.due == nil or job.due ~= nil and kit.S.clock < job.due then
		job.due = kit.S.clock + 1.5
		return
	end
	job.due = nil
	local said = kit.S.toasts
	for i = #said, 1, -1 do
		if said[i] == job.said then table.remove(said, i) end
	end
	if job.got > 0 then kit.toast("You got $" .. job.got .. " in cash" .. (job.lost > 0 and ", others $" .. job.lost or ""))
	else kit.toast("Others got $" .. job.lost, true) end
	job.said = said[#said]
end

local function earn(job, amount)
	local ok, balance = kit.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount)
	if ok and type(balance) == "number" and balance >= 0 or kit.pay(amount) then
		job.got = job.got + amount
		tell(job)
	end
end

local function worth(job) return 40 + math.random(0, 12) * 5 * job.p.level end -- of one bundle

local function begin(p, me)
	choose()
	local fx, fy = front(p)
	local many = 6 + p.level * 2
	local job = { p = p, fx = fx, fy = fy, left = many, many = many, asked = {}, got = 0, lost = 0, from = kit.S.clock, next = 0, people = {} }
	-- The ground in front of it: the lowest of three spots, as somebody may stand there.
	for i = -1, 1 do
		local x, y = p.x + fx * 1.1 - fy * i * 0.8, p.y + fy * 1.1 + fx * i * 0.8
		local hit, _, _, _, low = kit.probe(x, y, p.hz + 0.2, x, y, p.hz - 3)
		if hit and (job.ground == nil or low < job.ground) then job.ground = low end
	end
	if job.ground == nil then
		local _, _, z = kit.coords(me)
		job.ground = (z or p.hz) - 1
	end
	p.empty, p.till = true, kit.S.clock + REFILL
	if not bundle then
		job.left = 0
		earn(job, many * 40 * (p.level + 1))
		table.insert(Atms.jobs, job)
		return
	end
	kit.toast("It pays out: grab the cash")
	-- Nobody has been seen to send people to a thing of the map itself, so that is under guard.
	if kit.guard("atm_state") then job.people = kit.crowd(p.ent, 3) end
	table.insert(Atms.jobs, job)
end

local JACKPOT = { id = "jackpot", name = "Jackpot", cost = 3, trace = 10, about = "It spits out cash, people come running", only = function(t) return t.cam.atm and not empty(t.cam) end }
JACKPOT.run = function(t)
	local p, me = t.cam, kit.player()
	local x, y = kit.coords(me)
	if x == nil then return false end
	if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) > REACH * REACH then return no("Too far: get within " .. REACH .. " m") end
	local left = math.ceil((p.till or 0) - kit.S.clock)
	if left > 0 then return no("It has locked up for another " .. left .. " s") end
	kit.lock("Jackpot", p.level, nil, function(free)
		if free then
			kit.S.charge = kit.S.charge + JACKPOT.cost
			kit.toast("Fast work: charge returned")
		end
		if not kit.exists(p.ent) then return no("Signal lost") end
		begin(p, kit.player())
	end, function()
		p.empty, p.till = false, kit.S.clock + SHUT
		kit.toast("The machine locks up for " .. SHUT .. " s", true)
	end)
	return true
end
Atms.hacks = { JACKPOT, { id = "atmempty", name = "Machine is empty", about = "It is filled up again after a while", cost = 0, trace = 0, only = function(t) return t.cam.atm and empty(t.cam) end,
	run = function(t) return no("Empty, filled up again in " .. math.ceil((t.cam.till - kit.S.clock) / 60) .. " min") end } }

-- One comes out: thrown in an arc to a spot in front of it.
local function throw(job, ent)
	local p = job.p
	local turn, far = (math.random() - 0.5) * 2, 0.7 + math.random() * 1.3
	local dx, dy = job.fx * math.cos(turn) - job.fy * math.sin(turn), job.fx * math.sin(turn) + job.fy * math.cos(turn)
	local x, y, z = p.x + job.fx * 0.35, p.y + job.fy * 0.35, job.ground + 1
	if kit.blocked(x, y, z, x + dx * far, y + dy * far, z) then far = 0.5 end
	local tx, ty = x + dx * far, y + dy * far
	local hit, _, _, _, floor = kit.probe(tx, ty, z, tx, ty, z - 2.5)
	if hit and floor > job.ground + 0.4 then floor = job.ground end -- on somebody's head, or a car
	kit.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
	kit.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, false, false, false)
	kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)
	kit.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, math.random() * 2 * PI)
	table.insert(Atms.loot, { ent = ent, job = job, x = x, y = y, z = z, tx = tx, ty = ty, tz = (hit and floor or job.ground) + 0.02, t = 0, long = 0.4 + far * 0.2,
		worth = worth(job) })
	kit.sound("note_" .. (job.many - job.left) % 6 + 1)
end

-- The game gives no handle for what it makes, so it is looked for where it was asked for.
local function look_for(a)
	local found = nil
	for _, mission in ipairs({ true, false }) do
		local ok, h = kit.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", a.x, a.y, a.z, 0.12, bundle, "0x0000000000000000", mission)
		if found == nil and ok and kit.exists(h) then found = h end
	end
	for _, it in ipairs(Atms.loot) do
		if it.ent == found then found = nil end
	end
	return found
end

local function pay_out(job)
	local p, clock = job.p, kit.S.clock
	for i = #job.asked, 1, -1 do
		local a = job.asked[i]
		local found = look_for(a)
		if found ~= nil then
			table.remove(job.asked, i)
			throw(job, found)
		elseif clock - a.at > 8 then
			table.insert(Atms.late, table.remove(job.asked, i))
			earn(job, worth(job)) -- it does not come, or too late
		end
	end
	if job.left > 0 and clock >= job.next and #job.asked < 3 then
		-- Made inside the machine, where nobody sees it, each at a height of its own so that they can be told apart.
		job.next = clock + 0.35
		local a = { x = p.x, y = p.y, z = job.ground + 0.5 + job.left % 4 * 0.3, at = clock }
		local ok, taken = kit.call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", bundle, a.x, a.y, a.z, false)
		job.left = job.left - 1
		if ok and taken ~= 0 then table.insert(job.asked, a) else earn(job, worth(job)) end
	end
end

local function gone(i)
	local it = table.remove(Atms.loot, i)
	kit.drop(it.ent)
	return it
end

-- Every tick. dt: seconds.
Atms.tend = function(dt)
	for i = #Atms.late, 1, -1 do
		local a = Atms.late[i]
		if kit.S.clock >= (a.look or 0) then
			a.look = kit.S.clock + 0.5
			local found = look_for(a)
			if found ~= nil then kit.drop(found) end
			if found ~= nil or kit.S.clock - a.at > 120 then table.remove(Atms.late, i) end
		end
	end
	if #Atms.jobs == 0 and #Atms.loot == 0 then return end
	local x, y, z = kit.coords(kit.player())
	for i = #Atms.loot, 1, -1 do
		local it = Atms.loot[i]
		it.t = it.t + dt
		if not kit.exists(it.ent) then
			table.remove(Atms.loot, i)
		elseif it.t < it.long or not it.down then
			local k = math.min(1, it.t / it.long)
			it.down = k == 1
			-- Up a little first, then down.
			local high = it.z + (it.tz - it.z) * k + k * (1 - k) * 1.1
			kit.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", it.ent, it.x + (it.tx - it.x) * k, it.y + (it.ty - it.y) * k, high, false, false, false)
		elseif x ~= nil and (it.tx - x) * (it.tx - x) + (it.ty - y) * (it.ty - y) < 1.3 * 1.3 and math.abs(z - it.tz) < 2 then
			gone(i)
			earn(it.job, it.worth)
			kit.sound("note_" .. math.random(3, 6))
		elseif it.t > LIES then
			gone(i)
		else
			local people = it.job.people
			for n = #people, 1, -1 do
				local px, py = nil, nil
				if Atms.loot[i] == it and kit.exists(people[n]) then px, py = kit.coords(people[n]) end
				if px ~= nil and (it.tx - px) * (it.tx - px) + (it.ty - py) * (it.ty - py) < 0.9 * 0.9 then
					gone(i)
					table.remove(people, n)
					it.job.lost = it.job.lost + it.worth
					tell(it.job)
				end
			end
		end
	end
	for i = #Atms.jobs, 1, -1 do
		local job, lying = Atms.jobs[i], false
		pay_out(job)
		if job.due ~= nil and kit.S.clock >= job.due then tell(job) end
		for _, it in ipairs(Atms.loot) do lying = lying or it.job == job end
		if lying then
			kit.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", job.p.x + job.fx * 1.2, job.p.y + job.fy * 1.2, job.ground + 0.5, 90, 235, 120, 0.8, 3.5)
		elseif job.left == 0 and #job.asked == 0 and job.due == nil then
			table.remove(Atms.jobs, i)
			kit.log("cash machine: " .. job.p.id .. ", $" .. job.got .. " for you, $" .. job.lost .. " for others, done after " .. math.floor(kit.S.clock - job.from) .. " s")
			if job.got == 0 and job.lost == 0 then kit.toast("The cash is gone", true) end -- all else has been said by now
		end
	end
end

Atms.leave = function()
	while #Atms.loot > 0 do gone(#Atms.loot) end
	Atms.jobs = {}
end

return Atms
