-- Who the people of the city are, for Patchbay. This file belongs in scripts/lib. All of it is invented, except the names of
-- the models that are police and guards: those are from the list in VISE's menu (from Kerosene, MIT).

local People = {}

local FIRST = { "Ade", "Bryn", "Cass", "Dov", "Emi", "Farrow", "Gil", "Hollis", "Ines", "Juno", "Kit", "Lior",
	"Marlo", "Nico", "Oakley", "Perrin", "Quill", "Remy", "Sol", "Tamsin" }
local LAST = { "Abara", "Birch", "Calloway", "Dunmore", "Estrada", "Fenn", "Garrow", "Hale", "Ibarra", "Jessup",
	"Kwan", "Lindqvist", "Moreau", "Nakata", "Osei", "Pruitt", "Rook", "Sandoval", "Tran", "Voss" }
local WORK = { "Pool cleaner", "Night-shift baker", "Boat insurer", "Karaoke host", "Tile fitter", "Airport barber",
	"Mattress reviewer", "Crab wholesaler", "Substitute teacher", "Wedding DJ", "Lift inspector", "Dog groomer" }
local QUIRK = { "Owes a friend a kayak", "Owns eleven identical shirts", "Fakes a limp at work",
	"Banned from one bingo hall", "Writes angry letters to weather apps", "Has never finished a book",
	"Rents out a parking spot they do not own", "Collects hotel pens", "Secretly hates the beach",
	"Runs a fan page for a bridge", "Three unpaid parking tickets", "Practises speeches in the car" }

-- Made up from the bytes of a handle, so that somebody always is the same person.
People.invent = function(ent)
	local h = 7
	for i = 1, #ent do h = (h * 31 + string.byte(ent, i)) % 1000003 end
	return {
		name = FIRST[h % #FIRST + 1] .. " " .. LAST[math.floor(h / 20) % #LAST + 1],
		work = WORK[math.floor(h / 7) % #WORK + 1],
		quirk = QUIRK[math.floor(h / 13) % #QUIRK + 1],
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

return People
