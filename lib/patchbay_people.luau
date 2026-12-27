-- Who the people of the city are, for Patchbay. This file belongs in scripts/lib. All of it is invented, except the names of
-- the models that are police and guards: those are from the list in VISE's menu (from Kerosene, MIT). Many first and last names are
-- ones that are common in Florida; who gets which is chance, and nobody real is meant.

local People = {}

local FIRST = { "Ade", "Bryn", "Cass", "Dov", "Emi", "Farrow", "Gil", "Hollis", "Ines", "Juno", "Kit", "Lior", "Marlo", "Nico", "Oakley",
	"Perrin", "Quill", "Remy", "Sol", "Tamsin", "Robert", "William", "Kevin", "Brandon", "Travis", "Dwayne", "Earl", "Bobby",
	"Tyrone", "Darnell", "Jose", "Luis", "Carlos", "Jorge", "Julio", "Miguel", "Alejandro", "Javier", "Raul", "Ernesto",
	"Lazaro", "Orlando", "Mateo", "Santiago", "Andres", "Jean", "Jacques", "Wilner", "Mary", "Linda", "Patricia", "Barbara",
	"Jessica", "Brittany", "Tiffany", "Savannah", "Daisy", "Destiny", "Shanice", "Maria", "Ana", "Rosa", "Carmen", "Yolanda",
	"Yesenia", "Marisol", "Isabella", "Sofia", "Valentina", "Camila", "Dayana", "Marie" }
local LAST = { "Abara", "Birch", "Calloway", "Dunmore", "Estrada", "Fenn", "Garrow", "Hale", "Ibarra", "Jessup", "Kwan", "Lindqvist",
	"Moreau", "Nakata", "Osei", "Pruitt", "Rook", "Sandoval", "Tran", "Voss", "Rodriguez", "Garcia", "Gonzalez", "Hernandez",
	"Martinez", "Perez", "Diaz", "Sanchez", "Alvarez", "Gutierrez", "Ramirez", "Torres", "Morales", "Ortiz", "Cruz",
	"Castillo", "Vega", "Valdes", "Acosta", "Cardenas", "Delgado", "Fuentes", "Figueroa", "Quintero", "Leon", "Mendoza",
	"Rojas", "Navarro", "Smith", "Johnson", "Williams", "Jones", "Davis", "Miller", "Wilson", "Thomas", "Harris", "Moore",
	"Taylor", "Anderson", "Robinson", "Walker", "Green", "Crawford", "Hendry", "Joseph", "Pierre", "Charles", "Louis",
	"Baptiste", "Francois", "Toussaint" }
local WORK = { "Pool cleaner", "Night-shift baker", "Boat insurer", "Karaoke host", "Tile fitter", "Airport barber", "Mattress reviewer",
	"Crab wholesaler", "Substitute teacher", "Wedding DJ", "Lift inspector", "Dog groomer", "Airboat guide", "Gator wrangler",
	"Key lime pie baker", "Theme park mascot", "Citrus grower", "Cruise ship dancer", "Sandwich cook", "Storm shutter fitter",
	"Jet ski mechanic", "Golf cart seller", "Shrimp boat deckhand", "Retirement home DJ", "Beach chair renter",
	"Real estate agent", "Bail bond clerk", "Lifeguard", "Nail artist", "Condo board president", "Food truck owner",
	"Cigar roller", "Manatee counter", "Scuba instructor", "Roofer", "Swamp tour driver", "Smoothie taster", "Yacht cleaner" }
local QUIRK = { "Owes a friend a kayak", "Owns eleven identical shirts", "Fakes a limp at work", "Banned from one bingo hall",
	"Writes angry letters to weather apps", "Has never finished a book", "Rents out a parking spot they do not own",
	"Collects hotel pens", "Secretly hates the beach", "Runs a fan page for a bridge", "Three unpaid parking tickets",
	"Practises speeches in the car", "Feeds a gator behind the condo", "Plays dominoes for money in the park",
	"Fishes off the pier, catches nothing", "Restores airboats at weekends", "Dances salsa in the kitchen",
	"Grills through every hurricane", "Breeds orchids and names each one", "Collects lawn flamingos",
	"Walks an iguana on a leash", "Paints sunsets, only sunsets", "Races golf carts at night",
	"Combs the beach with a metal detector", "Knows every early bird special", "Sings karaoke in three languages",
	"Builds model cruise ships", "Rates key lime pies online", "Never misses a rocket launch", "Swears the pool is haunted",
	"Plays pickleball five times a week", "Teaches a parrot to swear", "Has a garage full of storm noodles",
	"Goes water-skiing in jeans", "Hunts pythons on days off", "Thinks the manatees are listening", "Sunburnt since 2009",
	"Surfs, mostly under water" }

-- Made up from the bytes of a handle, so that somebody always is the same person.
People.invent = function(ent)
	local h = 7
	for i = 1, #ent do h = (h * 31 + string.byte(ent, i)) % 1000003 end
	-- Stirred once more for each, so that people who come one after the other have nothing in common.
	local function pick(list, k) return list[math.floor((h * k + 77) % 1000003 / 11) % #list + 1] end
	return {
		name = pick(FIRST, 7919) .. " " .. pick(LAST, 104729),
		work = pick(WORK, 1299709),
		quirk = pick(QUIRK, 15487),
		bank = 60 + math.floor((math.floor(h / 3) % 100) * (math.floor(h / 3) % 100) / 5), -- most have a little, a few a lot: up to about $2,000
	}
end

-- What the models of police and guards do. The police ones are put together from district and job, and the few that do not
-- exist do no harm.
People.duties = function()
	local duty = {}
	local function add(name, what) duty[vise.mm3_64(name)] = what end
	for _, place in ipairs({ "ab", "bv", "ca", "ha", "kc", "kl", "lc", "lx", "mc", "pg", "vb", "vc", "vd", "wb", "ws" }) do
		for _, job in ipairs({ "dispatch", "ambient", "boat", "bike", "helicopter", "beach", "airport", "lighttactical", "airporttacticallight" }) do
			add("s_m_x_" .. place .. "_police" .. job .. "_00", "Police officer")
			add("s_f_x_" .. place .. "_police" .. job .. "_00", "Police officer")
		end
		add("s_m_x_" .. place .. "_tacticalheavy_00", "Police officer")
		add("s_m_x_" .. place .. "_tacticallight_00", "Police officer")
	end
	for _, name in ipairs({ "armoredswat", "lightarmoredswat", "coastguard", "coastguardboat", "coastguardtacticalheavy",
		"coastguardtacticallight", "elitecoastguard", "elitecoastguardheavy", "elitecoastguardlight", "parkranger", "wildernessranger" }) do
		add("s_m_x_aa_" .. name .. "_00", "Officer on duty")
		add("s_f_x_aa_" .. name .. "_00", "Officer on duty")
	end
	for _, name in ipairs({ "securityguard", "securityguardbank", "securityguardprison", "securityguardwarehouse", "securityguardzoo",
		"securityguardgolfmarshal", "sprunksecurity", "lplsecurity", "officeworkersecurityreception", "privatesecurityhigh",
		"privatesecurityhighend", "bouncerlow" }) do
		add("s_m_x_aa_" .. name .. "_00", "Security guard")
		add("s_f_x_aa_" .. name .. "_00", "Security guard")
	end
	for _, name in ipairs({ "s_m_m_aa_bouncerhigh_00", "s_m_m_guard_prison_00", "s_f_m_prison_guard_00", "s_m_x_di_privatesecurity_00",
		"s_f_x_di_privatesecurity_00", "s_m_x_privatesecuritybodyguard_00", "s_m_x_cellerica_security", "s_m_x_cellerica_security_01",
		"s_m_x_yh_yhotelstaffsecurityexterior_00", "s_m_x_yh_yhotelstaffsecurityinterior_00", "g_m_m_penthouse_security_00",
		"g_m_m_penthouse_security_01" }) do add(name, "Security guard") end
	return duty
end

-- People near armed police give themselves up in this game: down on their knees with their hands up, although nobody wants anything from them. While officers
-- fetch somebody, those around are told not to, with the flag the game has for it (PCF_DisableSurrender in VISE's notes). Whoever goes down all the same gets up
-- again and runs, and notices nothing more. Once the officers are off, everybody is as before.
local NO_SURRENDER, NEAR, CLOSE = 801, 35, 20
local folk, many, raised, turn, list = {}, 0, 0, 0, nil

-- A few at a time as well, or all of them when the mod ends.
local function as_before(kit, all)
	local n = 0
	for ped, w in pairs(folk) do
		if n == 8 and not all then return end
		n, folk[ped] = n + 1, nil
		if kit.exists(ped) then
			if w.set then kit.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_SURRENDER, false) end
			if w.deaf then kit.deaf(ped, false) end
		end
	end
	kit.log("police and passers-by: " .. many .. " kept from giving themselves up, " .. raised .. " of them got up from their knees")
	folk, many, raised, list = {}, 0, 0, nil
end

-- Down: by how high the head is above the ground, twice in a row, of someone who was seen to stand. Who sits there all along is left alone.
local function look(kit, ped, w, from)
	local _, up = kit.lying(ped)
	if up == nil then return end
	if up > 1.4 then
		w.stood, w.low = true, 0
	elseif w.stood and up > 0.5 and up < 1.3 then
		w.low = w.low + 1
		if w.low < 2 then return end
		w.deaf, raised = true, raised + 1
		kit.deaf(ped, true)
		kit.redo(ped, function(p)
			if kit.exists(from) then kit.call("TASK::TASK_FLEE_PED", "h,h,i32,u64->", p, from, 0, "0x0000000000000000") end
		end)
	end
end

-- Every tick, as long as officers are here for somebody. It ends when they drive off. over: the mod ends.
-- A few at a time, so that no single moment has much to do: not while a road is looked for, and either who is there or what they do.
People.calm = function(kit, over)
	local S, spots = kit.S, {}
	for _, squad in ipairs(S.squads) do
		for _, map in pairs(squad.car ~= nil and { squad.car.map, squad.car.hunt } or {}) do
			if not map.ready then return end
		end
		if squad.kind == "police" and (squad.car == nil or squad.car.stage ~= "leave") then
			local x, y, z = kit.coords(squad.target)
			if x ~= nil then table.insert(spots, { x = x, y = y, z = z, ent = squad.target }) end
		end
	end
	if #spots == 0 then
		if many > 0 then as_before(kit, over) end
		return
	end
	if list == nil then
		list = kit.folk(4) or {}
		return
	end
	local here, left = list, 2
	list = nil
	for _ = 1, math.min(8, #here) do
		if left == 0 then return end
		turn = turn % #here + 1
		local ped = here[turn]
		local x, y, z = kit.coords(ped)
		for _, spot in ipairs(spots) do
			local far = x ~= nil and (x - spot.x) * (x - spot.x) + (y - spot.y) * (y - spot.y) + (z - spot.z) * (z - spot.z) or 1000000
			local w = folk[ped]
			if w == nil and far < NEAR * NEAR and ped ~= spot.ent and kit.free(ped) then
				w = { low = 0, at = 0 }
				folk[ped], many, left = w, many + 1, left - 1
				local ok, set = kit.call("PED::GET_PED_CONFIG_FLAG", "h,i32->b", ped, NO_SURRENDER)
				if ok and set ~= true then
					w.set = true
					kit.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, NO_SURRENDER, true)
				end
			end
			if w ~= nil and not w.deaf and far < CLOSE * CLOSE and S.clock >= w.at and S.acting[ped] == nil then
				w.at, left = S.clock + 0.7, left - 1
				look(kit, ped, w, spot.ent)
			end
		end
	end
end

return People
