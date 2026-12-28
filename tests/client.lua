-- The client half against a fake game: lua tests/client.lua .   (any Lua 5.4)
-- Cars slide on flat ground, never turning, but may face east from the start. Two games can be booted that share
-- the server and the cars, each pushing only what it runs.
local dir = arg[1]
local function check(c, m) if not c then error("FAIL: " .. m, 2) end print("ok  " .. m) end
local ORDER = {}
local clock, cars, games, peds = 0, {}, {}, {}
local TESTING = true      -- with the commands for tuning
local STEP = 45           -- ms a tick, as slow as the game's scripts get

local E, R = 101, 0xC70BFBB8 -- the inputs
local function boot(id, noPrompts)
    local g = { id = id, prompts = {}, shown = 0, own = {}, ropes = {}, made = 0, handlers = {}, commands = {}, said = {}, frames = {} }
    local PED = 1000 + id
    peds[PED] = { x = 0, y = 0, z = 0 }
    g.ped = peds[PED]
    local function pos(e) return peds[e] or cars[e].pos end
    local function turned(e, o)
        if cars[e] and cars[e].east then return { x = o.y, y = -o.x, z = o.z } end
        return o
    end
    local function add(a, b) return { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z } end
    local bones = { wheel_lf = { x = -0.8, y = 1.4, z = -0.3 }, wheel_lr = { x = -0.8, y = -1.4, z = -0.3 },
        wheel_rf = { x = 0.8, y = 1.4, z = -0.3 } }
    local function joaat(n) return ({ wheel_lf = 1, wheel_lr = 2, wheel_rf = 3, INPUT_CONTEXT = E, INPUT_SCRIPT_PAD_RIGHT = 103 })[n] or 0xFFFFFF00 end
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
        DoesEntityExist = function(e) -- as the engine: asking about one that is gone is an error
            if cars[e] == nil and peds[e] == nil then error("handle " .. e .. " refers to an entity that no longer exists") end
            return true
        end,
        GetEntityCoords = function(e) return add(pos(e), { x = 0, y = 0, z = 0 }) end,
        GetEntityModel = function(e) return cars[e].model end,
        GetOffsetFromEntityInWorldCoords = function(e, o) return add(pos(e), turned(e, o)) end,
        GetOffsetFromEntityGivenWorldCoords = function(e, p) local q = pos(e); return { x = p.x - q.x, y = p.y - q.y, z = p.z - q.z } end,
        GetEntityBoneIndexByName = function(e, h) assert(h >= -2 ^ 31 and h < 2 ^ 31); return (h == 1 or h == 2 or h == 3 and not cars[e].bike) and h or -1 end,
        GetWorldPositionOfEntityBone = function(e, i) return add(pos(e), ({ bones.wheel_lf, bones.wheel_lr, bones.wheel_rf })[i]) end,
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
    env.CAM = {}
    -- g.down is the input held, g.full one held until full.
    env.PAD = { SetInputExclusive = function(pad, h) assert(pad == 0 and (h == E or h == R or h == 103)); g.own[h] = clock end,
        IsControlPressed = function(pad, h) assert(pad == 0 or pad == 2); return h == g.down end }
    env.Prompts = {
        create = function(text, control, o)
            if noPrompts then error("no prompts here") end
            g.shown = g.shown + 1
            local c = type(control) == "string" and joaat(control) or control
            assert(#text <= 7, "a word")
            g.prompts[g.shown] = { text = text, control = c, hold = o.hold, while_held = o.whileHeld }
            return g.shown
        end,
        held = function(p) assert(g.prompts[p]); return false end,
        used = function(p)
            p = assert(g.prompts[p])
            assert(p.hold)
            return g.full == p.control
        end,
        hidden = function(p) return g.off and assert(g.prompts[p]).control == g.off and 12 or nil end,
        delete = function(p) assert(g.prompts[p]); g.prompts[p] = nil end,
    }
    -- The prompts shown, in order: "Hook, hold Cancel, R Release".
    function g.says()
        local o = {}
        for _, p in pairs(g.prompts) do o[#o + 1] = (p.control == R and "R " or (p.hold or p.while_held) and "hold " or "") .. p.text end
        table.sort(o)
        return table.concat(o, ", ")
    end
    do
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
        if d.type == "said" then g.said[#g.said + 1] = d.text else assert(d.type == "aim"); g.aim = d end
    end }
    env.Hash = { joaat = joaat }
    env.Timer = { now = function() return clock end }
    env.Log = { debug = function() end, info = function(t) if os.getenv("LOUD") then print(id, t) end end, warn = function(t)
        if not (noPrompts and t:find("no prompts")) then error("warned: " .. t) end
        g.warned = (g.warned or 0) + 1
    end }
    env.Commands = { register = function(c) g.commands[c.name] = c.run end, held = function(n) return g.down == ({ winchkeye = E, winchkeyr = R })[n] and g.down ~= nil end }
    env.Events = { on = function(n, f) g.handlers[n] = f end }
    env.Net = { toServer = function(n, ...)
        if n == "winch:length" then g.length = ... elseif n == "winch:set" then g.length = (...).length end
        ORDER[#ORDER + 1] = { id, n, ... }
    end }
    env.Thread = {
        spawn = function(f) g.co = coroutine.create(f) end,
        sleep = function(ms) g.wake = clock + ms; coroutine.yield() end,
    }
    for _, f in ipairs({ "config", "rope", "client" }) do
        assert(loadfile(dir .. "/" .. f .. ".lua", "t", env))()
        if f == "config" then
            check(env.CONFIG.testing == false, "it ships with testing off")
            env.CONFIG.testing = TESTING
        end
    end
    g.CONFIG, g.env = env.CONFIG, env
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
        Log = { warn = function(t) error(t) end, info = function(t) server.said = t end },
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

local function tap(g)
    g.down = E
    run(STEP * 3)
    g.down = nil
    run(STEP * 2)
end
local function fill(g)
    g.down = E
    run(800)
    g.full = E
    run(STEP * 2)
    g.full, g.down = nil, nil
    run(STEP * 2)
end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end
local function tree(g, y) g.look = { pos = { x = g.ped.x, y = y, z = 1 }, car = 0 } end

-- A tree ---------------------------------------------------------------------------------
local a = boot(1)
local car = add(10, 0, 0, 1)
a.seat = 10
run(1000)
check(count(a.prompts) == 0, "no prompt while driving")
a.commands.winch()
run(500)
check(a.said[#a.said]:find("Get out") and count(a.ropes) == 0, "the hook can't be taken from inside a car")
a.seat, car.driver = nil, nil
walk(a, 30, 30)
run(1000)
check(count(a.prompts) == 0, "nor from far away")
a.commands.winch()
check(a.said[#a.said]:find("Stand at"), "and typed it says so")
walk(a, 0, 3.7)
run(1000)
check(count(a.prompts) == 0, "nor 1.2 m from the bumper")
walk(a, 0, 3.4)
run(1000)
check(a.says() == "Winch", "0.9 m from the bumper it shows, though the wheels say 1.2")
walk(a, 0, 3.7)
run(300)
check(count(a.prompts) == 0, "and it goes at once when the player steps away")
local spare = add(11, 0, 9, 1)
spare.driver = nil
walk(a, 0, 11.9)
run(1000)
check(a.says() == "Winch", "another car's winch is offered")
cars[11] = nil
local bike = add(12, 0, 9)
bike.bike = true
run(1000)
check(count(a.prompts) == 0, "a motorbike has no winch")
a.commands.winch()
run(100)
check(count(a.ropes) == 0 and a.said[#a.said]:find("Stand at"), "nor when typed")
walk(a, 0, 3)
run(1000)
tap(a)
walk(a, 0, 6)
a.look = { pos = { x = 0, y = 7, z = 0.4 }, car = 12 }
run(100)
tap(a)
check(a.says():find("Pull"), "but a car's hook goes on one")
a.look = nil
a.commands.winchoff()
cars[12] = nil
walk(a, 0, 11.9)
run(1000)
check(count(a.prompts) == 0, "a car the game takes away is forgotten")
walk(a, 0, 3)
run(1000)
check(a.says() == "Winch" and clock - a.own[E] <= STEP, "at the winch of our car its prompt shows, the key is its own")
a.down = E
run(2000)
check(count(a.ropes) == 1 and a.says() == "hold Cancel", "pressed, the hook is in the hand, and E still held does not cancel")
a.down = nil
run(100)
tap(a)
check(count(a.ropes) == 1, "nor does a tap, with nothing to hook it to")
fill(a)
run(1000)
check(count(a.ropes) == 0 and a.says() == "Winch", "held until full, it is put away")
tap(a)
walk(a, 0, 20)
run(500)
a.commands.winchin()
check(a.said[#a.said]:find("Hook the winch"), "the motor waits for the hook")
tree(a, 20.45)
run(100)
check(a.says() == "Hook, hold Cancel" and a.aim.on and a.aim.dot, "a tree in reach is offered and marked")
a.down = E
run(600)
check(a.says() == "Hook, hold Cancel", "while E is held it may yet be a cancel")
a.down = nil
run(100)
check(a.says() == "Hook, hold Cancel" and count(a.ropes) == 1, "let go in between, it is neither")
tap(a)
check(a.says() == "R Release, Unhook, hold Pull" and not a.aim.on, "tapped, it is hooked, and the prompts are the motor's")
a.look = nil
walk(a, 0, 12)
run(1000)
check(a.says() == "R Release, hold Pull", "away from the rope's ends there is no unhooking")
check(math.abs(car.pos.y) < 0.05, "a slack rope pulls nothing")
local before = a.length
a.down = E
run(5000)
check(a.length < before - 2 and car.pos.y > 2, "held, it reels in and pulls the empty car along")
a.down = nil
run(3000)
local rest, held = car.pos.y, a.length
run(3000)
check(math.abs(car.pos.y - rest) < 0.05 and a.length == held, "let go, it holds still")
a.down = R
run(2000)
a.down = nil
run(100)
check(a.length > held + 2, "and R lets rope out while held")
held = a.length
a.commands.winchin()
run(1000)
a.commands.winchin()
run(100)
check(a.length < held - 0.5, "typed, it runs until typed again")
held = a.length
run(1000)
check(a.length == held, "and then holds")
car.v.y = -6
car.grip = 0
run(3000)
check(20.45 - (car.pos.y + 2.5) < a.length + 1 and math.abs(car.v.y) < 2, "a car sliding away is caught by the rope")
car.grip = nil
walk(a, 0, 20)
run(100)
held = a.length
a.down = E
run(1500)
check(a.length < held - 0.5 and count(a.ropes) == 1, "beside the hook, holding E pulls and does not unhook")
a.down = nil
run(100)
a.seat, car.driver = 10, 1
run(100)
check(a.says() == "R Release, hold Pull", "from the driver's seat only the motor's")
a.down = E
run(40000)
check(a.length == a.CONFIG.shortest and a.says() == "R Release", "reeled to the end, the motor stops there")
a.down = nil
run(100)
check(20.45 - (car.pos.y + 2.5) > 0.8, "and the car stops short of the tree")
a.seat, car.driver = nil, nil
run(100)
tap(a)
run(500)
check(count(a.ropes) == 1 and a.says() == "hold Cancel", "a tap beside the hook takes it back in the hand")
walk(a, 3, 18)
tree(a, 19)
run(100)
check(a.says() == "Hook, hold Cancel", "ready to hook to something else, far from the car's winch")
tap(a)
check(a.says():find("Unhook") and count(a.ropes) == 1, "and there it hooks")
tap(a)
fill(a)
run(500)
check(count(a.ropes) == 0, "taken back and held, it is put away")

-- Another player's car ----------------------------------------------------------------------
cars = {}
local b = boot(2)
local mine = add(20, 0, 0, 1, 2500)
local his = add(21, 0, 15, 2, 1500)
a.seat, b.seat = 20, 21
walk(b, 0, 15)
run(1000)
local function hookHis()
    a.seat, mine.driver = nil, nil
    walk(a, 0, mine.pos.y + 3)
    run(1000)
    tap(a)
    walk(a, 0, his.pos.y - 3)
    a.look = { pos = { x = 0, y = his.pos.y - 2, z = 0.4 }, car = 21 }
    run(200)
    assert(a.says() == "Hook, hold Cancel", a.says())
    tap(a)
    a.look = nil
end
hookHis()
a.seat, mine.driver = 20, 1
run(1000)
check(count(b.ropes) == 1 and b.says() == "hold Unhook", "they see the rope, and may only unhook it")
a.down = E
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
-- Handed on: the client says who has it now, whoever drove it last.
a.env.Vehicles.runs = function(c) return c == 21 end
b.env.Vehicles.runs = function() return false end
his.pushedBy = {}
run(1000)
check(his.pushedBy[1] and not his.pushedBy[2], "and once it is handed on, by the game that has it")
a.env.Vehicles.runs, b.env.Vehicles.runs = nil, nil
a.down = nil
walk(b, his.pos.x, his.pos.y - 2)
run(500)
assert(b.says() == "Unhook")
tap(b)
run(500)
check(a.said[#a.said]:find("let your hook go") and count(a.ropes) == 0 and count(b.ropes) == 0, "they can unhook themselves")

-- Snapping, and losing the car -----------------------------------------------------------------
mine.v.y, his.v.y = 0, 0
his.pos.y = mine.pos.y + 15
run(500)
hookHis()
run(500)
mine.pos.y = mine.pos.y - 30
mine.v.y, mine.grip = 0, 1e9
his.grip = 1e9
run(2000)
check(a.said[#a.said] ~= "The rope snapped.", "their car answers late: more patience with it")
run(2500)
check(a.said[#a.said] == "The rope snapped.", "stretched too far for too long, it snaps")
check(server.said:find("player 1's snapped") ~= nil, "and the server's log says what was seen")
mine.grip, his.grip = nil, nil
walk(a, 0, mine.pos.y + 3)
run(1000)
tap(a)
cars[20] = nil
run(12000)
check(a.said[#a.said]:find("car is gone") and count(a.prompts) == 0, "a winch whose car is gone goes too")

-- A game that hides its prompts, at a car the player was never seen to drive.
games, cars, peds, ORDER = {}, {}, {}, {}
server.handlers["player:dropped"]({ source = 0 }, 1)
server.handlers["player:dropped"]({ source = 0 }, 2)
a = boot(1)
a.off = E
add(24, 0, 0)
walk(a, 0, 3)
run(900)
check(a.says() == "Winch", "any car nobody drives offers its winch")
run(3000)
check(a.says() == "Winch" and a.prompts[a.shown].control == 103 and a.shown == 2, "its input off, the prompt moves to the key's next")
tap(a)
run(500)
check(a.says() == "hold Cancel" and a.shown == 3 and a.prompts[3].control == 103, "and the next ones start there")

-- A game that shows no prompts: told once, and the commands still work.
games, cars, peds, ORDER = {}, {}, {}, {}
server.handlers["player:dropped"]({ source = 0 }, 1)
server.handlers["player:dropped"]({ source = 0 }, 2)
a = boot(1, true)
car = add(25, 0, 0, 1)
a.seat = 25
run(1000)
a.seat, car.driver = nil, nil
walk(a, 0, 3)
run(3000)
check(#a.said == 1 and a.said[1]:find("/winch,") and a.warned == 1, "without prompts, the keys and commands are told of once")
tap(a)
run(100)
check(count(a.ropes) == 1, "and its keys work all the same")
a.down = E
run(1700)
a.down = nil
run(1000)
check(count(a.ropes) == 0 and #a.said == 1, "a hold too")
a.commands.winch()
tree(a, 4)
run(600)
a.commands.winch()
run(100)
check(count(a.ropes) == 1 and a.length, "and hook it")
a.commands.winch()
run(100)
check(count(a.ropes) == 1, "and take it back")
a.commands.winchoff()
run(100)
check(count(a.ropes) == 0, "and put it away")

-- With the game's ropes and a ray to aim by --------------------------------------------------------
games, cars, peds, ORDER = {}, {}, {}, {}
server.handlers["player:dropped"]({ source = 0 }, 1)
server.handlers["player:dropped"]({ source = 0 }, 2)
a, b = boot(1), boot(2)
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
a.seat, mine.driver = nil, nil
walk(a, 0, 3)
a.commands.winch()
walk(a, 0, 6)
run(500)
check(only(a).from.offset.y == 2.5 and only(a).from.offset.z < 0.2, "it starts on the bumper, not where the wheels say")
check(only(a).to.bone == 22798 and only(a).kind == "wire", "the rope in the hand is the game's")
walk(a, 0, 12)
run(500)
check(a.made == 1 and only(a).length >= only(a).span(), "it pays out as the player walks")
a.commands.winchrope(nil, { kind = "thin", mm = 5 })
run(100)
check(only(a).kind == "thin" and only(a).thickness == 0.005, "its look can be changed while testing")
a.commands.winchrope(nil, { kind = "wire" })
run(100)
check(a.says() == "hold Cancel" and a.aim.on and not a.aim.dot, "nothing at the middle of the screen, nothing to hook to")
a.commands.winch()
check(a.said[#a.said] == "Nothing in reach there.", "and pressing says so")
a.look = { pos = { x = 0, y = 17, z = 1 }, car = 31 }
run(100)
check(a.says() == "hold Cancel", "too far off is no good either")
a.look = { pos = { x = 0, y = 2, z = 0 }, car = 30 }
walk(a, 0, 3)
a.commands.winch()
check(a.said[#a.said]:find("own car"), "nor its own car")
walk(a, 0, 12)
a.look = { pos = { x = 0.37, y = 13.1, z = 0.42 }, car = 31 }
run(100)
check(a.says() == "Hook, hold Cancel" and a.aim.dot, "a spot on their car is marked")
a.commands.winch()
a.look = nil
run(1000)
local at = only(a).to.offset
check(only(a).to.entity == 31 and math.abs(at.x - 0.37) < 1e-6 and math.abs(at.y + 1.9) < 1e-6 and math.abs(at.z - 0.42) < 1e-6,
    "hooked at the very spot")
at = only(b).to.offset
check(only(b).from.entity == 30 and math.abs(at.x - 0.37) < 1e-6 and not b.aim, "their game hangs the same rope")
local made, len = a.made, only(a).length
a.down = E
for _ = 1, 100 do
    run(STEP)
    assert(only(a).length >= only(a).span() - 0.15, "the game's rope never pulls")
end
check(a.made == made and only(a).length < len - 1, "reeled in, the same rope gets shorter")
a.down = nil
a.commands.winch()
run(500)
check(only(a).to.bone and not only(b), "unhooked, the rope runs to the hand again, and theirs goes")
a.commands.winchoff()
run(500)
check(not only(a) and not only(b), "put away, both are gone")

a.look = nil
walk(a, 0, mine.pos.y + 3)
a.commands.winch()
walk(a, 3, mine.pos.y + 8)
a.look = { pos = { x = 3, y = mine.pos.y + 9, z = 1.3 }, car = 0 }
run(100)
a.commands.winch()
run(1000)
check(only(a).to.z == 1.3 and only(b).to.z == 1.3, "hooked to a tree where they looked")
a.commands.winch()
run(500)

-- A car facing east is pulled by its front, not by whichever part is to the north.
mine.east = true
walk(a, mine.pos.x + 3, mine.pos.y)
a.commands.winch()
walk(a, mine.pos.x + 12, mine.pos.y)
a.look = { pos = { x = a.ped.x, y = a.ped.y + 1, z = 1 }, car = 0 }
run(100)
a.commands.winch()
run(600)
a.down = E
run(2000)
a.down = nil
check(a.pushedAt.x > 2 and math.abs(a.pushedAt.y) < 0.2, "a car facing east is pulled by its front")
cars[30] = nil
run(1000)
check(not only(a) and not only(b), "no rope hangs on a car that is gone")
TESTING = false
games, cars, peds, ORDER = {}, {}, {}, {}
a = boot(1)
check(a.commands.winch and not a.commands.winchpower and not a.commands.winchrope, "and then has no commands for tuning")

print("all passed")
