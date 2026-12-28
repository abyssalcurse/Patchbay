-- The fake city again, in Luau, so the mod runs on the real engine. tests/real.js puts the mod's
-- source above this file as `local function load_mod(vise, require) ... return S, save, lock end`, and VISE's
-- own drawing library as load_font() and load_draw(vise, require).
local NIL = string.rep("\0", 16)

local function city(seed)
    math.randomseed(seed)
    local g = { heard = {}, emits = {}, loud = {}, dots = {}, calls = {}, logs = {}, ents = {}, count = 0, down = {}, was = {}, store = {}, wanted = 0,
        drawing = false, drawn = 0, tick_cb = nil, hud_cb = nil, unload_cb = nil, fault = nil,
        frame = 0, sprites = {}, peak = 0, phone = false, tile = nil, opened = false, pad = {}, target = 5, rid = 1, sent = {} }
    local hud = {}
    local id = 0
    function g.add(kind, x, y)
        id += 1
        local h = buffer.create(16)
        buffer.writeu32(h, 0, id)
        buffer.writeu32(h, 12, 0xABCD)
        local handle = buffer.tostring(h)
        g.ents[handle] = { kind = kind, x = x, y = y, z = 0, heading = 0 }
        g.count += 1
        if kind == "car" then g.ents[g.add("ped", x, y)].car = handle end -- every car gets a driver
        return handle
    end
    g.me = g.add("ped", 0, 0)
    g.cam = { pitch = -0.1, yaw = 0 }

    local function near(kind, x, y, z, r, seated)
        local best, bd = nil, r
        for h, e in g.ents do
            local d = math.sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2 + (e.z - z) ^ 2)
            if e.kind == kind and h ~= g.me and d <= bd and (seated or not e.car) then best, bd = h, d end
        end
        return best
    end
    local function mm3(t) local h = 7 for i = 1, #t do h = (h * 31 + string.byte(t, i)) % 1099511627689 end return string.format("0x%016X", h) end -- another for every name
    g.mm3 = mm3
    local impl = {
        ["STREAMING::HAS_MODEL_LOADED"] = function() return true end,
        ["VISE::_CREATE_PED"] = function(model, x, y, z)
            local h = g.add("ped", x, y)
            g.ents[h].model = model
            table.insert(g.sent, h)
            return 1
        end,
        ["PATH::_FIND_CLOSEST_NAVMESH_POINT"] = function(x, y, z) return x, y, z end,
        ["TASK::TASK_ARREST_PED"] = function(_, h) g.ents[h].cuffed = true end,
        ["TASK::TASK_GO_TO_ENTITY"] = function(h, o) g.ents[h].x, g.ents[h].y = g.ents[o].x + 1.5, g.ents[o].y end,
        ["TASK::TASK_GO_TO_ENTITY_WHILE_AIMING_AT_ENTITY"] = function(h, o) g.ents[h].x, g.ents[h].y = g.ents[o].x + 1.5, g.ents[o].y end,
        ["TASK::TASK_START_SCENARIO_IN_PLACE_HASH"] = function(h, pose) if pose == #"shared_kneel_bkneedown" * 7919 then g.ents[h].knees = true end end,
        ["VISE::_CREATE_VEHICLE"] = function(model, x, y, _, heading)
            local h = g.add("prop", x, y)
            g.ents[h].kind, g.ents[h].model, g.ents[h].heading = "car", model, heading
            return 1
        end,
        ["PED::SET_PED_INTO_VEHICLE"] = function(h, car) g.ents[h].inside = car end,
        ["TASK::TASK_ENTER_VEHICLE"] = function(h, car) g.ents[h].inside = car end,
        ["TASK::TASK_LEAVE_ANY_VEHICLE"] = function(h)
            local at = g.ents[g.ents[h].inside]
            g.ents[h].inside, g.ents[h].x, g.ents[h].y = nil, at.x, at.y
        end,
        ["PED::IS_PED_IN_ANY_VEHICLE"] = function(h) return g.ents[h].inside ~= nil or g.ents[h].car ~= nil end,
        ["TASK::TASK_VEHICLE_DRIVE_WANDER"] = function(_, car) g.ents[car].x += 40 end,
        ["TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT"] = function(_, car, x, y) g.ents[car].x, g.ents[car].y = x, y end,
        ["PED::DELETE_PED"] = function(b) g.ents[buffer.readstring(b, 0, 16)] = nil end,
        ["ENTITY::_DELETE_ENTITY_DEFERRED"] = function(h) g.ents[h] = nil end,
        ["TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY"] = function(h, o) g.ents[h].x, g.ents[h].y = g.ents[o].x + 0.6, g.ents[o].y end,
        ["ENTITY::DELETE_ENTITY"] = function(b) g.ents[buffer.readstring(b, 0, 16)] = nil buffer.fill(b, 0, 0, 16) end,
        ["PATH::GET_APPROX_HEIGHT_FOR_POINT"] = function() return 0 end,
        ["PED::GET_PED_CONFIG_FLAG"] = function(h) return g.ents[h].proud == true end,
        ["PED::SET_PED_CONFIG_FLAG"] = function(h, _, on) g.ents[h].proud = on end,
        ["PED::SET_ENABLE_HANDCUFFS"] = function(h, on) g.ents[h].cuffed = on end,
        ["TASK::IS_PED_CUFFED"] = function(h) return g.ents[h].cuffed == true end,
        ["TASK::TASK_COMBAT_PED"] = function(_, h) g.ents[h].dead = true end,
        ["ENTITY::IS_ENTITY_DEAD"] = function(h) return g.ents[h].dead == true end,
        ["MAP::BLIP_ADD_FOR_COORDS"] = function(_, x, y, z) assert(x == x and y == y and z == z) g.dot = (g.dot or 300) + 1 g.dots[g.dot] = { x, y, z } return g.dot end,
        ["MAP::SET_BLIP_SPRITE"] = function(id) assert(g.dots[id], "a picture for a dot that is gone") end,
        ["MAP::SET_BLIP_COORDS"] = function(id, x, y, z) if not g.dots[id] then return false end g.dots[id] = { x, y, z } return true end,
        ["MAP::REMOVE_BLIP"] = function(b) g.dots[buffer.readi32(b, 0)] = nil buffer.writei32(b, 0, 0) end,
        ["VEHICLE::GET_VEHICLE_ENGINE_HEALTH"] = function() return 1 end,
        ["HUD::_GET_ENTITY_RENDER_TARGET_ID"] = function() return g.target end,
        ["HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID"] = function() return 1 end,
        ["HUD::SET_TEXT_RENDER_ID"] = function(id) g.rid = id end,
        ["GRAPHICS::_ALLOCATE_RENDER_TARGET"] = function() return 901 end,
        ["GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY"] = function(_, _, id) g.target = id return 1 end,
        ["CLOCK::GET_CLOCK_HOURS"] = function() return 18 end,
        ["CLOCK::GET_CLOCK_MINUTES"] = function() return 22 end,
        ["ENTITY::GET_ENTITY_SPEED"] = function() return 0 end,
        ["PED::IS_PED_HUMAN"] = function(h) return not g.ents[h].animal end,
        ["ENTITY::IS_ENTITY_A_VEHICLE"] = function(h) return g.ents[h].kind == "car" end,
        ["PED::GET_PED_NEARBY_VEHICLES"] = function(_, b)
            local n, cap = 0, buffer.readi32(b, 0)
            for h, e in g.ents do if e.kind == "car" and n < cap then buffer.writestring(b, 8 + n * 16, h) n += 1 end end
        end,
        ["MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED"] = function() return 555 end,
        ["ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND"] = function() return if g.phone then g.hand else NIL end,
        ["ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND"] = function() return NIL end,
        ["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(h, x, y, z)
            local e, c, s = g.ents[h], math.cos(0.1), math.sin(0.1)
            return e.x + x * c + z * s, e.y + y, e.z - x * s + z * c
        end,
        ["MISC::GET_FRAME_COUNT"] = function() return g.frame end,
        ["GRAPHICS::_IS_TEXTURE_IN_DICT"] = function() return true end,
        ["GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV"] = function(...) g.drawn += 1 table.insert(g.sprites, { ... }) end,
        ["GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION"] = function(a, b) buffer.writei32(a, 0, 1920) buffer.writei32(b, 0, 1080) end,
        ["SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"] = function(x1, y1, z1, x2, y2, z2)
            g.struck = nil
            g.side = nil
            if g.room then
                local best = 1
                for _, w in { { 3, 0, 1 }, { 2, 6, -1 }, { 3, 3, -1 } } do
                    local a, b = ({ x1, y1, z1 })[w[1]], ({ x2, y2, z2 })[w[1]]
                    local t = (w[2] - a) / (b - a)
                    if (b - a) * w[3] < 0 and t >= 0 and t < best then
                        best = t
                        g.side = { x1 + (x2 - x1) * t, y1 + (y2 - y1) * t, z1 + (z2 - z1) * t, 0, 0, 0 }
                        g.side[w[1] + 3] = w[3]
                    end
                end
            end
            local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2 + (z2 - z1) ^ 2)
            local ux, uy, uz = (x2 - x1) / len, (y2 - y1) / len, (z2 - z1) / len
            for h, e in g.ents do
                if e.hangs then
                    local at = (e.x - x1) * ux + (e.y - y1) * uy + (e.z - z1) * uz
                    local off = math.sqrt((x1 + ux * at - e.x) ^ 2 + (y1 + uy * at - e.y) ^ 2 + (z1 + uz * at - e.z) ^ 2)
                    if at > 0 and at < len and off < e.hangs then g.struck = { h, x1 + ux * at, y1 + uy * at, z1 + uz * at } end
                end
            end
            if g.floor and g.struck == nil and z1 > 0 and z2 < 0 then g.struck = { NIL, x1, y1, 0 } end
            return 77
        end,
        ["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(h, x, y, z) local e = g.ents[h] e.x, e.y, e.z = x, y, z end,
        ["SCRIPT::_GET_NEAREST_ROBBERY_SITE"] = function() return 777 end,
        ["SCRIPT::_GET_ENTITY_FIXTURE_TYPE_COUNT"] = function(site, kind) assert(site == 777) return kind == 3 and 1 or kind == 1 and 1 or 0 end,
        ["SCRIPT::_TRIGGER_ROBBERY_ITEM_EVENT"] = function(site, kind, i, who, code)
            assert(site == 777 and (kind == 3 or kind == 1 and code == #"unlocksafe" * 7919) and i == 0 and who == g.me) if kind == 1 then g.unlocked = true end
        end,
        ["SCRIPT::_HAS_PED_ROBBERY_SITE_FLAG"] = function(_, site, bit) assert(site == 777) return bit == 28 and g.marked == true or bit == g.mark end,
        ["ENTITY::CREATE_MODEL_HIDE"] = function(x, y, z, r, model)
            for h, e in g.ents do if e.model == model and math.abs(e.x - x) + math.abs(e.y - y) + math.abs(e.z - z) < r then g.ents[h] = nil end end
        end,
        ["SHAPETEST::GET_SHAPE_TEST_RESULT"] = function(_, hit, at, normal, who)
            buffer.writei32(hit, 0, if g.struck then 1 else 0)
            if g.struck then
                buffer.writestring(who, 0, g.struck[1])
                for i = 1, 3 do buffer.writef32(at, (i - 1) * 4, g.struck[i + 1]) end
            end
            if g.room and not g.struck and g.side then
                buffer.writei32(hit, 0, 1)
                for i = 1, 3 do buffer.writef32(at, (i - 1) * 4, g.side[i]) buffer.writef32(normal, (i - 1) * 4, g.side[i + 3]) end
            end
            return 2
        end,
        ["ENTITY::GET_ENTITY_MODEL"] = function(h) if g.sig == "h->u32" then return if h == g.hand then 555 else 12 end return g.ents[h].model or "0x00000000000000AA" end,
        ["MISC::GET_MODEL_DIMENSIONS"] = function(_, lo, hi)
            for i, v in { -1, -2.4, -0.4 } do buffer.writef32(lo, (i - 1) * 8, v) end
            for i, v in { 1, 2.4, 1.1 } do buffer.writef32(hi, (i - 1) * 8, v) end
        end,
        ["PLAYER::PLAYER_PED_ID"] = function() return g.me end,
        ["ENTITY::DOES_ENTITY_EXIST"] = function(h) return g.ents[h] ~= nil end,
        ["ENTITY::GET_ENTITY_COORDS"] = function(h) local e = g.ents[h] return e.x, e.y, e.z end,
        ["ENTITY::GET_ENTITY_HEADING"] = function(h) return g.ents[h].heading end,
        ["ENTITY::SET_ENTITY_HEADING"] = function(h, v) g.ents[h].heading = v end,
        ["ENTITY::GET_ENTITY_VELOCITY"] = function() return 0, 5, 0 end,
        ["VEHICLE::GET_CLOSEST_VEHICLE"] = function() g.fault = "called the lookup that crashes the game" return NIL end,
        ["ITEMSETS::CREATE_ITEMSET"] = function() g.nsets = (g.nsets or 2) + 1 g.sets = g.sets or {} g.sets[g.nsets] = {} return g.nsets end,
        ["ENTITY::IS_ENTITY_AN_OBJECT"] = function(h) return g.ents[h].kind == "prop" end,
        ["PED::IS_PED_RAGDOLL"] = function(h) return g.ents[h].floored == true end,
        ["VOLUME::_CREATE_VOLUME_BY_HASH"] = function() return 40 end,
        ["0xD0BFF476779E8E5E"] = function(_, set, kind)
            assert(kind == 1 or kind == 2, "asked for a list of all things")
            local list, want = {}, if kind == 1 then "ped" else "car"
            for h, e in g.ents do if e.kind == want then table.insert(list, h) end end
            g.sets[set] = list
            return #list
        end,
        ["ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET"] = function(i, set) return if g.sets[set] and g.sets[set][i + 1] then set * 1000 + i + 1 else 0 end,
        ["0x2B1050F111FB3F50"] = function(n) return g.sets[n // 1000][n % 1000] or NIL end,
        ["PED::GET_CLOSEST_PED"] = function(x, y, z, r, _, _, out, seated)
            local h = near("ped", x, y, z, r, seated)
            if h then buffer.writestring(out, 0, h) end
            return h ~= nil
        end,
        ["PED::GET_VEHICLE_PED_IS_USING"] = function(h) return g.ents[h].car or NIL end,
        ["CAMERA::GET_GAMEPLAY_CAM_COORD"] = function() return 0, -3, 1.6 end,
        ["CAMERA::GET_GAMEPLAY_CAM_ROT"] = function() return g.cam.pitch, 0, g.cam.yaw end,
        ["CAMERA::CREATE_CAMERA_WITH_PARAMS"] = function() return 77 end,
        ["GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD"] = function(x, y, z, a, b)
            local c, s = math.cos(g.cam.yaw), math.sin(g.cam.yaw)
            local dx, dy = x, y + 3
            local f = -s * dx + c * dy
            if f < 0.05 then return false end
            local u, v = 0.5 + (c * dx + s * dy) / f * 0.6, 0.5 - (z - 1.6 - f * math.tan(g.cam.pitch)) / f * 1.07
            if u < 0 or u > 1 or v < 0 or v > 1 then return false end
            buffer.writef32(a, 0, u) buffer.writef32(b, 0, v)
            return true
        end,
        ["PATH::IS_POINT_ON_ROAD"] = function() return true end,
        ["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return g.wanted end,
        ["PLAYER::SET_PLAYER_WANTED_LEVEL"] = function(_, n) g.wanted = n end,
        ["PLAYER::CLEAR_PLAYER_WANTED_LEVEL"] = function() g.wanted = 0 end,
        ["PED::GET_PED_MONEY"] = function() return 123 end,
    }
    local function fits(t, v)
        if t == "h" then return type(v) == "string" and #v == 16 end
        if t == "b" then return type(v) == "boolean" end
        if t == "u64" then return type(v) == "string" and string.match(v, "^0x%x+$") ~= nil end
        if t == "buf" or t == "sbuf" then return type(v) == "buffer" end
        return type(v) == "number" and v == v and math.abs(v) < math.huge and (t == "f32" or v % 1 == 0)
    end
    local BY_HASH = { ["0x9F47B86CD5A28148"] = "GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV", ["0x42128CC45D5AE796"] = "GRAPHICS::_IS_TEXTURE_IN_DICT", ["0x030EFF3E882056A7"] = "MISC::GET_FRAME_COUNT" }
    local function native(name, sig, ...)
        name = BY_HASH[name] or name
        local args, want = { ... }, {}
        for t in string.gmatch(string.split(sig, "->")[1], "[^,]+") do
            if t == "v3" then for _ = 1, 3 do table.insert(want, "f32") end else table.insert(want, t) end
        end
        if g.drawing then g.fault = name .. " called while drawing" end
        if select("#", ...) ~= #want then g.fault = name .. ": wrong argument count" end
        for i, t in want do if not fits(t, args[i]) then g.fault = name .. ": argument " .. i .. " is not " .. t end end
        if name ~= "GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV" then table.insert(g.calls, { name = name, args = args }) end
        g.sig = sig
        if impl[name] then return impl[name](...) end
        return nil
    end
    local vise = {
        log = function(t) assert(#t <= 256, "log line over 256 bytes") table.insert(g.logs, t) end,
        on_tick = function(f) g.tick_cb = f end, on_unload = function(f) g.unload_cb = f end,
        mm3_64 = mm3,
        joaat = function(t) return #t * 7919 end,
        audio = { play_at = function(f, x, y, z, o) assert(x == x and y == y and z == z and o.volume > 0 and o.volume <= 1.5, "odd sound") table.insert(g.loud, { f, o.volume }) return #g.loud end,
            play = function() return false end, stop = function(id) assert(type(id) == "number") g.stopped = id return true end },
        events = { on = function(name, f) g.heard[name] = f return 1 end, emit = function(name, v) g.emits[name] = v or true return 0 end },
        native = { available = function() return true end, call = native, resolve = function() return "0x0000000000000001" end,
            handle_valid = function(h) return type(h) == "string" and #h == 16 and h ~= NIL end },
        input = { is_down = function(k) return g.down[k] == true end,
            just_pressed = function(k) return g.down[k] == true and not g.was[k] end,
            is_key_down = function() return next(g.down) ~= nil end, pad_connected = function() return true end, pad_type = function() return "xbox" end,
            pad_is_down = function(k) return g.pad[k] == true end, pad_axis = function(k) return (g.sticks or {})[k] or 0 end },
        subtitle = { show = function(t) assert(#t <= 240, "long subtitle") g.sub = t return 1 end, clear = function() g.sub = "" return true end },
        gameui = { picture_rgba = function(name, w, h, b) assert(buffer.len(b) == w * h * 4, "picture size") return "0x00000000000000F0" end, picture_release = function() return true end,
            notice = function(_, _, t) assert(type(t) == "string") return 1 end, generation = function() return 1 end,
            game_atlas = function() return nil, "building" end, texture_set = function() return false end, texture_set_release = function() return true end,
            picture_load = function() if g.no_atlas then return false, "unavailable" end return "0x00000000000000BB" end, picture_release = function() return true end,
            picture_rgba = function(name, w, h, px) assert(buffer.len(px) == w * h * 4, "icon size") if name == "patchbay_tile" then g.icon = px end return "0x00000000000000CC" end,
            phone = { is_open = function() return g.phone end, screen_rect = function() return 0.775, 0.445, 0.175, 0.485 end,
                overlay_set = function() return true end, app_remove = function() g.tile = nil return true end,
                app_add = function(_, label) if not g.phone then return false, "unavailable" end g.tile = label return 7 end,
                app_poll = function() local v = g.opened g.opened = false return if v then 7 else 0 end } },
        storage = { get = function(k) return g.store[k] end, set = function(k, v) g.store[k] = v return true end },
        ui = { on_hud = function(f) table.insert(hud, f) end, available = function() return true end, viewport_size = function() return 1920, 1080 end,
            draw_rect = function() end, draw_text = function() end },
    }
    for _, api in vise do if type(api) == "table" then table.freeze(api) end end
    table.freeze(vise)
    local font, draw, nav, npc, look, parts
    local function req(name)
        if name == "ui_kit_font" then font = font or load_font() return font end
        if name == "world_nav" then nav = nav or load_nav(vise, req) return nav end
        if name == "npc_director" then npc = npc or load_npc(vise, req) return npc end
        if name == "patchbay_locks" then return load_locks() end
        if name == "patchbay_font" then return load_letters(vise) end
        if name == "patchbay_cams" then return load_cams(vise, req) end
        if name == "patchbay_safes" then return load_safes(vise) end
        if name == "patchbay_atms" then return load_atms(vise) end
        if name == "patchbay_kite" then return load_kite(vise) end
        if name == "patchbay_people" then return load_people(vise) end
        if name == "patchbay_app" then return load_app(vise) end
        if name == "patchbay_keys" then g.keys = load_keys(vise, req) return g.keys end
        if name == "ui_kit_look" then look = look or load_look(vise, req) return look end
        if name == "ui_kit_parts" then parts = parts or load_parts(vise, req) return parts end
        if name == "patchbay_screen" then return load_glow(vise) end
        if name == "patchbay_pads" then return load_pads(vise) end
        if name == "patchbay_jammer" then return load_jammer(vise, req) end
        if name == "patchbay_tags" then return load_tags(vise) end
        if name == "patchbay_custody" then return load_custody() end
        if name == "patchbay_crawler" then return load_crawler(vise, req) end
        if name == "patchbay_spider" then return load_spider() end
        assert(name == "ui_kit_draw", "unknown module " .. name)
        draw = draw or load_draw(vise, req)
        return draw
    end
    g.hand = g.add("prop", 0, -2.77)
    g.ents[g.hand].z = 1.6 + 0.23 * math.tan(g.cam.pitch)
    g.S, g.save, g.lock = load_mod(vise, req)

    function g.tick(n, dt)
        for _ = 1, n or 1 do
            g.frame += 1
            table.clear(g.sprites)
            -- The controller, as the plugin tells of it.
            local bits, sum, s = { DPAD_UP = 1, DPAD_DOWN = 2, DPAD_LEFT = 4, DPAD_RIGHT = 8, START = 16, BACK = 32, LS = 64, RS = 128, LB = 256, RB = 512, A = 4096, B = 8192, X = 16384, Y = 32768 }, 0, g.sticks or {}
            for k, down in g.pad do if down then sum += bits[k] or 0 end end
            local text = tostring(sum) for _, k in { "LT", "RT", "LX", "LY", "RX", "RY" } do text ..= " " .. tostring(math.round((s[k] or 0) * 1000)) end
            if g.heard["patchbay.pads"] then g.heard["patchbay.pads"](text .. " 1 0 0") end
            g.tick_cb(dt or 0.05)
            g.peak = math.max(g.peak, #g.sprites)
            g.was = table.clone(g.down)
            if not g.no_overlay then
                g.drawing = true
                for _, f in hud do f() end
                g.drawing = false
            end
            if g.fault then error(g.fault) end
        end
    end
    function g.press(k) g.down[k] = true g.tick() g.down[k] = nil g.tick() end
    function g.calls_to(name, i, want)
        local n = 0
        for _, c in g.calls do
            if string.find(c.name, "::" .. name, 1, true) and (i == nil or c.args[i] == want) then n += 1 end
        end
        return n
    end
    function g.last(n)
        return table.concat(table.move(g.logs, math.max(1, #g.logs - n + 1), #g.logs, 1, {}), " | ")
    end
    function g.said(word)
        for _, l in g.logs do if string.find(l, word, 1, true) then return true end end
        return false
    end
    function g.errors()
        for _, l in g.logs do
            if string.find(l, "failed", 1, true) or string.find(l, "switched off", 1, true) or string.find(l, "refused", 1, true) then return l end
        end
        return nil
    end
    if seed >= 0 then g.no_overlay = true g.tick(59) table.clear(g.calls) end
    return g
end

-- Opens whichever lock is there through the keyboard. A chase is without its tracer.
local WAYS, KEY = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }, { "I", "K", "J", "L" }
local function solve(g)
    local p = g.S.puzzle
    if p.kind == "crack" then
        for _ = 1, 60 do if not p.over then p.pick = p.right g.press("O") end end g.tick(20)
    elseif p.kind == "route" then
        for i, twist in p.twist do for _ = 1, (4 - twist) % 4 do if not p.over then p.at = i g.press("O") end end end
    elseif p.kind == "timing" then
        while not p.over do local row = p.rows[p.row] row.at, row.drift, row.t = 0.5, 0, row.pass * 0.5 g.press("O") end
    elseif p.kind == "chase" then
        p.hunters = {}
        while not p.over do
            local first, queue, i, goal = { [p.me.at] = 0 }, { p.me.at }, 1, nil
            while queue[i] and not goal do
                local at = queue[i] i += 1
                for way, d in WAYS do
                    local to = at + d[1] + d[2] * 7
                    if p.open[at][way] and first[to] == nil then
                        first[to] = if first[at] == 0 then way else first[at] table.insert(queue, to)
                        if p.keys[to] or (p.keys_left == 0 and to == p.exit) then goal = goal or to end
                    end
                end
            end
            assert(goal, "no way to a key")
            local was = p.me.at g.press(KEY[first[goal]])
            for _ = 1, 10 do if p.me.at == was then g.tick() end end
        end
    else
        while not p.over do if p.show then g.tick() else g.press(KEY[p.song[p.at]]) end end
    end
    assert(p.over == "won", "the " .. p.kind .. " lock did not open")
    for _ = 1, 30 do if g.S.puzzle == p then g.tick() end end
    assert(g.S.puzzle ~= p, "the opened lock stayed on screen")
end
local function deck(g, page, digit) g.save.panel = true g.S.charge = 12 table.clear(g.S.cool) g.S.page = page if not g.S.deck then g.press("B") end g.press(tostring(digit)) end

local passed, failed = 0, 0
local seen = 0
local function test(name, fn)
    seen += 1
    if (seen - 1) % PARTS ~= PART - 1 then return end
    local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
    if ok then passed += 1 print("ok    " .. name) else failed += 1 print("FAIL  " .. name .. "\n" .. err) end
end

test("scan, unlock and draw", function()
    local g = city(1) local car = g.add("car", 0, 15) g.down.Z = true g.tick(3) g.press("6")
    assert(g.calls_to("SET_VEHICLE_DOORS_LOCKED", 1, car) == 1, "not unlocked") assert(g.drawn > 0, "nothing drawn")
end)
test("a person found through a real buffer keeps one profile", function()
    local g = city(1) local ped = g.add("ped", 0, 12) g.down.Z = true g.tick(3)
    assert(g.S.targets[1] and g.S.targets[1].ent == ped, "not found") local n = g.S.targets[1].info.name g.tick(30) assert(g.S.targets[1].info.name == n, "profile changed")
end)
test("a camera under a ceiling is seen, and you can look through it", function()
    local g = city(1) local h = g.add("prop", 1, 1) local e = g.ents[h] e.z, e.hangs, e.model = 2.7, 0.2, g.mm3("prop_am_cctv_camera_05a")
    g.cam.yaw, g.cam.pitch = -0.2, 0.2 g.down.Z = true g.tick(90) assert(g.said("cameras: seen "), "not seen: " .. g.last(3))
    assert(g.S.targets[1] and g.S.targets[1].kind == "camera", "no target") g.S.charge = 12 g.press("2") g.tick(5) assert(g.S.mode == nil, "a second line") g.press("1") g.down.Z = nil g.tick(3)
    assert(g.S.mode == "cctv", "not looking through it") g.press("BACKSPACE") assert(g.S.mode == nil, "does not leave") g.tick(100) assert(g.ents[h] ~= nil, "the camera is gone")
    assert(g.calls_to("_SUPPRESS_WITNESSES_FOR_PED") + g.calls_to("_FORCE_RESET_ROBBERY_SITE") + g.calls_to("SET_MAX_WANTED_LEVEL") == 0, "touches the shop") assert(g.errors() == nil, g.errors())
end)
test("an alarm panel is switched off from where you stand", function()
    local g = city(1) g.floor = true local h = g.add("prop", 1, 6) local e = g.ents[h] e.z, e.hangs, e.model = 1.5, 0.12, g.mm3("prop_am_alarm_keypad_01a") g.mark = 17
    local me = g.ents[g.me] local x, y = me.x, me.y g.cam.yaw, g.cam.pitch = -0.12, 0 g.down.Z = true g.tick(60) assert(g.said("panel: "), "not found: " .. g.last(3))
    local at = nil for i, t in g.S.targets do if t.kind == "panel" then at = i end end assert(at == 1, "not the target: " .. tostring(at)) g.S.charge = 12 g.press("1") g.down.Z = nil
    assert(g.emits["patchbay.alarm.shop"] == 777 and g.emits["patchbay.alarm.device"] == #"patchbay_probe_3" * 7919 and g.emits["patchbay.alarm.listen"], "not begun") assert(g.calls_to("_TRIGGER_ROBBERY_ITEM_EVENT") == 0, "sent before it listens")
    local function answer(what) g.heard["patchbay.alarm.state"](what) g.tick(2) end
    answer("listening") assert(g.calls_to("_TRIGGER_ROBBERY_ITEM_EVENT") == 1, "not shown") answer("ready") assert(g.emits["patchbay.alarm.off"] == "131072 0 2", "off: " .. tostring(g.emits["patchbay.alarm.off"])) g.marked = true answer("off")
    assert(g.said("is off, marks"), "not off: " .. g.last(3)) assert(g.S.charge < 10.5, "charge") assert(me.x == x and me.y == y and g.calls_to("SET_ENTITY_COORDS_NO_OFFSET") == 0, "moved you") assert(g.errors() == nil, g.errors())
end)
test("a cash machine pays out", function()
    local g = city(1) g.floor = true local h = g.add("prop", 0, 6) local e = g.ents[h] e.z, e.hangs, e.heading, e.model = 1.1, 0.3, math.pi, g.mm3("prop_am_atm_int_bankofliberty_01a")
    g.cam.yaw, g.cam.pitch = 0, 0 g.down.Z = true g.tick(60) assert(g.said("cash machine: seen "), "not found: " .. g.last(3)) g.S.charge = 12 g.lock.bag = { "timing" } g.press("1") g.down.Z = nil g.tick(2)
    local p = g.S.puzzle assert(p and p.level == 2, "no lock") solve(g) g.tick(40) assert(g.calls_to("_ADD_CASH") + g.calls_to("_CREATE_OBJECT") > 0, "pays nothing: " .. g.last(3)) assert(g.errors() == nil, g.errors())
end)
test("a safe is cracked and unlocked", function()
    local g = city(1) g.floor = true local h = g.add("prop", 0, 6) local e = g.ents[h] e.z, e.hangs, e.model = 0.9, 0.3, g.mm3("prop_am_rob_safe_medium_keypad_01a")
    g.cam.yaw, g.cam.pitch = 0, -0.05 g.down.Z = true g.tick(60) assert(g.said("safe: seen "), "not found: " .. g.last(3)) g.S.charge = 12 g.press("1") g.down.Z = nil g.tick(2)
    local p = g.S.puzzle assert(p and p.kind == "crack" and p.long == 4, "no lock") solve(g) assert(g.S.puzzle == nil and g.S.charge > 11, "it was fast")
    local function answer(what) g.heard["patchbay.alarm.state"](what) g.tick(2) end answer("listening") answer("ready") assert(type(g.emits["patchbay.alarm.safe"]) == "string", "does not ask which") answer("safe 0") assert(not g.unlocked, "at once") g.tick(20)
    assert(g.unlocked, "not sent: " .. g.last(3)) answer("changed") g.tick(2) assert(g.said("has stirred"), "not noticed: " .. g.last(3)) assert(g.errors() == nil, g.errors())
end)
test("an alarm panel nobody has seen is looked up in the shop", function()
    local g = city(1) local h = g.add("prop", 30, 6) local e = g.ents[h] e.z, e.hangs, e.model = 1.5, 0.12, g.mm3("prop_am_alarm_keypad_01a") g.mark = 17
    g.cam.yaw, g.cam.pitch = 1.5, 0 g.down.Z = true g.tick(12) assert(g.emits["patchbay.alarm.listen"], "does not ask") local function answer(what) g.heard["patchbay.alarm.state"](what) g.tick(2) end
    answer("listening") answer("ready") assert(g.emits["patchbay.alarm.where"] == 2, "where: " .. tostring(g.emits["patchbay.alarm.where"])) g.heard["patchbay.alarm.spot"]("1 30.050 5.960 0.370") g.heard["patchbay.alarm.spot"]("nonsense") g.heard["patchbay.alarm.spot"]("0 4.000 4.000 0.400") answer("told") g.tick(20)
    assert(g.said(" looked up, kept, 1 in all"), "not found: " .. g.last(3)) assert(#g.save.panels == 1 and math.abs(g.save.panels[1].x - 30) < 0.2, "place") assert(g.errors() == nil, g.errors())
end)
test("every car and person hack", function()
    for _, exp in { false, true } do for _, kind in { "car", "ped" } do for d = 1, 9 do
        local g = city(d) g.save.experimental = exp g.add(kind, 0, 12) g.add("ped", 6, 14)
        g.down.Z = true g.tick(3) g.S.charge = 12 g.press(tostring(d)) g.tick(20) g.press("BACKSPACE") g.tick(180)
        assert(g.errors() == nil, g.errors())
    end end end
end)
test("every line of the app", function()
    for page = 1, 3 do for d = 1, 7 do
        local g = city(d) for i = 0, 5 do g.add("car", i * 5 - 12, 20 + i * 3) g.add("ped", i * 4 - 9, 12) end
        g.save.panel = true g.press("B") g.tick(12) g.press("B") deck(g, page, d) if g.S.puzzle then solve(g) end g.tick(if page == 2 and d == 2 then 2500 else 900) if g.S.mode then g.press("U") g.tick(100) end
        assert(#g.S.effects == 0, "effects left over") assert(g.errors() == nil, g.errors())
    end end
end)
for _, kind in { "route", "timing", "chase", "echo", "crack" } do test("60 " .. kind .. " locks open, at every level, and are drawn", function()
    for s = 1, 60 do local g = city(s) g.wanted = 2 + s % 3 g.lock.bag = { kind } deck(g, 2, 1) local p = g.S.puzzle
        assert(p.kind == kind and p.level == ({ 1, 2, 3 })[1 + s % 3], "lock " .. p.kind .. p.level) assert(not p.over, "starts open") g.tick(1) assert(#g.sprites > 60 and #g.sprites < 330, "pieces: " .. #g.sprites)
        solve(g) assert(g.wanted == 0, "no reward") assert(g.errors() == nil, g.errors()) end
end) end
test("new locks are laid quickly", function()
    local locks, worst = load_locks(), 0
    for _, kind in locks.KINDS do for level = 1, 3 do for seed = 1, 150 do
        local best = 1 -- of three goes at the same lock: the PC may be busy with something else
        for _ = 1, 3 do math.randomseed(seed) local t = os.clock() locks.new(kind, level) best = math.min(best, os.clock() - t) end
        worst = math.max(worst, best)
    end end end
    assert(worst < 0.012, string.format("%.1f ms", worst * 1000)) print(string.format("slowest lock to lay: %.2f ms", worst * 1000))
end)
test("Kite and remote drive", function()
    local g = city(1) g.press("U") g.down.W = true g.tick(600) g.down.W = nil g.press("BACKSPACE") assert(g.S.mode == nil and g.calls_to("DESTROY_CAM") == 1, "Kite stayed open")
    g = city(1) local car = g.add("car", 0, 15) g.down.Z = true g.tick(3) g.press("4") g.down = { W = true, A = true } g.tick(200)
    assert(g.calls_to("TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT") > 0 and g.ents[car].x < -1, "nobody steers to the left: " .. g.ents[car].x)
    g.ents[car] = nil g.tick(2) assert(g.S.mode == nil, "drive outlived the car")
end)
test("cell jammer", function()
    local g = city(1) g.press("U") g.tick(20) g.press("C") g.tick(60) assert(g.calls_to("_SUPPRESS_WITNESS_REPORTS_FOR_PED") > 40, "does nothing")
    g.press("BACKSPACE") g.tick(60) local n = g.calls_to("_SUPPRESS_WITNESS_REPORTS_FOR_PED") g.press("U") g.press("U") g.tick(5) local after = g.calls_to("_SUPPRESS_WITNESS_REPORTS_FOR_PED") g.tick(60)
    assert(n > 90 and g.calls_to("_SUPPRESS_WITNESS_REPORTS_FOR_PED") == after, "outlives the Kite") assert(g.errors() == nil, g.errors())
end)
test("text mode when the library has no atlas", function()
    local g = city(-1) g.no_atlas = true g.no_overlay = true g.wanted = 3 g.tick(90) g.add("car", 0, 15) g.down.Z = true g.tick(3)
    assert(string.find(g.sub, "6 Unlock", 1, true), "no hack list: " .. tostring(g.sub)) g.down = {} deck(g, 2, 1)
    for _, k in table.clone(g.S.puzzle.code) do g.press(k) end
    assert(g.S.puzzle == nil and g.wanted == 0, "code lock did not open") assert(g.drawn == 0, "drew without the atlas")
end)
test("VISE's own library draws the corners, app and puzzle in the game frame", function()
    local g = city(1) g.add("car", 0, 15) g.down.Z = true g.tick(12)
    local arms = 0 for _, p in g.sprites do if p[8] == 58 and p[9] == 214 and p[10] == 100 and p[11] == 255 and math.min(p[5] * 1920, p[6] * 1080) < 3.1 and math.max(p[5] * 1920, p[6] * 1080) <= 44.1 then arms += 1 end end
    assert(arms == 8, "corner pieces: " .. arms) g.down = {} g.tick(2) assert(#g.sprites == 0, "still drawing when idle")
    g.phone = true g.tick(130) assert(g.tile == "Patchbay", "no tile") assert(buffer.readu32(g.icon, (31 * 64 + 31) * 4) == 0xFF64D63A, "icon centre") g.opened = true g.tick(32) assert(g.S.deck, "app did not open") assert(g.target == 901 and g.rid == 1, "not on the phone's own screen")
    for _, p in g.sprites do assert(p[7] == 0 and p[3] >= 0 and p[3] <= 1 and p[4] >= 0 and p[4] <= 1, "a piece is off the phone") end
    for _ = 1, 5 do g.press("P") g.tick(1) assert(#g.sprites > 60 and #g.sprites < 330, "app pieces: " .. #g.sprites) end
    g.press("BACKSPACE") g.phone = false deck(g, 2, 1) g.tick(1) assert(#g.sprites > 60 and #g.sprites < 330, "puzzle pieces: " .. #g.sprites) assert(g.errors() == nil, g.errors())
end)
test("the page for keys and buttons in the look of the game: over the whole screen, every line, time nearly stands still, and all is put back", function()
    for _, by in { "keys", "pad" } do
        local g = city(1) g.tick(60) assert(g.heard["patchbay.page"], "nobody listens to the pause menu") g.heard["patchbay.page"]("open") g.tick(8)
        assert(g.keys.page and g.keys.full, "no page") assert(g.calls_to("SET_TIME_SCALE", 1, 0.05) == 1, "time goes on")
        local function press(key, button) if by == "keys" then g.press(key) else g.pad = { [button] = true } g.tick() g.pad = {} g.tick() end end
        if by == "pad" then press("RIGHT", "DPAD_RIGHT") press("LEFT", "LB") assert(g.keys.page.column == 1, "LB does not change the side") press("RIGHT", "RB") assert(g.keys.page.column == 2, "RB does not") end
        local most, whole = 0, 0
        for k = 1, 28 do
            press("DOWN", "DPAD_DOWN") most = math.max(most, #g.sprites)
            for _, p in g.sprites do if p[5] > 0.99 and p[6] > 0.99 then whole += 1 end assert(p[3] + p[5] / 2 > -0.02 and p[3] - p[5] / 2 < 1.02 and p[4] + p[6] / 2 > -0.02 and p[4] - p[6] / 2 < 1.02, "a piece is off the screen") end
        end
        assert(whole >= 24, "it does not cover the screen") assert(most > 120 and most < 345, by .. ": pieces " .. most) print("      pieces of the page, " .. by .. ": " .. most)
        assert(g.keys.page.row == 2, "round and round: " .. g.keys.page.row)
        press("ENTER", "A") for _ = 1, 3 do g.tick() end assert(g.keys.page.waits and #g.sprites < 345, "it does not ask") if by == "pad" then g.pad = { X = true } g.tick() g.pad = {} g.tick() end
        for _ = 1, 170 do g.tick() end assert(not g.keys.page.waits, "it waits for ever")
        press("BACKSPACE", "B") g.tick(3) assert(g.keys.page == nil and not g.S.deck and #g.sprites == 0, "it does not close") assert(g.calls_to("SET_TIME_SCALE", 1, 1) == 1, "time stays slow") assert(g.errors() == nil, g.errors())
        g.heard["patchbay.page"]("open") g.tick(8) assert(g.keys.page and g.calls_to("SET_TIME_SCALE", 1, 0.05) == 2, "a second time") g.unload_cb("reload") assert(g.calls_to("SET_TIME_SCALE", 1, 1) == 2, "time stays slow after unloading")
    end
end)
test("tags from the Kite: set, moved along, off with the person, and gone with the mod", function()
    local g = city(1) for h in g.ents do if h ~= g.me and h ~= g.hand then g.ents[h] = nil g.count -= 1 end end
    g.press("U") g.tick(20) assert(g.S.mode == "kite", "not flying") local function dots() local n = 0 for _ in g.dots do n += 1 end return n end
    local function at(h) local e = g.ents[h] local dx, dy, dz = e.x - g.S.cx, e.y - g.S.cy, (e.z or 0) + 0.3 - g.S.cz g.S.yaw, g.S.pitch = math.atan2(-dx, dy), math.atan2(dz, math.sqrt(dx * dx + dy * dy)) g.tick(6) end
    local a, b = g.add("ped", 2, 25), g.add("ped", -8, 28) g.tick(30) at(a) g.press("T") at(b) g.press("RIGHT") assert(dots() == 2, "dots: " .. dots())
    g.ents[a].x = 5 g.tick(3) local found = false for _, d in g.dots do found = found or d[1] == 5 end assert(found, "the dot stays behind")
    g.press("BACKSPACE") g.tick(20) assert(g.S.mode == nil and dots() == 2, "gone with the Kite's picture") g.ents[a].dead = true g.tick(20) assert(dots() == 1, "a dead one keeps the dot")
    g.ents[b] = nil g.count -= 1 g.tick(5) assert(dots() == 0, "somebody who is gone keeps the dot") assert(g.errors() == nil, g.errors())
    local c = g.add("ped", 0, 22) g.press("U") g.tick(30) at(c) g.press("T") assert(dots() == 1, "a third one") g.unload_cb("reload") assert(dots() == 0, "left behind by the mod")
end)
test("the volumes from the pause menu: told to the plugin, kept, and heard; nonsense changes nothing", function()
    local g = city(1) g.tick(60) local list = g.emits["patchbay.sounds"]
    assert(type(list) == "string" and string.find(list, "vol_radio|Dispatch|w|100|100|150|radio_check|100|", 1, true) and string.sub(list, 1, 26) == "radio|Radio Calls|s|1|1|1|", "the list: " .. tostring(list))
    local set = g.heard["patchbay.volumes"] assert(set, "nobody listens") for _, odd in { "", "vol_radio|", "vol_radio|x", "vol_radio|-1", "vol_radio|151", "vol_radio|nan", "vol_radio|inf", "credits|7", "|" } do set(odd) end set(nil) set(5)
    assert(g.save.vol_radio == 100 and g.save.radio == true and g.save.credits == 0, "nonsense counts")
    g.save.panel = true g.press("B") g.tick(12) table.clear(g.loud) g.press("RIGHT") assert(#g.loud == 1 and math.abs(g.loud[1][2] - 0.3) < 1e-6, "as before: " .. #g.loud)
    set("radio|0 vol_radio|40 vol_hacks|110 vol_app|50") g.tick(1) assert(g.save.radio == false and g.save.vol_radio == 40 and g.save.vol_hacks == 110 and g.save.vol_app == 50, "not set")
    assert(g.store.save.vol_radio == 40 and string.find(g.emits["patchbay.sounds"], "radio|Radio Calls|s|0|1|1||0|", 1, true) == 1 and string.find(g.emits["patchbay.sounds"], "vol_app|App|v|50|100|150|", 1, true), "not kept, or the plugin does not know")
    table.clear(g.loud) g.press("RIGHT") assert(#g.loud == 1 and math.abs(g.loud[1][2] - 0.15) < 1e-6, "the app at 50") set("vol_app|0") table.clear(g.loud) g.press("RIGHT") assert(#g.loud == 0, "0 is heard") assert(g.errors() == nil, g.errors())
end)
test("animals are skipped, cars found", function()
    local g = city(1) local dog = g.add("ped", 0, 9) g.ents[dog].animal = true local car = g.add("car", 1, 15) g.down.Z = true g.tick(8)
    assert(#g.S.targets == 1 and g.S.targets[1].ent == car, "targets: " .. #g.S.targets)
end)
test("police and crew, made with VISE's own library", function()
    for key, word in { ["3"] = "police done", ["4"] = " done after" } do
        local g = city(1) local p = g.add("ped", 0, 14) g.down.Z = true g.tick(8) g.S.charge = 12 g.press(key) g.down = {} g.tick(2200)
        assert(#g.sent == (if key == "3" then 2 else 3), "people made: " .. #g.sent) assert(g.errors() == nil, g.errors())
        local said = false for _, l in g.logs do if string.find(l, word, 1, true) then said = true end end
        assert(said, g.last(4))
        assert(#g.S.squads == 0, "squad left over")
        if key == "3" then assert(g.ents[p] == nil and g.said("squad car left with them"), g.last(4)) end
    end
end)
test("unload puts the game back", function()
    local g = city(1) deck(g, 2, 2) solve(g) g.press("U") g.unload_cb("reload")
    assert(g.calls_to("DISABLE_LODLIGHTS", 1, false) == 1 and g.calls_to("FREEZE_ENTITY_POSITION", 2, false) == 1, "something left on")
end)
local slowest, total, ticks, peak = 0, 0, 0, 0
test("the Spider walks up a wall and along the ceiling on the real engine", function()
    local g = city(1) g.room = true g.ents[g.me].z = 1 g.tick(5)
    g.press("G") assert(g.S.mode == "spider", "mode: " .. tostring(g.S.mode) .. " " .. g.last(3)) g.tick(40)
    g.down.W = true g.down.LSHIFT = true
    local wall, top = false, false
    for _ = 1, 900 do g.tick() if g.S.cz > 1 and g.S.cy > 5 then wall = true end if g.S.cz > 2 and g.S.cy < 4.5 then top = true break end end
    assert(wall and top, "wall " .. tostring(wall) .. ", ceiling " .. tostring(top) .. ": " .. g.S.cx .. " " .. g.S.cy .. " " .. g.S.cz) assert(g.errors() == nil, g.errors())
    g.down = {} g.press("BACKSPACE") g.tick(100) assert(g.S.mode == nil, "still driving") g.unload_cb("reload") assert(g.errors() == nil, g.errors())
end)

for s = 1, 6 do test("random play, city " .. s, function()
    local K2 = { "A", "B", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }
    local K = string.split("Z T B U O P W A S D Y N I J K L BACKSPACE 1 2 3 4 5 6 7 8 9", " ")
    do
        local g = city(s) g.save.experimental = s % 2 == 1 local r = math.random
        for _ = 1, 4000 do
            if r(9) == 1 and g.count < 60 then g.add(if r(2) == 1 then "car" else "ped", r(80) - 40, r(80) - 20) end
            if r(30) == 1 then for _, e in g.ents do if e.kind == "ped" and r(200) == 1 then e.floored = not e.floored end end
            for h in g.ents do if h ~= g.me and h ~= g.hand and r(3) == 1 then g.ents[h] = nil g.count -= 1 break end end end
            g.down[K[r(#K)]] = if r(3) > 1 then true else nil
            if r(40) == 1 then g.phone = not g.phone end
            if r(25) == 1 then g.opened = g.phone end
            g.pad = if r(6) == 1 then { [K2[r(6)]] = true } else {}
            g.cam.yaw, g.cam.pitch = r(628) / 100, r(60) / 100 - 0.4
            if r(4) == 1 then g.S.charge = 12 end
            local t = os.clock() g.tick() t = os.clock() - t
            slowest = math.max(slowest, t) total += t ticks += 1
            if #g.calls > 5000 then table.clear(g.calls) end
        end
        peak = math.max(peak, g.peak)
        assert(g.errors() == nil, g.errors())
    end
end) end
print(string.format("\nMost pieces drawn in one frame: %d of 360", peak))
print(string.format("Tick on this PC: %.3f ms average, %.2f ms slowest (fake game included)", total / math.max(ticks, 1) * 1000, slowest * 1000))
print(string.format("%s: %d passed, %d failed, %d tests in all", _VERSION, passed, failed, seen))
if failed > 0 then error("tests failed") end
