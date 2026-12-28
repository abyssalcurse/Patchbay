-- PATCHBAY Spider: how the six-legged drone walks and climbs, and where each of its parts is. This file belongs in scripts/lib. Original code.
--
-- Nothing in here touches the game: it asks a function what lies in a direction, and says where everything goes. The feet stay where they are put down while
-- the body moves on over them. Two sets of three legs take turns. Every step feels for its own hold: a wall ahead, the ground below, or the far side of an
-- edge. The body has no idea of up and down, it only rides on its feet, so a floor, a wall and a ceiling are all the same to it, and it gets from one to the
-- next because its feet do. With too few of them holding on it falls. Metres, turns in radians. In its own terms x is to the right, y ahead and z up.
--
-- probe(x, y, z, dx, dy, dz, far): the first thing in that direction (of length 1), as x, y, z and the direction it faces, nx, ny, nz; or nil.

local Spider = { version = 1 }

-- Measured from the model by tools/fit_spider.js (spider/rig.json). hips: across, ahead, and which way the leg points; front, middle and back, right before
-- left. upper and lower: from one joint to the next, out along the leg and up, as the model stands. foot: from the last joint to the ground. pin: from the last
-- joint to where the piston holds on to the lower leg; mount: from the one before to where it sits in the upper leg.
Spider.RIG = {
	hips = { { 0.03961, 0.05223, 0.7713 }, { -0.0398, 0.05235, 2.3705 }, { 0.04778, 0.00232, 0.0108 }, { -0.04762, 0.00227, 3.1303 }, { 0.03968, -0.05483, -0.6721 }, { -0.03906, -0.05434, -2.4694 } },
	upper = { 0.0227, -0.00044 }, lower = { 0.05697, 0.0365 }, foot = { 0.03884, -0.10606 },
	pin = { 0.00225, -0.02488 }, mount = { 0.03172, 0.01162 }, high = 0.07,
}

local RIG = Spider.RIG
local PI = math.pi
local FIRST = { [1] = true, [4] = true, [5] = true } -- the three legs that go first: front right, middle left, back right
local REACH, FAR = 0.058, 0.068 -- how far a foot is carried by while it stands: half the way of a step, walking and running
local QUICK = 7.5 -- steps a second of each leg, at most: more than that is a blur at 30 pictures a second
local STRIDE = 0.056 -- how far a running foot is seen to go ahead of its place and behind it, at most
local HASTE = 3.4 -- metres a second a foot is seen to go at most, as seen from the body: around a corner one has a long way to go, and would be there in one picture
local LONG = 0.93 -- how much of its length a leg is stretched at most: a dead straight one looks broken
local LIFT = 0.034 -- how high a step goes
local GRAVITY = 9.81
local HOLD = 3 -- fewer feet than that do not carry it

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function smooth(p) return p * p * (3 - 2 * p) end
local function size(x, y, z) return math.sqrt(x * x + y * y + z * z) end

-- A turn as nine numbers, row by row, that take a direction of the part to one outside: leaning to the right first, then nose up, then turned to the left.
-- So the first, second and third number of each row are where its right, its ahead and its up point.
local function turned(pitch, roll, yaw)
	local ca, sa, cb, sb, c, s = math.cos(pitch), math.sin(pitch), math.cos(roll), math.sin(roll), math.cos(yaw), math.sin(yaw)
	return { c * cb - s * sa * sb, -s * ca, c * sb + s * sa * cb, s * cb + c * sa * sb, c * ca, s * sb - c * sa * cb, -ca * sb, sa, ca * cb }
end

local function mul(a, b)
	local out = {}
	for i = 0, 2 do
		for j = 1, 3 do out[i * 3 + j] = a[i * 3 + 1] * b[j] + a[i * 3 + 2] * b[3 + j] + a[i * 3 + 3] * b[6 + j] end
	end
	return out
end

local function apply(m, x, y, z)
	return m[1] * x + m[2] * y + m[3] * z, m[4] * x + m[5] * y + m[6] * z, m[7] * x + m[8] * y + m[9] * z
end

-- The other way round: from outside to the part.
local function undo(m, x, y, z)
	return m[1] * x + m[4] * y + m[7] * z, m[2] * x + m[5] * y + m[8] * z, m[3] * x + m[6] * y + m[9] * z
end

-- The same turn with its up pointing another way, still facing ahead as well as it can.
local function upright(m, ux, uy, uz)
	local l = size(ux, uy, uz)
	ux, uy, uz = ux / l, uy / l, uz / l
	local ax, ay, az = m[2], m[5], m[8]
	local d = ax * ux + ay * uy + az * uz
	ax, ay, az = ax - ux * d, ay - uy * d, az - uz * d
	l = size(ax, ay, az)
	if l < 0.05 then return m end
	ax, ay, az = ax / l, ay / l, az / l
	return { ay * uz - az * uy, ax, ux, az * ux - ax * uz, ay, uy, ax * uy - ay * ux, az, uz }
end

-- The same turn tipped over the shortest way until its up points there: whoever flies at a wall holds on to it with the head up.
local function tipped(m, nx, ny, nz)
	local ux, uy, uz = m[3], m[6], m[9]
	local c = ux * nx + uy * ny + uz * nz
	if c < -0.95 then return upright({ m[1], -m[2], m[3], m[4], -m[5], m[6], m[7], -m[8], m[9] }, nx, ny, nz) end
	local wx, wy, wz = uy * nz - uz * ny, uz * nx - ux * nz, ux * ny - uy * nx
	local ax, ay, az = m[2], m[5], m[8]
	local bx, by, bz = wy * az - wz * ay, wz * ax - wx * az, wx * ay - wy * ax
	local k = 1 / (1 + c)
	ax, ay, az = ax + bx + (wy * bz - wz * by) * k, ay + by + (wz * bx - wx * bz) * k, az + bz + (wx * by - wy * bx) * k
	return upright({ 0, ax, nx, 0, ay, ny, 0, az, nz }, nx, ny, nz)
end

-- Where each foot stands when it stands at ease, seen from the middle of the body.
local out = RIG.upper[1] + RIG.lower[1] + RIG.foot[1]
local HOME = {}
for i, h in ipairs(RIG.hips) do HOME[i] = { h[1] + math.cos(h[3]) * out, h[2] + math.sin(h[3]) * out } end
Spider.HOME = HOME

-- Feels for a hold in the direction of a place level with the body, tx to its right and ty ahead. Follows the surface around corners: as far as it is to a
-- wall, and the rest of the way up it. Gives the hold and which way it faces, or nil.
local function feel(s, tx, ty, probe)
	local m = s.m
	local long = math.sqrt(tx * tx + ty * ty)
	local dx, dy, dz = apply(m, tx / long, ty / long, 0)
	local ux, uy, uz = m[3], m[6], m[9]
	local hx, hy, hz, nx, ny, nz = probe(s.x, s.y, s.z, dx, dy, dz, long + 0.012)
	if hx ~= nil then
		local rest = long - size(hx - s.x, hy - s.y, hz - s.z)
		local d = ux * nx + uy * ny + uz * nz
		local wx, wy, wz = ux - nx * d, uy - ny * d, uz - nz * d -- up along the wall
		local l = size(wx, wy, wz)
		if rest < 0.01 or l < 0.2 then return hx, hy, hz, nx, ny, nz end
		wx, wy, wz = wx / l * rest, wy / l * rest, wz / l * rest
		local x, y, z, a, b, c = probe(hx + nx * 0.04 + wx, hy + ny * 0.04 + wy, hz + nz * 0.04 + wz, -nx, -ny, -nz, 0.09)
		if x ~= nil then return x, y, z, a, b, c end
		-- No wall up there: it is a step, and the foot goes on top of it.
		x, y, z, a, b, c = probe(hx - nx * 0.04 + wx * 1.2, hy - ny * 0.04 + wy * 1.2, hz - nz * 0.04 + wz * 1.2, -ux, -uy, -uz, rest * 1.2 + 0.05)
		if x ~= nil then return x, y, z, a, b, c end
		return hx, hy, hz, nx, ny, nz
	end
	local qx, qy, qz = s.x + dx * long, s.y + dy * long, s.z + dz * long
	hx, hy, hz, nx, ny, nz = probe(qx, qy, qz, -ux, -uy, -uz, RIG.high + 0.075)
	if hx ~= nil then return hx, hy, hz, nx, ny, nz end
	-- Nothing below it: over an edge. The far side of that is back the way it came, a little lower down.
	local low = RIG.high + 0.05
	hx, hy, hz, nx, ny, nz = probe(qx - ux * low, qy - uy * low, qz - uz * low, -dx, -dy, -dz, long)
	if hx ~= nil then return hx, hy, hz, nx, ny, nz end
	return probe(qx, qy, qz, -ux, -uy, -uz, RIG.high + 0.2) -- further down, still in reach when it leans
end

-- Where a foot belongs after so many seconds, if it goes on like this: to the right of the body and ahead of it as they are now.
local function spot(s, i, after)
	local by = s.turn * after
	local c, k = math.cos(by), math.sin(by)
	local h = HOME[i]
	return s.side * after + c * h[1] - k * h[2], s.ahead * after + k * h[1] + c * h[2]
end

-- Puts all feet down where they belong. Returns how many found a hold.
local function plant(s, probe)
	local holds = 0
	for i, h in ipairs(HOME) do
		local f = s.feet[i]
		local x, y, z, nx, ny, nz = feel(s, h[1], h[2], probe)
		f.swing, f.last, f.on = false, nil, x ~= nil
		if x ~= nil then
			f.x, f.y, f.z, f.nx, f.ny, f.nz, holds = x, y, z, nx, ny, nz, holds + 1
		else
			local a, b, c = apply(s.m, h[1], h[2], -RIG.high)
			f.x, f.y, f.z, f.nx, f.ny, f.nz = s.x + a, s.y + b, s.z + c, s.m[3], s.m[6], s.m[9]
		end
	end
	return holds
end

-- A new one that stands at a place on the ground, x, y, z.
Spider.new = function(x, y, z, yaw, probe)
	local s = { x = x, y = y, z = z + RIG.high, m = turned(0, 0, yaw), ahead = 0, side = 0, turn = 0, phase = 0, air = false, loose = 0, vx = 0, vy = 0, vz = 0, feet = {}, steps = 0 }
	for i = 1, 6 do s.feet[i] = {} end
	plant(s, probe)
	return s
end

-- Through the air: it falls, turns its feet to the ground and lets them hang, drawn in a little. What it flies into it grabs hold of. It can be steered a
-- little. Returns how many feet came down.
local function fall(s, dt, probe, ahead, side, turn)
	s.m = mul(s.m, turned(0, 0, turn * dt))
	local level = size(s.m[2], s.m[5], 0)
	if level > 0.5 and (ahead ~= 0 or side ~= 0) then
		local ax, ay, k = s.m[2] / level, s.m[5] / level, math.min(1, dt * 2.5)
		s.vx, s.vy = s.vx + (ax * ahead + ay * side - s.vx) * k, s.vy + (ay * ahead - ax * side - s.vy) * k
	end
	s.vz = s.vz - GRAVITY * dt
	for _, f in ipairs(s.feet) do f.sx, f.even, f.bx = nil, 0, nil end
	local far = size(s.vx, s.vy, s.vz)
	local hx, gy, hz, nx, ny, nz = probe(s.x, s.y, s.z, s.vx / far, s.vy / far, s.vz / far, far * dt + RIG.high)
	if hx ~= nil and s.vx * nx + s.vy * ny + s.vz * nz < 0 and nz < 0.5 then
		-- Against a wall or a ceiling: it holds on, or if there is too little of it, stops there and drops.
		local x, y, z, m = s.x, s.y, s.z, s.m
		s.m = tipped(s.m, nx, ny, nz)
		s.x, s.y, s.z = hx + nx * RIG.high, gy + ny * RIG.high, hz + nz * RIG.high
		if plant(s, probe) >= HOLD + 1 then
			s.air, s.vx, s.vy, s.vz, s.loose, s.stretch = false, 0, 0, 0, 0, 0
			return 6
		end
		s.x, s.y, s.z, s.m = x, y, z, m
		local d = s.vx * nx + s.vy * ny + s.vz * nz
		s.vx, s.vy, s.vz = s.vx - nx * d, s.vy - ny * d, s.vz - nz * d
		hx = nil
	end
	s.x, s.y, s.z = s.x + s.vx * dt, s.y + s.vy * dt, s.z + s.vz * dt
	local w = math.min(1, dt * 10)
	-- Upside down it has to be tipped over first: to the side.
	local tip = s.m[9] < -0.8 and 0.7 or 0
	s.m = upright(s.m, s.m[3] + (s.m[1] * tip - s.m[3]) * w, s.m[6] + (s.m[4] * tip - s.m[6]) * w, s.m[9] + (s.m[7] * tip + 1 - s.m[9]) * w)
	if hx ~= nil and s.vz <= 0 then
		s.z = hz + RIG.high
		s.m = upright(s.m, nx, ny, nz)
		s.air, s.vx, s.vy, s.vz, s.loose = false, 0, 0, 0, 0
		return plant(s, probe)
	end
	for i, f in ipairs(s.feet) do
		local x, y, z = apply(s.m, HOME[i][1] * 0.86, HOME[i][2] * 0.86, -RIG.high - 0.012)
		local q = math.min(1, dt * 14)
		f.x, f.y, f.z = f.x + s.vx * dt + (s.x + x - f.x) * q, f.y + s.vy * dt + (s.y + y - f.y) * q, f.z + s.vz * dt + (s.z + z - f.z) * q
		f.swing, f.on = false, false
	end
	return 0
end

-- What is seen of the feet at speed. Between two pictures the body goes on by up to ten centimetres while a foot stands, and is drawn far out behind it before
-- it is lifted. So a running leg is shown in an even stride around its place instead, going by where in its step it is and not by where it was put down: on the
-- same surface, just as fast as that goes by, and never further than a leg can go. f.sx, sy, sz: where it is shown, or nil for where it is.
local function stride(s, dt, fast, rate, air, lift)
	local m = s.m
	for i, f in ipairs(s.feet) do
		-- Only where the leg goes on over the same surface the body does: around a corner it goes by its holds.
		local flat = f.on and f.nx * m[3] + f.ny * m[6] + f.nz * m[9] > 0.93 and (not f.swing or f.ox * m[3] + f.oy * m[6] + f.oz * m[9] > 0.93)
		f.even = clamp((f.even or 0) + (flat and dt or -dt) * 14, 0, 1)
		local w = fast * f.even
		if w <= 0 then
			f.sx = nil
		else
			local home = HOME[i]
			local vx, vy = s.side - s.turn * home[2], s.ahead + s.turn * home[1]
			local v = math.max(0.001, math.sqrt(vx * vx + vy * vy))
			local half = math.min(STRIDE, v * (1 - air) / rate / 2)
			local at = (s.phase + (FIRST[i] and 0 or 0.5)) % 1
			local go, up = 1 - 2 * (at - air) / (1 - air), 0
			if at < air then go, up = 2 * smooth(at / air) - 1, math.sin(PI * at / air) * lift end
			local x, y = home[1] + vx / v * half * go, home[2] + vy / v * half * go
			-- On the surface its next hold is on.
			local tx, ty, tz = f.x, f.y, f.z
			if f.swing then tx, ty, tz = f.tx, f.ty, f.tz end
			tx, ty, tz = undo(m, tx - s.x, ty - s.y, tz - s.z)
			local nx, ny, nz = undo(m, f.nx, f.ny, f.nz)
			local z = tz - (nx * (x - tx) + ny * (y - ty)) / nz + up
			local ox, oy, oz = undo(m, f.x - s.x, f.y - s.y, f.z - s.z)
			x, y, z = apply(m, ox + (x - ox) * w, oy + (y - oy) * w, oz + (z - oz) * w)
			f.sx, f.sy, f.sz = s.x + x, s.y + y, s.z + z
		end
	end
end

-- And no foot is ever seen to jump: one that has far to go takes a few pictures for it.
local function calm(s, dt)
	local m, most = s.m, HASTE * dt
	for _, f in ipairs(s.feet) do
		local x, y, z = undo(m, (f.sx or f.x) - s.x, (f.sx and f.sy or f.y) - s.y, (f.sx and f.sz or f.z) - s.z)
		if f.bx ~= nil then
			local dx, dy, dz = x - f.bx, y - f.by, z - f.bz
			local far = size(dx, dy, dz)
			if far > most then
				x, y, z = f.bx + dx / far * most, f.by + dy / far * most, f.bz + dz / far * most
				local wx, wy, wz = apply(m, x, y, z)
				f.sx, f.sy, f.sz = s.x + wx, s.y + wy, s.z + wz
			end
		end
		f.bx, f.by, f.bz = x, y, z
	end
end

-- Whether a foot still holds on to something.
local function holds_on(f, probe)
	return probe(f.x + f.nx * 0.03, f.y + f.ny * 0.03, f.z + f.nz * 0.03, -f.nx, -f.ny, -f.nz, 0.06) ~= nil
end

-- Looks at all feet. Returns how many hold on.
Spider.held = function(s, probe)
	local n = 0
	for _, f in ipairs(s.feet) do
		f.on = holds_on(f, probe)
		if f.on then n = n + 1 end
	end
	return n
end

-- One step in time. ahead, side: how fast it should go, metres a second; turn: radians a second to the left. Returns how many feet came down.
Spider.step = function(s, dt, ahead, side, turn, probe)
	if s.air then return fall(s, dt, probe, ahead, side, turn) end
	local ease = math.min(1, dt * 9)
	s.ahead, s.side = s.ahead + (ahead - s.ahead) * ease, s.side + (side - s.side) * ease
	s.turn = s.turn + (turn - s.turn) * math.min(1, dt * 12)
	s.m = mul(s.m, turned(0, 0, s.turn * dt))
	local pace = math.sqrt(s.ahead * s.ahead + s.side * s.side)
	-- Its nose stays off a wall until the feet have taken it up there, and it takes corners slowly.
	local far = clamp(((s.stretch or 0) - 0.055 - 0.04 * clamp(pace - 0.9, 0, 1)) * 25, 0, 1) -- a leg is getting too long: it waits for that, and steps sooner
	local fast = clamp((pace - 0.7) / 0.7, 0, 1) -- how much of it is running, for what is seen of the legs: see stride
	far = far * (1 - fast * clamp(1 - ((s.bend or 0) - 0.15) * 6, 0, 1))
	local gone = dt * (1 - 0.45 * clamp(((s.bend or 0) - 0.25) * 2.5, 0, 1)) * (1 - 0.6 * far)
	if pace > 0.03 then
		local dx, dy, dz = apply(s.m, s.side / pace, s.ahead / pace, 0)
		local hx, hy, hz = probe(s.x, s.y, s.z, dx, dy, dz, 0.2 + pace * dt, true) -- true: this is its nose, not a foot looking for a hold
		if hx ~= nil then gone = gone * clamp((size(hx - s.x, hy - s.y, hz - s.z) - 0.085) / 0.06, 0, 1) end
	end
	local mx, my, mz = apply(s.m, s.side * gone, s.ahead * gone, 0)
	s.x, s.y, s.z = s.x + mx, s.y + my, s.z + mz

	local landed = 0
	local all = pace + math.abs(s.turn) * 0.13
	local going = all > 0.03
	-- Walking, a leg is in the air for half of the time. The faster it goes the longer, until all six are for a moment: running.
	local run = clamp((all - 0.9) / 2, 0, 1)
	local air = 0.5 + 0.25 * run
	local rate = clamp(all * (1 - air) / (REACH + (FAR - REACH) * run), 1.8, QUICK) * (1 + far) -- rounds a second: every leg takes one step in each
	local busy = going
	s.stretch = 0
	for i, f in ipairs(s.feet) do
		if f.swing then
			busy = true
		else
			-- How far it is from where it belongs, along the surface.
			local x, y, z = undo(s.m, f.x - s.x, f.y - s.y, f.z - s.z)
			f.off = math.sqrt((x - HOME[i][1]) * (x - HOME[i][1]) + (y - HOME[i][2]) * (y - HOME[i][2]))
			if going then s.stretch = math.max(s.stretch, size(f.off, z + RIG.high, 0)) end
			if f.off > (f.eased or 0) + 0.012 or not f.on then busy = true end
		end
	end
	if busy then s.phase = (s.phase + rate * dt) % 1 end
	for i, f in ipairs(s.feet) do
		local at = (s.phase + (FIRST[i] and 0 or 0.5)) % 1
		if at < air and busy then
			-- So fast that it came down and is up again since the last picture.
			if f.swing and f.last ~= nil and at < f.last then
				f.swing, f.x, f.y, f.z, f.last, landed = false, f.tx, f.ty, f.tz, nil, landed + 1
				s.steps = s.steps + 1
			end
			if not f.swing and (going or not f.on or f.off > (f.eased or 0) + 0.012) and (f.last == nil or at < f.last) then
				f.swing, f.fx, f.fy, f.fz, f.sure = true, f.x, f.y, f.z, 0
				f.ox, f.oy, f.oz = f.nx, f.ny, f.nz
			end
			f.last = at
			if f.swing then
				local p = at / air
				-- Comes down ahead of where it belongs, by as much as the body will have gone past it at the end. Feels for a hold there twice, and from the
				-- second time on it keeps to the one it has found: next to that there may be an edge. Where a step is over in a few pictures, once has to do.
				if f.sure == 0 or (f.sure == 1 and p > 0.5 and rate * dt < 0.2) then
					local tx, ty = spot(s, i, (air - at) / rate + (going and (1 - air) / 2 / rate or 0))
					local x, y, z, nx, ny, nz = feel(s, tx, ty, probe)
					f.sure, f.on = f.sure + 1, x ~= nil
					if x == nil then
						local a, b, c = apply(s.m, tx * 0.9, ty * 0.9, -RIG.high)
						x, y, z, nx, ny, nz = s.x + a, s.y + b, s.z + c, s.m[3], s.m[6], s.m[9]
					end
					f.tx, f.ty, f.tz, f.nx, f.ny, f.nz = x, y, z, nx, ny, nz
				end
				-- Off the one surface, over the edge between them if there is one, and down on the other.
				local w = smooth(p)
				local ax, ay, az = f.ox + f.nx, f.oy + f.ny, f.oz + f.nz
				local l = size(ax, ay, az)
				if l < 0.3 then ax, ay, az, l = s.m[3], s.m[6], s.m[9], 1 end
				local dx, dy, dz = f.tx - f.fx, f.ty - f.fy, f.tz - f.fz
				local climb = math.abs(dx * s.m[3] + dy * s.m[6] + dz * s.m[9])
				local top = math.sin(PI * p) * (LIFT + 0.012 * run + math.min(climb * 0.5, 0.04)) / l
				f.x, f.y, f.z = f.fx + dx * w + ax * top, f.fy + dy * w + ay * top, f.fz + dz * w + az * top
			end
		else
			if f.swing then
				f.swing, f.x, f.y, f.z, landed = false, f.tx, f.ty, f.tz, landed + 1
				s.steps = s.steps + 1
				local x, y = undo(s.m, f.x - s.x, f.y - s.y, f.z - s.z)
				f.eased = going and 0 or math.sqrt((x - HOME[i][1]) * (x - HOME[i][1]) + (y - HOME[i][2]) * (y - HOME[i][2])) -- as near as it gets here
			end
			f.last = nil
		end
	end

	-- One foot a time is looked at whether what it stands on is still there.
	s.check = (s.check or 0) % 6 + 1
	local one = s.feet[s.check]
	if not one.swing and one.on then one.on = holds_on(one, probe) end

	-- The body rides on its feet: over the middle of them, and as they lie. A foot in the air counts with where it is going.
	local holds, cx, cy, cz, nx, ny, nz = 0, 0, 0, 0, 0, 0, 0
	local lx, ly, lz, wx, wy, wz = 0, 0, 0, 0, 0, 0 -- from the back feet to the front ones, and from the left to the right
	for i, f in ipairs(s.feet) do
		local x, y, z = f.x, f.y, f.z
		if f.swing then x, y, z = f.tx, f.ty, f.tz end
		if f.on then holds = holds + 1 end
		cx, cy, cz, nx, ny, nz = cx + x / 6, cy + y / 6, cz + z / 6, nx + f.nx, ny + f.ny, nz + f.nz
		local k = i <= 2 and 1 or i >= 5 and -1 or 0
		lx, ly, lz = lx + x * k, ly + y * k, lz + z * k
		k = i % 2 == 1 and 1 or -1
		wx, wy, wz = wx + x * k, wy + y * k, wz + z * k
	end
	local gx, gy, gz = wy * lz - wz * ly, wz * lx - wx * lz, wx * ly - wy * lx
	local l, n = size(gx, gy, gz), size(nx, ny, nz)
	local ux, uy, uz = s.m[3], s.m[6], s.m[9]
	if l > 0.001 and gx * ux + gy * uy + gz * uz > 0 then ux, uy, uz = gx / l * 0.6, gy / l * 0.6, gz / l * 0.6 else ux, uy, uz = 0, 0, 0 end
	if n > 0.5 then ux, uy, uz = ux + nx / n * 0.4, uy + ny / n * 0.4, uz + nz / n * 0.4 end
	l = size(ux, uy, uz)
	if l > 0.1 then
		ux, uy, uz = ux / l, uy / l, uz / l
		s.bend = math.acos(clamp(ux * s.m[3] + uy * s.m[6] + uz * s.m[9], -1, 1)) -- how much of a corner it still has to take
		local w = math.min(1, dt * (9 + 4 * pace))
		s.m = upright(s.m, s.m[3] + (ux - s.m[3]) * w, s.m[6] + (uy - s.m[6]) * w, s.m[9] + (uz - s.m[9]) * w)
	end
	ux, uy, uz = s.m[3], s.m[6], s.m[9]
	local px, py, pz = s.x - cx, s.y - cy, s.z - cz
	local high = px * ux + py * uy + pz * uz
	local want = RIG.high + (going and math.sin(s.phase * 4 * PI) * 0.0022 or 0)
	-- Its belly stays clear of edges: it feels for what is under its nose, its middle and its tail, one after the other.
	s.look = ((s.look or 0) + 1) % 3
	local lie = s.look == 0 and 0.1 or s.look == 1 and 0 or -0.1
	local ax, ay, az = apply(s.m, 0, lie, 0.03)
	local bx, by, bz = probe(s.x + ax, s.y + ay, s.z + az, -ux, -uy, -uz, 0.03 + 0.036)
	local tight = bx ~= nil and 0.066 - size(bx - s.x - ax, by - s.y - ay, bz - s.z - az) or 0
	s.tight = clamp(tight > 0 and (s.tight or 0) + tight or (s.tight or 0) - dt * 0.12, 0, 0.05)
	want = want + s.tight
	local rise = (want - high) * math.min(1, dt * (want > high and 18 or 11) * (1 + run))
	local pull = math.min(1, dt * 2.5) -- never far from the middle of its feet
	s.x = s.x + ux * rise - (px - ux * high) * pull
	s.y = s.y + uy * rise - (py - uy * high) * pull
	s.z = s.z + uz * rise - (pz - uz * high) * pull
	stride(s, dt, fast, rate, air, LIFT + 0.012 * run)
	calm(s, dt)
	-- Too little to hold on to.
	s.loose = holds < HOLD and s.loose + dt or 0
	if s.loose > 0.12 then
		s.air = true
		s.vx, s.vy, s.vz = apply(s.m, s.side * 0.5, s.ahead * 0.5, 0)
	end
	return landed
end

-- Jumps away from what it stands on: off a wall, or down from a ceiling, and on in the way it was going.
Spider.jump = function(s, up)
	if s.air then return false end
	s.air = true
	s.vx, s.vy, s.vz = apply(s.m, s.side, s.ahead, up)
	return true
end

local L1 = math.sqrt(RIG.lower[1] * RIG.lower[1] + RIG.lower[2] * RIG.lower[2])
local L2 = math.sqrt(RIG.foot[1] * RIG.foot[1] + RIG.foot[2] * RIG.foot[2])
local REST1, REST2 = math.atan2(RIG.lower[2], RIG.lower[1]), math.atan2(RIG.foot[2], RIG.foot[1])
local REST3 = math.atan2(RIG.lower[2] + RIG.pin[2] - RIG.mount[2], RIG.lower[1] + RIG.pin[1] - RIG.mount[1])

-- A place in the plane of the leg, turned with one of its parts.
local function across(v, by) return v[1] * math.cos(by) - v[2] * math.sin(by), v[1] * math.sin(by) + v[2] * math.cos(by) end

-- The angles of one leg so that its foot is at a place, seen from the middle of the body: how the hip is turned, and how far the upper and the lower part are
-- lifted from how the model stands.
Spider.leg = function(i, x, y, z)
	local h = RIG.hips[i]
	local dx, dy = x - h[1], y - h[2]
	local off = math.atan2(dy, dx) - h[3]
	off = math.atan2(math.sin(off), math.cos(off))
	local held = clamp(off, -0.75, 0.75)
	local far = math.sqrt(dx * dx + dy * dy) * math.cos(off - held) - RIG.upper[1]
	local high = z - RIG.upper[2]
	local d = clamp(math.sqrt(far * far + high * high), math.abs(L2 - L1) + 0.002, (L1 + L2) * LONG)
	local up = math.atan2(high, far) + math.acos(clamp((L1 * L1 + d * d - L2 * L2) / (2 * L1 * d), -1, 1))
	local kx, kz = math.cos(up) * L1, math.sin(up) * L1
	return h[3] + held, up - REST1, math.atan2(high - kz, far - kx) - REST2
end

-- Every part: { name, x, y, z, m }, with m the turn as nine numbers. The body first, then hip, upper and lower part and piston of each leg.
Spider.parts = function(s)
	local body = s.m
	local list = { { name = "body", x = s.x, y = s.y, z = s.z, m = body } }
	for i, f in ipairs(s.feet) do
		local h = RIG.hips[i]
		local fx, fy, fz = undo(body, (f.sx or f.x) - s.x, (f.sx and f.sy or f.y) - s.y, (f.sx and f.sz or f.z) - s.z)
		local way, first, second = Spider.leg(i, fx, fy, fz)
		local c, k = math.cos(way), math.sin(way)
		local hx, hy, hz = apply(body, h[1], h[2], 0)
		table.insert(list, { name = "hip", x = s.x + hx, y = s.y + hy, z = s.z + hz, m = mul(body, turned(0, 0, way - PI / 2)) })
		local ux, uy, uz = h[1] + c * RIG.upper[1], h[2] + k * RIG.upper[1], RIG.upper[2]
		local ax, ay, az = apply(body, ux, uy, uz)
		table.insert(list, { name = "upper", x = s.x + ax, y = s.y + ay, z = s.z + az, m = mul(body, turned(first, 0, way - PI / 2)) })
		local kx, kz = math.cos(first + REST1) * L1, math.sin(first + REST1) * L1
		local bx, by, bz = apply(body, ux + c * kx, uy + k * kx, uz + kz)
		table.insert(list, { name = "lower", x = s.x + bx, y = s.y + by, z = s.z + bz, m = mul(body, turned(second, 0, way - PI / 2)) })
		-- The piston points from its pin on the lower leg to its seat in the upper one.
		local px, pz = across(RIG.pin, second)
		local qx, qz = across(RIG.mount, first)
		local cx, cy, cz = apply(body, ux + c * (kx + px), uy + k * (kx + px), uz + kz + pz)
		table.insert(list, { name = "piston", x = s.x + cx, y = s.y + cy, z = s.z + cz, m = mul(body, turned(math.atan2(kz + pz - qz, kx + px - qx) - REST3, 0, way - PI / 2)) })
	end
	return list
end

-- From one turn towards another, for a camera that follows: k is how much of the way.
Spider.ease = function(a, b, k)
	local m = {}
	for i = 1, 9 do m[i] = a[i] + (b[i] - a[i]) * k end
	local l = size(m[2], m[5], m[8])
	if l < 0.1 or size(m[3], m[6], m[9]) < 0.1 then return b end
	m[2], m[5], m[8] = m[2] / l, m[5] / l, m[8] / l
	return upright(m, m[3], m[6], m[9])
end

Spider.turned, Spider.mul, Spider.apply = turned, mul, apply

return Spider
