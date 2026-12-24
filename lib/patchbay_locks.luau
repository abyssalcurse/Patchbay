-- The locks of Patchbay: four small games that stand in front of the big hacks, and a fifth for the code of a safe. This file belongs in scripts/lib.
-- Original code and art, no game files.
--
-- Nothing in here touches the game. patchbay.luau hands in the buttons and the time, plays the sounds a lock asks for,
-- and lends its own brushes for the drawing. Written, like the mod, in the part of Luau that plain Lua also accepts.
--
-- Every lock has one clock and every mistake costs time. Opened before the mark on the clock, the hack is free.

local Locks = { KINDS = { "route", "timing", "chase", "echo" }, SIZE = 280 } -- a board is 280 by 280
local SIZE = Locks.SIZE

-- Directions everywhere in this file: 1 up, 2 down, 3 left, 4 right.
local WAYS = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }
local BACK = { 2, 1, 4, 3 }

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

-- 1 to n in a random order.
local function shuffled(n)
	local out = {}
	for i = 1, n do table.insert(out, math.random(1, i), i) end
	return out
end

-- The cell next to one on a board of n by n, or nil at the edge. Cells are counted from 1, row by row.
local function beside(at, way, n)
	local col, row = (at - 1) % n + WAYS[way][1], math.floor((at - 1) / n) + WAYS[way][2]
	if col < 0 or col >= n or row < 0 or row >= n then return nil end
	return row * n + col + 1
end

local function say(p, name)
	table.insert(p.sounds, name)
end

local function note(p, n)
	say(p, "note_" .. math.floor(clamp(n, 1, 6)))
end

local function finish(p, how)
	p.over, p.wait = how, 0.9
	p.free = how == "won" and p.left >= p.mark
	say(p, how)
end

local function slip(p, seconds)
	p.left, p.red = p.left - seconds, 0.4
	say(p, "bad")
end

---------------------------------------------------------------- route: turn the wires

-- A tile is four sides, true where a wire leaves it.
local route = { time = { 40, 46, 58 }, goal = "Turn the wires: the keys and the way out all need power." }

-- A quarter turn clockwise.
route.turn = function(t)
	return { t[3], t[4], t[2], t[1] }
end

-- What has power, as steps from the way in. Also: whether that opens it, and how many keys and tiles are lit.
route.power = function(p)
	local lit, queue, next_one, keys = {}, {}, 1, 0
	if p.tiles[p.entry][3] then lit[p.entry], queue[1] = 0, p.entry end
	while queue[next_one] ~= nil do
		local at = queue[next_one]
		next_one = next_one + 1
		for way = 1, 4 do
			local to = p.tiles[at][way] and beside(at, way, p.n) or nil
			if to ~= nil and lit[to] == nil and p.tiles[to][BACK[way]] then
				lit[to] = lit[at] + 1
				table.insert(queue, to)
			end
		end
	end
	local open = lit[p.exit] ~= nil and p.tiles[p.exit][4]
	for _, i in ipairs(p.keys) do
		if lit[i] ~= nil then keys = keys + 1 else open = false end
	end
	return lit, open, keys, #queue
end

-- Lays one board. Returns false when it is too easy or too much, and another one is laid.
route.lay = function(p)
	local n, want = p.n, p.level == 1 and 1 or 2
	local cells = n * n
	p.entry, p.exit, p.keys, p.tiles, p.twist = math.random(0, n - 1) * n + 1, math.random(1, n) * n, {}, {}, {}
	-- A tree over the whole board, grown at random from the way in. Only the branches that lead somewhere stay.
	local parent, by, edge = { [p.entry] = 0 }, {}, {}
	local function grow(at)
		for way = 1, 4 do
			local to = beside(at, way, n)
			if to ~= nil and parent[to] == nil then table.insert(edge, { at, way, to }) end
		end
	end
	grow(p.entry)
	while #edge > 0 do
		local e = table.remove(edge, math.random(1, #edge))
		if parent[e[3]] == nil then
			parent[e[3]], by[e[3]] = e[1], e[2]
			grow(e[3])
		end
	end
	local used, count = {}, 0
	for i = 1, cells do p.tiles[i] = { false, false, false, false } end
	local function wire(from)
		local at = from
		while at ~= 0 and not used[at] do
			used[at], count = true, count + 1
			local up = parent[at]
			if up ~= 0 then
				p.tiles[up][by[at]] = true
				p.tiles[at][BACK[by[at]]] = true
			end
			at = up
		end
	end
	wire(p.exit)
	p.tiles[p.entry][3], p.tiles[p.exit][4] = true, true
	for _, i in ipairs(shuffled(cells)) do
		if #p.keys < want and not used[i] then
			table.insert(p.keys, i)
			wire(i)
		end
	end
	if #p.keys < want or count < n * 2 or count > n * 3 + 1 then return false end
	local wrong = 0
	for i = 1, cells do
		if not used[i] then
			-- Wires that lead nowhere, to look alike.
			local shape = math.random(1, 5)
			p.tiles[i] = { true, shape <= 2 or shape == 5, false, shape >= 3 }
		end
		p.twist[i] = math.random(0, 3)
		for _ = 1, p.twist[i] do p.tiles[i] = route.turn(p.tiles[i]) end
		if used[i] and p.twist[i] > 0 then wrong = wrong + 1 end
	end
	local _, open = route.power(p)
	return wrong >= n and not open
end

route.new = function(p)
	p.n = p.level == 3 and 5 or 4
	for _ = 1, 200 do
		if route.lay(p) then break end
	end
	p.at, p.since = p.entry, {}
	p.lit, p.open, p.have, p.count = route.power(p)
end

route.step = function(p, input)
	if input.move ~= nil then
		local col, row = (p.at - 1) % p.n + WAYS[input.move][1], math.floor((p.at - 1) / p.n) + WAYS[input.move][2]
		p.at = row % p.n * p.n + col % p.n + 1
	end
	if not input.ok then return end
	p.tiles[p.at] = route.turn(p.tiles[p.at])
	say(p, "turn")
	local lit, open, keys, count = route.power(p)
	for i, far in pairs(lit) do
		-- The light runs through what has just been linked.
		if p.lit[i] == nil then p.since[i] = p.age + math.max(0, far - (lit[p.at] or far)) * 0.045 end
	end
	if keys > p.have then note(p, 4 + keys) elseif count > p.count then note(p, count / 3) end
	p.lit, p.open, p.have, p.count = lit, open, keys, count
	if open then finish(p, "won") end
end

route.draw = function(p, b)
	local n = p.n
	local c = SIZE / n
	for i = 0, n do
		b.rect(0, i * c - 0.5, SIZE, 1, b.ink, 0.15)
		b.rect(i * c - 0.5, 0, 1, SIZE, b.ink, 0.15)
	end
	local x, y = (p.at - 1) % n * c, math.floor((p.at - 1) / n) * c
	b.rect(x + 1, y + 1, c - 2, c - 2, b.hot, 0.2)
	for _, e in ipairs({ { 0, 0, c, 2 }, { 0, c - 2, c, 2 }, { 0, 0, 2, c }, { c - 2, 0, 2, c } }) do
		b.rect(x + e[1], y + e[2], e[3], e[4], b.hot, 0.9)
	end
	b.rect(-20, (math.floor((p.entry - 1) / n) + 0.5) * c - 4, 20, 8, b.hot, 1)
	b.rect(SIZE, (math.floor((p.exit - 1) / n) + 0.5) * c - 4, 20, 8, p.open and b.hot or b.ink, p.open and 1 or 0.45)
	for i, t in ipairs(p.tiles) do
		local mx, my = ((i - 1) % n + 0.5) * c, (math.floor((i - 1) / n) + 0.5) * c
		local on = p.lit[i] ~= nil and p.age >= (p.since[i] or 0)
		local ink, a = on and b.hot or b.ink, on and 1 or 0.4
		if t[3] or t[4] then
			local from, to = t[3] and -c / 2 or -3, t[4] and c / 2 or 3
			b.rect(mx + from, my - 3, to - from, 6, ink, a)
		end
		if t[1] or t[2] then
			local from, to = t[1] and -c / 2 or -3, t[2] and c / 2 or 3
			b.rect(mx - 3, my + from, 6, to - from, ink, a)
		end
	end
	for _, i in ipairs(p.keys) do
		local mx, my = ((i - 1) % n + 0.5) * c, (math.floor((i - 1) / n) + 0.5) * c
		local on = p.lit[i] ~= nil and p.age >= (p.since[i] or 0)
		b.rect(mx - 11, my - 11, 22, 22, on and b.hot or b.ink, 1)
		if not on then b.rect(mx - 8, my - 8, 16, 16, b.back, 1) end
		b.rect(mx - 4, my - 4, 8, 8, on and b.back or b.ink, 1)
	end
end

---------------------------------------------------------------- timing: stop the bar in the gate

local timing = { time = { 14, 15, 17 }, goal = "Stop the bar inside the gate. A miss drops you one row." }

timing.new = function(p)
	p.rows, p.row, p.stun = {}, 1, 0
	local pass = 1.55 - 0.12 * p.level -- seconds from one side to the other
	for i = 1, 3 + p.level do
		local wide = (0.36 - 0.05 * p.level - 0.012 * i) / pass -- so that the bar is inside for that many seconds
		local drift = (p.level > 1 and i > 1 + p.level) and 0.08 or 0 -- the last two gates move as well
		table.insert(p.rows, { wide = wide, drift = drift, pass = pass, t = math.random(0, 1) * pass,
			at = 0.12 + drift + wide / 2 + math.random() * (0.76 - 2 * drift - wide) })
		pass = pass * 0.93
	end
end

-- Where the bar of a row is, or was a moment ago: 0 is left, 1 is right.
timing.bar = function(row, ago)
	local k = math.max(0, row.t - ago) / row.pass % 2
	return k > 1 and 2 - k or k
end

timing.gate = function(p, row)
	return row.at + row.drift * math.sin(p.age * 1.7)
end

timing.step = function(p, input, dt)
	local row = p.rows[p.row]
	row.t, p.stun = row.t + dt, p.stun - dt
	if not input.ok or p.stun > 0 then return end
	-- What you see is a picture or two old, so where the bar has just been counts too.
	local gate, inside = timing.gate(p, row), false
	for _, ago in ipairs({ 0, 0.035, 0.07 }) do
		inside = inside or math.abs(timing.bar(row, ago) - gate) <= row.wide / 2
	end
	if inside then
		row.stopped, row.held = clamp(timing.bar(row, 0.035), gate - row.wide / 2, gate + row.wide / 2), gate
		p.row = p.row + 1
		note(p, p.row - 1)
		if p.row > #p.rows then finish(p, "won") end
	else
		p.stun, p.row = 0.35, math.max(1, p.row - 1)
		slip(p, 1)
	end
end

timing.draw = function(p, b)
	local high = SIZE / #p.rows
	for i, row in ipairs(p.rows) do
		local mid = SIZE - (i - 0.5) * high
		local done, now = i < p.row, i == p.row
		local gate = done and row.held or timing.gate(p, row)
		b.rect(0, mid - 1, SIZE, 2, b.ink, now and 0.5 or 0.2)
		b.rect((gate - row.wide / 2) * SIZE, mid - high * 0.3, row.wide * SIZE, high * 0.6, b.hot, done and 0.9 or now and 0.4 or 0.12)
		if done then
			b.rect(row.stopped * SIZE - 2, mid - high * 0.3, 4, high * 0.6, b.back, 0.9)
		elseif now then
			b.rect(timing.bar(row, 0) * SIZE - 3, mid - high * 0.42, 6, high * 0.84, p.red > 0 and b.bad or b.ink, 1)
		end
	end
end

---------------------------------------------------------------- chase: the keys, then out

local chase = { time = { 24, 24, 28 }, goal = "You are white. Take the green keys, get out, avoid red.",
	N = 7, MORE = 5, PACE = 0.15, HUNT = { 0.48, 0.38, 0.55 } } -- seconds a cell takes you, and the tracer at each level

-- How far every cell is from one, on foot.
chase.far = function(p, from)
	local far, queue, next_one = { [from] = 0 }, { from }, 1
	while queue[next_one] ~= nil do
		local at = queue[next_one]
		next_one = next_one + 1
		for way = 1, 4 do
			local to = p.open[at][way] and beside(at, way, chase.N) or nil
			if to ~= nil and far[to] == nil then
				far[to] = far[at] + 1
				table.insert(queue, to)
			end
		end
	end
	return far
end

chase.new = function(p)
	local n = chase.N
	local cells = n * n
	p.open = {}
	for i = 1, cells do p.open[i] = { false, false, false, false } end
	local function join(at, way, to)
		p.open[at][way], p.open[to][BACK[way]] = true, true
	end
	local stack = { math.random(1, cells) }
	local seen = { [stack[1]] = true }
	while #stack > 0 do
		local at, to, by = stack[#stack], nil, nil
		for _, way in ipairs(shuffled(4)) do
			local cell = beside(at, way, n)
			if to == nil and cell ~= nil and not seen[cell] then to, by = cell, way end
		end
		if to == nil then
			table.remove(stack)
		else
			join(at, by, to)
			seen[to] = true
			table.insert(stack, to)
		end
	end
	-- No dead ends: wherever the tracer comes from, there is another way.
	for at = 1, cells do
		local ways = 0
		for way = 1, 4 do ways = ways + (p.open[at][way] and 1 or 0) end
		for _, way in ipairs(shuffled(4)) do
			local cell = beside(at, way, n)
			if ways == 1 and cell ~= nil and not p.open[at][way] then
				join(at, way, cell)
				ways = 2
			end
		end
	end
	-- And more ways through, or it could pen you in where there is only one way back.
	local more = chase.MORE
	for _, at in ipairs(shuffled(cells)) do
		local way = math.random(1, 4)
		local cell = beside(at, way, n)
		if more > 0 and cell ~= nil and not p.open[at][way] then
			join(at, way, cell)
			more = more - 1
		end
	end
	p.start, p.exit = math.random(0, n - 1) * n + 1, math.random(1, n) * n
	local far, last = chase.far(p, p.start), p.start
	p.keys, p.keys_left = {}, 0
	for _, gap in ipairs({ 3, 2, 1 }) do
		for _, i in ipairs(shuffled(cells)) do
			local apart = i ~= p.exit and far[i] >= 4
			for k in pairs(p.keys) do
				if math.abs((k - 1) % n - (i - 1) % n) + math.abs(math.floor((k - 1) / n) - math.floor((i - 1) / n)) < gap then apart = false end
			end
			if apart and p.keys_left < 3 then p.keys[i], p.keys_left = true, p.keys_left + 1 end
		end
	end
	for i = 1, cells do
		if far[i] > far[last] and i ~= p.exit then last = i end
	end
	p.me = { at = p.start, from = p.start, t = 1 }
	p.hunters = { { home = p.exit, at = p.exit, from = p.exit, t = 0, rest = 0.6 } }
	if p.level == 3 then table.insert(p.hunters, { home = last, at = last, from = last, t = 0, rest = 1.2 }) end
end

-- Back to where you came in, the keys you have stay yours.
chase.caught = function(p)
	local hit = false
	for _, h in ipairs(p.hunters) do hit = hit or h.at == p.me.at end
	if not hit then return false end
	slip(p, 4)
	p.me.at, p.me.from, p.me.t, p.want = p.start, p.start, 0, nil
	for _, h in ipairs(p.hunters) do h.at, h.from, h.t, h.rest = h.home, h.home, 0, 1 end
	return true
end

chase.step = function(p, input, dt)
	local me = p.me
	-- A turn asked for a little early is taken at the corner.
	if input.hit ~= nil then p.want, p.want_for = input.hit, 0.35 end
	if p.want ~= nil then
		p.want_for = p.want_for - dt
		if p.want_for < 0 then p.want = nil end
	end
	me.t = me.t + dt
	if me.t >= chase.PACE then
		local way = nil
		if p.want ~= nil and p.open[me.at][p.want] then
			way, p.want = p.want, nil
		elseif input.hold ~= nil and p.held_for >= 0.18 and p.open[me.at][input.hold] then
			way = input.hold
		end
		if way ~= nil then
			me.t = me.t < chase.PACE * 2 and me.t - chase.PACE or 0
			me.from, me.at = me.at, beside(me.at, way, chase.N)
			if chase.caught(p) then return end
			if p.keys[me.at] then
				p.keys[me.at], p.keys_left = nil, p.keys_left - 1
				note(p, 6 - p.keys_left)
			elseif me.at == p.exit and p.keys_left == 0 then
				finish(p, "won")
				return
			end
		end
	end
	if not p.started then return end
	local far = nil
	for n, h in ipairs(p.hunters) do
		if h.rest > 0 then
			h.rest = h.rest - dt
		else
			h.t = h.t + dt
		end
		if h.t >= chase.HUNT[p.level] then
			far = far or chase.far(p, me.at)
			local best, least = nil, 999
			for way = 1, 4 do
				local to = p.open[h.at][way] and beside(h.at, way, chase.N) or nil
				if to ~= nil then
					local cost = far[to]
					for m, other in ipairs(p.hunters) do
						if m ~= n and other.at == to then cost = cost + 3 end -- not both the same way
					end
					if cost < least then best, least = to, cost end
				end
			end
			h.t, h.from, h.at = 0, h.at, best or h.at
			if chase.caught(p) then return end
		end
	end
end

chase.draw = function(p, b)
	local n = chase.N
	local c = SIZE / n
	local function place(who, pace)
		local k = clamp(who.t / pace, 0, 1)
		local x, y = (who.at - 1) % n, math.floor((who.at - 1) / n)
		local fx, fy = (who.from - 1) % n, math.floor((who.from - 1) / n)
		return (fx + (x - fx) * k + 0.5) * c, (fy + (y - fy) * k + 0.5) * c
	end
	local function square(x, y, size, ink, a) b.rect(x - size / 2, y - size / 2, size, size, ink, a) end
	for _, e in ipairs({ { 0, 0, SIZE, 2 }, { 0, SIZE - 2, SIZE, 2 }, { 0, 0, 2, SIZE }, { SIZE - 2, 0, 2, SIZE } }) do
		b.rect(e[1], e[2], e[3], e[4], b.ink, 0.6)
	end
	-- Walls in one piece as far as they go straight on.
	for line = 1, n - 1 do
		local across, down = nil, nil
		for i = 1, n + 1 do
			local wall = i <= n and not p.open[(line - 1) * n + i][2]
			if wall and across == nil then across = i end
			if not wall and across ~= nil then
				b.rect((across - 1) * c - 1.5, line * c - 1.5, (i - across) * c + 3, 3, b.ink, 0.6)
				across = nil
			end
			wall = i <= n and not p.open[(i - 1) * n + line][4]
			if wall and down == nil then down = i end
			if not wall and down ~= nil then
				b.rect(line * c - 1.5, (down - 1) * c - 1.5, 3, (i - down) * c + 3, b.ink, 0.6)
				down = nil
			end
		end
	end
	local ready, beat = p.keys_left == 0, 0.75 + 0.25 * math.sin(p.age * 7)
	local ex, ey = ((p.exit - 1) % n + 0.5) * c, (math.floor((p.exit - 1) / n) + 0.5) * c
	square(ex, ey, 28, b.hot, ready and beat or 0.16)
	if not ready then square(ex, ey, 22, b.back, 1) end
	for i in pairs(p.keys) do
		local x, y = ((i - 1) % n + 0.5) * c, (math.floor((i - 1) / n) + 0.5) * c
		square(x, y, 14, b.hot, beat)
		square(x, y, 6, b.back, 1)
	end
	for _, h in ipairs(p.hunters) do
		local x, y = place(h, math.min(0.2, chase.HUNT[p.level]))
		square(x, y, 24, b.bad, 0.3 * beat)
		square(x, y, 17, b.bad, 1)
		square(x, y, 5, b.back, 1)
	end
	local x, y = place(p.me, chase.PACE)
	square(x, y, 22, b.ink, 0.3)
	square(x, y, 15, b.ink, 1)
end

---------------------------------------------------------------- echo: watch, then repeat

local echo = { time = { 14, 15, 17 }, goal = "Watch the lights, then repeat them. Three rounds.", TONE = { 5, 1, 2, 4 } }

echo.new = function(p)
	p.song, p.length, p.round, p.at, p.show, p.beat = {}, p.level + 2, 1, 1, -0.6, 0.52 - 0.06 * p.level
	p.lamp, p.lamp_for = nil, 0
	for i = 1, p.level + 4 do
		repeat
			p.song[i] = math.random(1, 4)
		until i < 3 or p.song[i] ~= p.song[i - 1] or p.song[i] ~= p.song[i - 2]
	end
end

echo.light = function(p, way, seconds)
	p.lamp, p.lamp_for = way, seconds
	note(p, echo.TONE[way])
end

echo.step = function(p, input, dt)
	p.lamp_for = p.lamp_for - dt
	if p.show ~= nil then
		local was = math.floor(p.show / p.beat)
		p.show = p.show + dt
		local now = math.floor(p.show / p.beat)
		if now >= p.length then
			p.show = nil
		elseif now ~= was and now >= 0 then
			echo.light(p, p.song[now + 1], p.beat * 0.65)
		end
		return
	end
	if input.hit == nil then return end
	if input.hit ~= p.song[p.at] then
		p.lamp, p.lamp_for, p.at, p.show = input.hit, 0.25, 1, -0.8
		slip(p, 1.5)
		return
	end
	echo.light(p, input.hit, 0.2)
	p.at = p.at + 1
	if p.at <= p.length then return end
	if p.round == 3 then
		finish(p, "won")
	else
		p.round, p.length, p.at, p.show = p.round + 1, p.length + 1, 1, -0.8
	end
end

echo.draw = function(p, b)
	for way, d in ipairs(WAYS) do
		local x, y = 140 + d[1] * 92, 140 + d[2] * 92
		local on = p.lamp == way and p.lamp_for > 0
		local ink = p.red > 0 and b.bad or b.hot
		b.rect(x - 42, y - 42, 84, 84, ink, on and 0.95 or 0.12)
		-- An arrow of four steps.
		for i = 1, 4 do
			local half, along = i * 6, i * 7 - 21
			if way == 2 or way == 4 then along = -along - 7 end
			if way <= 2 then
				b.rect(x - half, y + along, half * 2, 7, on and b.back or b.ink, on and 1 or 0.65)
			else
				b.rect(x + along, y - half, 7, half * 2, on and b.back or b.ink, on and 1 or 0.65)
			end
		end
	end
	local word = p.show ~= nil and "WATCH" or "REPEAT"
	b.text(140 - b.wide(word, 17) / 2, 122, word, p.show ~= nil and b.ink or b.hot, 1, 17)
	for i = 1, p.length do
		local done = p.show == nil and i < p.at
		b.rect(140 + (i - 0.5 - p.length / 2) * 11 - 4, 146, 8, 8, done and b.hot or b.ink, done and 1 or 0.25)
	end
	for i = 1, 3 do b.rect(140 + (i - 2) * 24 - 10, 166, 20, 3, b.hot, i < p.round and 1 or i == p.round and 0.6 or 0.16) end
end

---------------------------------------------------------------- crack: the code of a safe, a digit at a time

-- Only for safes, so it is not in KINDS. A keypad that checks a code digit by digit answers a little later when a digit is right. That is what the bars
-- show: how long each of the ten takes. At first there is a lot of noise in it and a few that are wrong look the longest. The longer one is listened to
-- the clearer it gets, and the one you stand on is listened to more than the rest. So it is up to you when you are sure enough.
local crack = { time = { 30, 38, 46 }, goal = "The right digit keeps a long bar. Stand on one to test it.", TRIES = 4, REST = { 0.6, 0.5, 0.4 } }

crack.listen = function(p)
	p.right, p.out, p.heard, p.lead = math.random(1, 10), {}, {}, {}
	for i = 1, 10 do p.heard[i], p.lead[i] = 0, math.random() * 0.16 end
	local fakes = p.level + 1
	for _, i in ipairs(shuffled(10)) do
		if i ~= p.right and fakes > 0 then p.lead[i], fakes = 0.3 + math.random() * 0.14, fakes - 1 end
	end
end

-- How long the bar of a digit is, 0 to 1. i: 1 is the digit 0.
crack.bar = function(p, i)
	local noise = 1 / (1 + p.heard[i] * p.heard[i])
	return clamp(0.34 + (i == p.right and 0.36 * (1 - 0.6 * noise) or 0) + p.lead[i] * noise + math.sin(p.age * (4 + i % 4) + i * 2) * (0.02 + 0.08 * noise), 0.05, 1)
end

crack.new = function(p)
	p.long, p.at, p.pick, p.wrong, p.found = p.level + 2, 1, 5, 0, {}
	crack.listen(p)
end

crack.step = function(p, input, dt)
	for i = 1, 10 do p.heard[i] = p.heard[i] + dt * (i == p.pick and 2.6 or crack.REST[p.level]) end
	if input.move == 3 or input.move == 4 then
		p.pick = (p.pick - 1 + (input.move == 4 and 1 or -1)) % 10 + 1
		note(p, 1 + crack.bar(p, p.pick) * 6)
	end
	if not input.ok or p.out[p.pick] then return end
	if p.pick == p.right then
		p.found[p.at], p.at = p.pick - 1, p.at + 1
		say(p, "turn")
		if p.at > p.long then finish(p, "won") else crack.listen(p) end
	else
		p.out[p.pick], p.wrong = true, p.wrong + 1
		slip(p, 2)
		if p.wrong >= crack.TRIES then finish(p, "lost") end
	end
end

crack.draw = function(p, b)
	-- The code so far. The one that is worked on runs through all digits.
	local left = 140 - p.long * 21
	for i = 1, p.long do
		local x, done, now = left + (i - 1) * 42, p.found[i] ~= nil, i == p.at
		b.rect(x + 2, 4, 38, 46, done and b.hot or b.ink, done and 0.95 or now and 0.22 or 0.1)
		if done or now then
			local digit = tostring(done and p.found[i] or math.floor(p.age * 18) * 7 % 10)
			b.text(x + 21 - b.wide(digit, 30) / 2, 16, digit, done and b.back or b.ink, 1, 30)
		end
	end
	local many = "1"
	for _ = p.at, p.long do many = many .. "0" end
	b.text(0, 66, many .. " codes left", b.ink, 0.8, 14)
	for i = 1, crack.TRIES do b.rect(268 - (crack.TRIES - i) * 17, 66, 12, 12, i <= p.wrong and b.bad or b.hot, i <= p.wrong and 0.95 or 0.5) end
	for i = 1, 10 do
		local x, now, digit = (i - 1) * 28, i == p.pick, tostring(i - 1)
		if now then b.rect(x + 1, 92, 26, 186, p.red > 0 and b.bad or b.ink, 0.16) end
		if p.out[i] then
			b.rect(x + 7, 166, 14, 3, b.bad, 0.8)
		else
			local high = crack.bar(p, i) * 140
			b.rect(x + 6, 240 - high, 16, high, now and b.hot or b.ink, now and 1 or 0.55)
		end
		b.text(x + 14 - b.wide(digit, 20) / 2, 252, digit, now and b.hot or b.ink, p.out[i] and 0.25 or 1, 20)
	end
end

---------------------------------------------------------------- what they share

local GAMES = { route = route, timing = timing, chase = chase, echo = echo, crack = crack }

-- level: 1 easy to 3 hard.
Locks.new = function(kind, level)
	local game = GAMES[kind]
	local p = { kind = kind, level = clamp(level, 1, 3), goal = game.goal, sounds = {}, age = 0, red = 0, held_for = 0, started = false }
	p.full = game.time[p.level]
	p.left, p.mark = p.full, p.full * 0.5
	game.new(p)
	return p
end

-- One tick. input: hit, a direction just pressed; hold, the one that is held; ok, the button for "do it".
-- Returns "won" or "lost" once it is over and that has been on screen for a moment. p.sounds is what to play now.
Locks.step = function(p, input, dt)
	p.sounds, p.age, p.red = {}, p.age + dt, math.max(0, p.red - dt)
	if p.over ~= nil then
		p.wait = p.wait - dt
		if p.wait <= 0 then return p.over end
		return nil
	end
	-- Held, a direction comes again and again.
	input.move = input.hit
	if input.hold ~= nil and input.hold == p.held then
		p.held_for = p.held_for + dt
		if input.hit == nil and p.held_for >= 0.4 then input.move, p.held_for = input.hold, p.held_for - 0.13 end
	else
		p.held, p.held_for = input.hold, 0
	end
	-- The clock gives you a moment to look, and stands still while there is something to watch.
	if input.hit ~= nil or input.ok or p.age > 2.5 then p.started = true end
	if p.started and p.show == nil then
		local before = p.left
		p.left = p.left - dt
		if p.left < 5 and math.ceil(p.left) ~= math.ceil(before) and p.left > 0 then say(p, "beep") end
	end
	GAMES[p.kind].step(p, input, dt)
	if p.over == nil and p.left <= 0 then
		p.left = 0
		finish(p, "lost")
	end
	return nil
end

-- b: rect(x, y, w, h, colour, alpha), text(x, y, value, colour, alpha, size) and wide(value, size), in units of the
-- board, and the colours hot, ink, bad and back.
Locks.draw = function(p, b)
	GAMES[p.kind].draw(p, b)
	if p.over == nil then return end
	local won = p.over == "won"
	local word = won and (p.free and "OPEN: FREE HACK" or "OPEN") or "LOCKED OUT"
	b.rect(-12, 112, SIZE + 24, 56, won and b.hot or b.bad, 0.95)
	b.text(SIZE / 2 - b.wide(word, 26) / 2, 131, word, b.back, 1, 26)
end

-- What the buttons do: pad, whether it is a controller, and what its two buttons are called.
Locks.help = function(p, pad, a, b)
	local move, act = p.kind ~= "timing", p.kind == "route" and " turn" or p.kind == "timing" and " stop" or p.kind == "crack" and " try" or nil
	if not pad then a, b = "Enter", "P" end
	return (move and (pad and "D-pad, " or "Arrows, ") or "") .. (act ~= nil and a .. act .. ", " or "") .. b .. " quit"
end

-- The whole page, 330 wide with the board 126 from the top: which hack it is and the clock above, what to do below. b is as
-- for draw, and its text can also wrap: text(x, y, value, colour, alpha, size, wrap).
Locks.page = function(p, b, help)
	local late, free, left = p.left < 5 or p.red > 0, p.left >= p.mark, math.ceil(p.left) .. " s"
	b.text(25, 78, string.lower(p.title), b.hot, 1, 17)
	b.text(305 - b.wide(left, 17), 78, left, late and b.bad or b.ink, 1, 17)
	-- The clock. Up to the mark the hack is free.
	b.rect(25, 100, SIZE, 7, b.ink, 0.16)
	b.rect(25, 100, SIZE * clamp(p.left / p.full, 0, 1), 7, late and b.bad or free and b.hot or b.ink)
	b.rect(24 + SIZE * p.mark / p.full, 96, 2, 15, b.ink, free and 1 or 0.3)
	Locks.draw(p, { hot = b.hot, ink = b.ink, bad = b.bad, back = b.back, wide = b.wide,
		rect = function(x, y, w, h, c, a) b.rect(25 + x, 126 + y, w, h, c, a) end,
		text = function(x, y, value, c, a, size) b.text(25 + x, 126 + y, value, c, a, size) end })
	if p.over ~= nil then return end
	b.text(25, 424, p.goal, b.ink, 1, 15, 285)
	if free then b.text(25, 474, "Free if you beat the mark", b.hot, 0.8, 15) end
	b.text(25, 546, help, b.ink, 0.8, 15)
end

return Locks
