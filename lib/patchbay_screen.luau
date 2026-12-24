-- The phone's own screen, for Patchbay. This file belongs in scripts/lib. Without it the app is drawn over the phone.
--
-- While the app is open, the phone object shows a surface of ours in place of its home screen, so the app is on the phone
-- itself and not on top of the picture. The way to do this in GTA VI was worked out by others: Palmshift and Phone Kit, as
-- credited in Leonida Exchange (MIT).

local Screen = { version = 1, id = nil, ent = nil, own = nil, draws = 0, missed = 0, fails = 0, used = -1, leaving = nil, warmed = 0 }
local FORMAT = 28 -- 8 bits each of red, green, blue and alpha

-- On 2026-12-23 the game went down as the app came up: NVIDIA's driver gave up when a pipeline was bound for the first time.
-- VODKA knows the fault: it comes when several of its threads do that at once, and 200 pieces in the first picture on a new
-- kind of surface are shared out among all of them. So the first pictures of a session are one single piece.
Screen.GENTLE = 16 -- pictures
Screen.WATCH = 8 -- seconds until the app counts as safely on the phone

local kit = nil

-- given: call, exists, clock, log, W and H of the app, GAME from the drawing library, and trying, which is told true just
-- before the first picture and false when all has gone well.
Screen.start = function(given) kit = given end

local function target_of(ent)
	local ok, id = kit.call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", ent, 0)
	if ok and type(id) == "number" then return id end
	return nil
end

local function show(ent, id)
	local ok, done = kit.call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", ent, 0, id)
	return ok and done == 1
end

-- Gives the phone its own screen back. The surface itself is let go a moment later, once nothing on
-- screen can still be using it.
Screen.release = function()
	if Screen.id == nil then return end
	if kit.exists(Screen.ent) then show(Screen.ent, Screen.own) end
	if Screen.leaving == nil then Screen.leaving = kit.clock() + 0.6 end
end

-- Whether there is a surface for this phone to draw on now.
Screen.take = function(ent)
	if Screen.fails >= 2 then return false end
	if Screen.id ~= nil and Screen.leaving == nil and Screen.ent == ent then return true end
	if Screen.id ~= nil then
		Screen.release()
		return false
	end
	local own = target_of(ent)
	if own == nil or own <= 0 then
		Screen.fails = Screen.fails + 1
		return false
	end
	local ok, id = kit.call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", kit.W * 2, kit.H * 2, FORMAT, false)
	if not ok or type(id) ~= "number" or id <= 0 then
		Screen.fails = Screen.fails + 1
		kit.log("no surface for the phone's screen: drawing over it instead")
		return false
	end
	Screen.id, Screen.ent, Screen.own, Screen.draws, Screen.missed = id, ent, own, 0, 0
	return true
end

-- A tick without a new picture: what is on the phone stays.
Screen.hold = function() Screen.used = kit.clock() end

-- Every tick, after drawing: closes the screen when the app did not use it, and tidies up behind it.
Screen.tend = function()
	if Screen.since ~= nil and kit.clock() - Screen.since > Screen.WATCH then
		Screen.since = nil
		kit.trying(false)
	end
	if Screen.id == nil then return end
	if Screen.leaving == nil then
		if Screen.used ~= kit.clock() then Screen.release() end
		return
	end
	if kit.exists(Screen.ent) and target_of(Screen.ent) == Screen.id then show(Screen.ent, Screen.own) end
	if kit.clock() >= Screen.leaving then
		kit.call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", Screen.id)
		Screen.id, Screen.ent, Screen.own, Screen.leaving = nil, nil, nil, nil
	end
end

-- When the mod is unloaded the surface is left to the game: letting go of it at once could pull it from under the phone.
Screen.leave = function()
	if Screen.id ~= nil and kit.exists(Screen.ent) then show(Screen.ent, Screen.own) end
end

-- pieces: what the drawing library has recorded, laid out flat.
Screen.draw = function(ent, pieces)
	Screen.used = kit.clock()
	if Screen.warmed == 0 and Screen.since == nil then
		Screen.since = kit.clock()
		kit.trying(true)
	end
	local ok, monitor = kit.call("HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
	if not ok or type(monitor) ~= "number" or not kit.call("HUD::SET_TEXT_RENDER_ID", "i32->", Screen.id) then
		Screen.fails = 2
		return
	end
	local gentle, most = Screen.warmed < Screen.GENTLE, kit.GAME.max_per_frame - 20
	if gentle then most = 1 end
	for i, p in ipairs(pieces) do
		if i > most then break end
		kit.call(kit.GAME.native, kit.GAME.sig, p[10], p[11], (p[2] + p[4] / 2) / kit.W, (p[3] + p[5] / 2) / kit.H,
			p[4] / kit.W, p[5] / kit.H, 0, math.floor(p[6] + 0.5), math.floor(p[7] + 0.5), math.floor(p[8] + 0.5),
			math.floor(p[9] * 255 + 0.5), p[12], p[13], p[14], p[15])
	end
	-- Always hand drawing back to the monitor: other mods and the game draw there.
	kit.call("HUD::SET_TEXT_RENDER_ID", "i32->", monitor)
	if gentle then
		Screen.warmed = Screen.warmed + 1
		return
	end
	Screen.draws = Screen.draws + 1
	-- The first frames are drawn unseen, so the phone never shows an empty surface. The game puts its own
	-- screen back now and then, so ours is set again every frame.
	if Screen.draws < 3 then return end
	if show(ent, Screen.id) or target_of(ent) == Screen.id then
		Screen.missed = 0
		if not Screen.said then
			Screen.said = true
			kit.log("app runs on the phone's own screen")
		end
	else
		Screen.missed = Screen.missed + 1
		if Screen.missed > 30 then
			Screen.fails = 2
			kit.log("the phone did not take the app's screen: drawing over it instead")
			Screen.release()
		end
	end
end

return Screen
