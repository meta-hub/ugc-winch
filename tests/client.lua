-- The client half against a fake game: lua tests/client.lua .   (any Lua 5.4)
-- Cars slide on flat ground, never turning, but may face east from the start. Two games can be booted that share
-- the server and the cars, each pushing only what it runs.
local dir = arg[1]
local function check(c, m) if not c then error("FAIL: " .. m, 2) end print("ok  " .. m) end
local ORDER = {}
local clock, cars, games, peds = 0, {}, {}, {}
local STEP = 45           -- ms a tick, as slow as the game's scripts get

-- `now` is a client with ropes and rays; without it, one from before N322.
local function boot(id, now)
    local g = { id = id, ropes = {}, made = 0, handlers = {}, commands = {}, said = {}, frames = {} }
    local PED = 1000 + id
    peds[PED] = { x = 0, y = 0, z = 0 }
    g.ped = peds[PED]
    local function pos(e) return peds[e] or cars[e].pos end
    local function turned(e, o)
        if cars[e] and cars[e].east then return { x = o.y, y = -o.x, z = o.z } end
        return o
    end
    local function add(a, b) return { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z } end
    local bones = { wheel_lf = { x = -0.8, y = 1.4, z = -0.3 }, wheel_lr = { x = -0.8, y = -1.4, z = -0.3 } }
    local function joaat(n) return ({ wheel_lf = 1, wheel_lr = 2 })[n] or 0xFFFFFF00 end
    local env = setmetatable({}, { __index = _G })
    env.PLAYER = { PlayerPedId = function() return PED end }
    env.PED = {
        IsPedInAnyVehicle = function() return g.seat ~= nil end,
        GetPedBoneCoords = function(p, bone, o) assert(bone == 22798); return add(peds[p], { x = 0.2, y = 0.45, z = o.z }) end,
        GetVehiclePedIsUsing = function() return g.seat or 0 end,
    }
    env.VEHICLE = { GetPedInVehicleSeat = function(c, s) assert(s == -1); return cars[c].driver == id and PED or 0 end }
    env.Vehicles = {
        nearby = function() local o = {}; for c in pairs(cars) do o[#o + 1] = c end; table.sort(o); return o end,
        driver = function(c) local d = cars[c].driver; if d ~= id then return d end end,
    }
    env.ENTITY = {
        DoesEntityExist = function(e) return cars[e] ~= nil or peds[e] ~= nil end,
        GetEntityCoords = function(e) return add(pos(e), { x = 0, y = 0, z = 0 }) end,
        GetEntityModel = function(e) return cars[e].model end,
        GetOffsetFromEntityInWorldCoords = function(e, o) return add(pos(e), turned(e, o)) end,
        GetOffsetFromEntityGivenWorldCoords = function(e, p) local q = pos(e); return { x = p.x - q.x, y = p.y - q.y, z = p.z - q.z } end,
        GetEntityBoneIndexByName = function(_, h) assert(h >= -2 ^ 31 and h < 2 ^ 31); return (h == 1 or h == 2) and h or -1 end,
        GetWorldPositionOfEntityBone = function(e, i) return add(pos(e), i == 1 and bones.wheel_lf or bones.wheel_lr) end,
        N_0xA558E927B96DD88C = function(e) return cars[e].mass end,
        ApplyForceToEntity = function(e, kind, f, off, bone, localForce, localOff, byMass, a, b)
            assert(kind == 1 and bone == 0 and localForce == false and localOff == true and byMass == true)
            g.pushedAt = off
            assert(f.x == f.x and off.y, "finite")
            local c = cars[e]
            c.v.x, c.v.y, c.v.z = c.v.x + f.x, c.v.y + f.y, c.v.z
            c.pushedBy = c.pushedBy or {}
            c.pushedBy[id] = true
        end,
    }
    env.PHYSICS = { ActivatePhysics = function() end }
    env.CAM = { GetGameplayCamCoord = function() return { x = 0, y = -5, z = 2 } end }
    if now then
        -- Looking along +y from 5 m behind; g.look is what is there, if anything.
        env.CAM.GetGameplayCamRot = function(order) assert(order == 2); return { x = 0, y = 0, z = 0 } end
        env.CAM.GetGameplayCamCoord = function() return { x = g.ped.x, y = g.ped.y - 5, z = 1 } end
        env.SHAPETEST = {
            StartExpensiveSynchronousShapeTestLosProbe = function(from, to, flags, ignore, last)
                if flags == 2 then g.bumper = nil -- a bumper 0.3 m further out than the wheels say, up to z 0.2
                    for id, c in pairs(cars) do
                        if math.abs(from.x - c.pos.x) < 0.01 and math.abs(to.y - c.pos.y) < 0.01 then
                            local out = from.y > to.y and 1 or -1
                            local far = from.z < 0.2 and 2.5 or 1.5
                            g.bumper = { pos = { x = from.x, y = c.pos.y + out * far, z = from.z }, car = id }
                        end
                    end
                    return 6
                end
                assert(math.type(flags) == "integer" and ignore == PED and last == 7)
                assert(math.abs(from.y - g.ped.y) < 1e-6 and to.y > from.y and to.x == from.x, "ahead, from the player on")
                return 5
            end,
            GetShapeTestResult = function(ray, all)
                assert((ray == 5 or ray == 6) and all == false)
                local l = g.look
                if ray == 6 then l = g.bumper end
                return 2, l ~= nil, l and l.pos or { x = 0, y = 0, z = 0 }, { x = 0, y = -1, z = 0 }, l and l.car or 0
            end,
        }
        env.ENTITY.IsEntityAVehicle = function(e) return cars[e] ~= nil end
        local function place(e)
            if not e.entity then return e end
            assert(cars[e.entity] or peds[e.entity], "tied to something there")
            return add(pos(e.entity), e.offset or { x = 0, y = 0.4, z = 0 })
        end
        env.Ropes = {
            create = function(from, to, length, o)
                assert(length <= o.longest and o.longest <= 200)
                g.made = g.made + 1
                g.ropes[g.made] = { kind = o.kind, thickness = o.thickness, from = from, to = to, length = length, span = function()
                    local a, b = place(from), place(to)
                    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
                end }
                return g.made
            end,
            setLength = function(id, length) g.ropes[id].length = length end,
            delete = function(id) assert(g.ropes[id]); g.ropes[id] = nil end,
        }
    end
    env.GRAPHICS = { GetScreenCoordFromWorldCoord = function() return true, 0.5, 0.5 end }
    env.UI = { open = function() end, close = function() end, send = function(d)
        if d.type == "said" then g.said[#g.said + 1] = d.text else g.frame = d end
    end }
    env.Hash = { joaat = joaat }
    env.Timer = { now = function() return clock end }
    env.Log = { info = function(t) if os.getenv("LOUD") then print(id, t) end end, warn = function(t)
        if now or not t:find("not where you look") then error("warned: " .. t) end
        g.warned = (g.warned or 0) + 1
    end }
    env.Commands = { register = function(c) g.commands[c.name] = c.run end, held = function(n) return g.held == n end }
    env.Events = { on = function(n, f) g.handlers[n] = f end }
    env.Net = { toServer = function(n, ...) ORDER[#ORDER + 1] = { id, n, ... } end }
    env.Thread = {
        spawn = function(f) g.co = coroutine.create(f) end,
        sleep = function(ms) g.wake = clock + ms; coroutine.yield() end,
    }
    for _, f in ipairs({ "config", "rope", "client" }) do assert(loadfile(dir .. "/" .. f .. ".lua", "t", env))() end
    g.CONFIG = env.CONFIG
    g.wake = 0
    games[id] = g
    return g
end

-- The real server half, over a fake network.
local server = { handlers = {} }
do
    local env = setmetatable({
        Net = {
            expose = function() end,
            toClient = function(p, n, ...) games[p].handlers[n]({ source = 0 }, ...) end,
            broadcast = function(n, ...) for _, g in pairs(games) do g.handlers[n]({ source = 0 }, ...) end end,
        },
        Events = { on = function(n, f) server.handlers[n] = f end },
        Players = { position = function(p) return games[p].ped end },
        Log = { warn = function(t) error(t) end },
    }, { __index = _G })
    for _, f in ipairs({ "config", "rope", "server" }) do assert(loadfile(dir .. "/" .. f .. ".lua", "t", env))() end
end

local function copy(v)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do assert(type(x) ~= "function"); o[k] = copy(x) end
    return o
end

local GRIP = 6            -- m/s2 a braked car's tyres hold
local function run(ms)
    for _ = 1, ms // STEP do
        clock = clock + STEP
        for _, g in pairs(games) do
            if g.wake <= clock then
                local ok, err = coroutine.resume(g.co)
                assert(ok, err)
            end
        end
        local out = ORDER
        ORDER = {}
        for _, m in ipairs(out) do
            server.handlers[m[2]]({ source = m[1] }, table.unpack(copy({ table.unpack(m, 3) })))
        end
        local dt = STEP / 1000
        for _, c in pairs(cars) do
            local s = math.sqrt(c.v.x ^ 2 + c.v.y ^ 2)
            local k = s > 0 and math.max(0, s - (c.grip or GRIP) * dt) / s or 0
            c.v.x, c.v.y = c.v.x * k, c.v.y * k
            c.pos.x, c.pos.y = c.pos.x + c.v.x * dt, c.pos.y + c.v.y * dt
        end
    end
end
local function add(id, x, y, driver, mass, model)
    cars[id] = { pos = { x = x, y = y, z = 0 }, v = { x = 0, y = 0, z = 0 }, model = model or (0xFB00000000000000 | id), driver = driver, mass = mass or 1800 }
    return cars[id]
end
local function walk(g, x, y) g.ped.x, g.ped.y = x, y end

-- A tree ---------------------------------------------------------------------------------
local a = boot(1)
local car = add(10, 0, 0, 1)
a.seat = 10
run(1000)
a.seat, car.driver = nil, nil
walk(a, 30, 30)
a.commands.winch()
check(a.said[#a.said]:find("Stand at"), "no hook to take away from a car")
walk(a, 0, 3)
a.commands.winch()
check(a.said[#a.said]:find("from the front"), "the hook comes off the front winch")
walk(a, 0, 20)
run(500)
check(a.frame.hud.hand and #a.frame.ropes == 1, "carrying it, the rope is drawn")
a.commands.winchin()
check(a.said[#a.said]:find("Hook the winch"), "the motor waits for the hook")
a.commands.winch()
check(a.said[#a.said] == "Hooked here.", "hooked at the tree")
run(1000)
check(math.abs(car.pos.y) < 0.05, "a slack rope pulls nothing")
local before = a.frame.hud.length
a.commands.winchin()
run(5000)
check(a.frame.hud.length < before - 2 and car.pos.y > 2, "reeling in pulls the empty car along")
a.commands.winchin()
run(3000)
local rest, held = car.pos.y, a.frame.hud.length
run(3000)
check(math.abs(car.pos.y - rest) < 0.05 and a.frame.hud.length == held, "stopped, it holds still")
a.commands.winchout()
run(2000)
check(a.frame.hud.length > held + 2, "rope let out")
a.commands.winchout()
-- By its key: only while it is held.
local was = a.frame.hud.length
a.held = "winchout"
a.commands.winchout()
run(1000)
check(a.frame.hud.length > was + 1, "a held key lets rope out")
a.held = nil
run(100)
was = a.frame.hud.length
run(1000)
check(a.frame.hud.length == was and a.frame.hud.motor == 0, "let go, it stops")
a.held = "winchin"
a.commands.winchin()
run(1500)
a.held = nil
run(100)
check(a.frame.hud.length < was - 0.5 and a.frame.hud.motor == 0, "and the same reeling in")
car.v.y = -6
car.grip = 0
run(3000)
check(20.45 - (car.pos.y + 2.2) < a.frame.hud.length + 1 and math.abs(car.v.y) < 2, "a car sliding away is caught by the rope")
car.grip = nil
a.commands.winchin()
run(40000)
check(a.frame.hud.length == a.CONFIG.shortest, "reeled to the end, the motor stops there")
check(20.45 - (car.pos.y + 2.2) > 0.8, "and the car stops short of the tree")
a.commands.winch()
check(a.said[#a.said]:find("again"), "one press does not unhook")
run(3000)
a.commands.winch()
check(a.said[#a.said]:find("again"), "nor two far apart")
a.commands.winch()
run(500)
check(a.said[#a.said] == "Unhooked." and a.frame.hud == false, "two together do")

-- Another player's car ----------------------------------------------------------------------
cars = {}
local b = boot(2)
local mine = add(20, 0, 0, 1, 2500)
local his = add(21, 0, 15, 2, 1500)
a.seat, b.seat = 20, 21
walk(b, 0, 15)
run(1000)
a.commands.winch()
a.seat, mine.driver = nil, nil
walk(a, -0.2, 11.9)
run(500)
check(a.frame.hud.on == "the car's rear" and a.frame.dot, "the nearest point of their car is offered: " .. a.frame.hud.on)
walk(a, -1.0, 11.9)
run(100)
check(a.frame.hud.on == "the car's rear left", "and another corner from there: " .. a.frame.hud.on)
a.commands.winch()
a.seat, mine.driver = 20, 1
run(1000)
check(#b.frame.ropes == 1 and b.frame.hud == false, "they see the rope")
a.commands.winchin()
run(4000)
check(his.pos.y < 13 and mine.pos.y < 0.1, ("the lighter car comes, the heavier holds: %.1f and %.1f"):format(mine.pos.y, his.pos.y))
his.grip = 60
local stuck = his.pos.y
run(3000)
check(mine.pos.y > 0.5 and math.abs(his.pos.y - stuck) < 0.1, "with theirs stuck fast, the heavier winches itself up to it")
his.grip = nil
check(mine.pushedBy[1] and not mine.pushedBy[2] and his.pushedBy[2] and not his.pushedBy[1], "each game pushes only the car it runs")
his.driver, b.seat = nil, nil
his.pushedBy, mine.pushedBy = {}, {}
run(4000)
check(his.pushedBy[2] and not his.pushedBy[1], "their car left empty is still pulled by their game")
walk(b, his.pos.x, his.pos.y)
local c = b.commands.winch
c() c()
run(500)
check(a.said[#a.said]:find("let your hook go") and a.frame.hud == false and #b.frame.ropes == 0, "they can unhook themselves")

-- Snapping, and losing the car -----------------------------------------------------------------
a.commands.winch()
a.seat, mine.driver = nil, nil
walk(a, 0, mine.pos.y + 6)
a.commands.winch()
if a.said[#a.said]:find("Hooked to") then walk(a, 0, 0) end
run(500)
mine.pos.y = mine.pos.y - 30
mine.v.y, mine.grip = 0, 1e9
run(2500)
check(a.said[#a.said] == "The rope snapped.", "stretched too far for too long, it snaps")
mine.grip = nil
walk(a, 0, mine.pos.y + 3)
a.commands.winch()
run(500)
cars[20] = nil
run(12000)
check(a.said[#a.said]:find("car is gone"), "a winch whose car is gone goes too")
check(a.warned == 1, "a client that can't aim is told once")

-- With the game's ropes and a ray to aim by --------------------------------------------------------
games, cars, peds, ORDER = {}, {}, {}, {}
server.handlers["player:dropped"]({ source = 0 }, 1)
server.handlers["player:dropped"]({ source = 0 }, 2)
a, b = boot(1, true), boot(2, true)
mine, his = add(30, 0, 0, 1, 2500), add(31, 0, 15, 2, 1500)
a.seat, b.seat = 30, 31
walk(b, 0, 15)
run(1000)
local function only(g)
    local n, rope = 0, nil
    for _, r in pairs(g.ropes) do n, rope = n + 1, r end
    assert(n <= 1, "one rope to a winch")
    return rope
end
a.commands.winch()
a.seat, mine.driver = nil, nil
walk(a, 0, 6)
run(500)
check(only(a).from.offset.y == 2.5 and only(a).from.offset.z < 0.2, "it starts on the bumper, not where the wheels say")
check(only(a).to.bone == 22798 and only(a).kind == "wire" and #a.frame.ropes == 0, "the rope in the hand is the game's, none drawn")
walk(a, 0, 12)
run(500)
check(a.made == 1 and only(a).length >= only(a).span(), "it pays out as the player walks")
a.commands.winchrope(nil, { kind = "thin", mm = 5 })
run(100)
check(only(a).kind == "thin" and only(a).thickness == 0.005, "its look can be changed while testing")
a.commands.winchrope(nil, { kind = "wire" })
run(100)
check(a.frame.hud.why and not a.frame.hud.on and a.frame.hud.aims, "nothing at the middle of the screen, nothing to hook to")
a.commands.winch()
check(a.said[#a.said] == "Nothing in reach there.", "and pressing says so")
a.look = { pos = { x = 0, y = 17, z = 1 }, car = 31 }
run(100)
check(not a.frame.hud.on, "too far off is no good either")
a.look = { pos = { x = 0, y = 2, z = 0 }, car = 30 }
walk(a, 0, 3)
a.commands.winch()
check(a.said[#a.said]:find("own car"), "nor its own car")
walk(a, 0, 12)
a.look = { pos = { x = 0.37, y = 13.1, z = 0.42 }, car = 31 }
run(100)
check(a.frame.hud.on == "the car here" and a.frame.dot, "a spot on their car is marked")
a.commands.winch()
a.look = nil
run(1000)
local at = only(a).to.offset
check(only(a).to.entity == 31 and math.abs(at.x - 0.37) < 1e-6 and math.abs(at.y + 1.9) < 1e-6 and math.abs(at.z - 0.42) < 1e-6,
    "hooked at the very spot")
at = only(b).to.offset
check(only(b).from.entity == 30 and math.abs(at.x - 0.37) < 1e-6 and not b.frame, "their game hangs the same rope")
local made, len = a.made, only(a).length
a.held = "winchin"
a.commands.winchin()
for _ = 1, 100 do
    run(STEP)
    assert(only(a).length >= only(a).span() - 0.15, "the game's rope never pulls")
end
check(a.made == made and only(a).length < len - 1, "reeled in, the same rope gets shorter")
a.held = nil
a.commands.winch() a.commands.winch()
run(500)
check(not only(a) and not only(b), "unhooked, both ropes go")

a.look = nil
walk(a, 0, mine.pos.y + 3)
a.commands.winch()
walk(a, 3, mine.pos.y + 8)
a.look = { pos = { x = 3, y = mine.pos.y + 9, z = 1.3 }, car = 0 }
run(100)
a.commands.winch()
run(1000)
check(a.said[#a.said] == "Hooked here." and only(a).to.z == 1.3 and only(b).to.z == 1.3, "hooked to a tree where they looked")
a.commands.winch() a.commands.winch()
run(500)

-- A car facing east is pulled by its front, not by whichever part is to the north.
mine.east = true
walk(a, mine.pos.x + 3, mine.pos.y)
a.commands.winch()
walk(a, mine.pos.x + 12, mine.pos.y)
a.look = { pos = { x = a.ped.x, y = a.ped.y + 1, z = 1 }, car = 0 }
run(100)
a.commands.winch()
a.held = "winchin"
a.commands.winchin()
run(2000)
a.held = nil
check(a.pushedAt.x > 2 and math.abs(a.pushedAt.y) < 0.2, "a car facing east is pulled by its front")
cars[30] = nil
run(1000)
check(not only(a) and not only(b), "no rope hangs on a car that is gone")
print("all passed")
