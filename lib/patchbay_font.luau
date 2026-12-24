-- The letters of Patchbay. This file belongs in scripts/lib, next to patchbay_locks.luau. Original art, no game files.
--
-- The letters are dots, 5 wide and 7 high with an eighth row for tails, one byte a column with the lowest bit on
-- top: the plain ASCII set that displays have used for decades. They are painted into a picture once, a few rows a tick.
local FONT = { key = nil, name = "patchbay_font", row = 0, fails = 0, COLS = 16, ROWS = 7, W = 32, H = 40, DOT = 4,
	LAST = 130, SIGNS = { Cross = 127, Circle = 128, Square = 129, Triangle = 130 } } -- after the plain ones, the four signs on a PlayStation controller
FONT.bits = "0000000000" .. "00005F0000" .. "0007000700" .. "147F147F14" .. "242A7F2A12" .. "2313086462" .. "3649562050" .. "0000070000"
	.. "001C224100" .. "0041221C00" .. "2A1C7F1C2A" .. "08083E0808" .. "0080600000" .. "0808080808" .. "0060600000" .. "2010080402"
	.. "3E5149453E" .. "00427F4000" .. "4261514946" .. "2141454B31" .. "1814127F10" .. "2745454539" .. "3C4A494930" .. "0171090503"
	.. "3649494936" .. "064949291E" .. "0036360000" .. "0056360000" .. "0814224100" .. "1414141414" .. "0041221408" .. "0201510906"
	.. "324979413E" .. "7E1111117E" .. "7F49494936" .. "3E41414122" .. "7F4141221C" .. "7F49494941" .. "7F09090901" .. "3E4149497A"
	.. "7F0808087F" .. "00417F4100" .. "2040413F01" .. "7F08142241" .. "7F40404040" .. "7F020C027F" .. "7F0408107F" .. "3E4141413E"
	.. "7F09090906" .. "3E4151215E" .. "7F09192946" .. "4649494931" .. "01017F0101" .. "3F4040403F" .. "1F2040201F" .. "3F4038403F"
	.. "6314081463" .. "0708700807" .. "6151494543" .. "007F414100" .. "0204081020" .. "0041417F00" .. "0402010204" .. "4040404040"
	.. "0001020400" .. "2054545478" .. "7F48444438" .. "3844444420" .. "384444487F" .. "3854545418" .. "087E090102" .. "18A4A4A47C"
	.. "7F08040478" .. "00447D4000" .. "4080847D00" .. "7F10284400" .. "00417F4000" .. "7C04180478" .. "7C08040478" .. "3844444438"
	.. "FC24242418" .. "18242428FC" .. "7C08040408" .. "4854545420" .. "043F444020" .. "3C4040207C" .. "1C2040201C" .. "3C4030403C"
	.. "4428102844" .. "1CA0A0A07C" .. "4464544C44" .. "0008364100" .. "00007F0000" .. "0041360800" .. "1008081008"
	.. "2214081422" .. "1C2222221C" .. "3E2222223E" .. "302C222C30"

-- Whether the dot of a letter is lit. The font's picture has room of one dot around every letter.
FONT.lit = function(glyph, column, line)
	if column < 0 or column > 4 or line < 0 or line > 7 then return false end
	local at = glyph * 10 + column * 2 + 1
	local byte = tonumber(string.sub(FONT.bits, at, at + 1), 16)
	for _ = 1, line do byte = math.floor(byte / 2) end
	return byte % 2 == 1
end

-- Called every tick until the picture is there. clock: in seconds. log: takes a line of text.
FONT.make = function(clock, log)
	if FONT.key ~= nil or FONT.fails >= 3 or type(vise.gameui) ~= "table" or type(vise.gameui.picture_rgba) ~= "function" then return end
	local wide, high = FONT.COLS * FONT.W, FONT.ROWS * FONT.H
	local pixels = FONT.pixels or buffer.create(wide * high * 4)
	FONT.pixels = pixels
	if FONT.row < high then
		-- Four rows of pixels make one row of dots.
		for _ = 1, 2 do
			if FONT.row >= high then break end
			local line = math.floor(FONT.row % FONT.H / FONT.DOT) - 1
			local first = math.floor(FONT.row / FONT.H) * FONT.COLS
			for dot = 0, wide / FONT.DOT - 1 do
				local glyph = first + math.floor(dot / 8)
				local ink = 0x00FFFFFF
				if glyph <= FONT.LAST - 32 and FONT.lit(glyph, dot % 8 - 1, line) then ink = 0xFFFFFFFF end
				for y = FONT.row, FONT.row + FONT.DOT - 1 do
					for x = dot * FONT.DOT, dot * FONT.DOT + FONT.DOT - 1 do buffer.writeu32(pixels, (y * wide + x) * 4, ink) end
				end
			end
			FONT.row = FONT.row + FONT.DOT
		end
		return
	end
	if clock < (FONT.wait or 0) then return end
	local ok, key, why = pcall(vise.gameui.picture_rgba, FONT.name, wide, high, pixels)
	if ok and type(key) == "string" then
		FONT.key, FONT.pixels = key, nil
		log("own letters ready")
	else
		FONT.fails, FONT.wait = FONT.fails + 1, clock + 5
		if FONT.fails >= 3 then log("own letters refused, using the game's: " .. tostring(why or key)) end
	end
end

return FONT
