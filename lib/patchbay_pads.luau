-- PATCHBAY pads: the buttons of every controller that is connected. Original code.
--
-- VISE reads one controller, the first it finds, while the game listens to all of them. With two connected (tried with an Xbox Series X and an Xbox One
-- controller on, 2026-12-23) the one in your hands can be the one VISE does not read: the game goes along and the mod does nothing. patchbay-panel.asi
-- reads them all, puts them together, and sends that whenever something changes, but only while there is more than one. Otherwise, and without the
-- plugin, everything here is what VISE says. Used in place of vise.input, with the same names.

local Pads = { version = 1 }

local BIT = { DPAD_UP = 1, DPAD_DOWN = 2, DPAD_LEFT = 4, DPAD_RIGHT = 8, START = 16, BACK = 32, LS = 64, RS = 128, LB = 256, RB = 512, A = 4096, B = 8192, X = 16384, Y = 32768 }
local AXIS = { LT = 2, RT = 3, LX = 4, LY = 5, RX = 6, RY = 7 }
local all = nil -- buttons as one number, then the triggers and sticks in thousandths; nil: one controller at most

pcall(function()
	vise.events.on("patchbay.pads", function(text)
		all = nil
		if type(text) ~= "string" then return end
		local list = {}
		for word in string.gmatch(text, "%S+") do
			local n = tonumber(word)
			if n ~= nil then table.insert(list, n) end
		end
		if #list == 7 then all = list end
	end)
end)

Pads.pad_connected = function() return all ~= nil or type(vise.input.pad_connected) == "function" and vise.input.pad_connected() == true end

Pads.pad_type = function()
	if all ~= nil then return "xbox" end
	return type(vise.input.pad_type) == "function" and vise.input.pad_type() or "xbox"
end

Pads.pad_is_down = function(name)
	if type(vise.input.pad_is_down) == "function" and vise.input.pad_is_down(name) == true then return true end
	return all ~= nil and BIT[name] ~= nil and math.floor(all[1] / BIT[name]) % 2 == 1
end

Pads.pad_axis = function(name)
	if all ~= nil and AXIS[name] ~= nil then return all[AXIS[name]] / 1000 end
	return type(vise.input.pad_axis) == "function" and vise.input.pad_axis(name) or 0
end

return Pads
