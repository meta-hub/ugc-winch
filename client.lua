-- The half of Winch in the player's game: taking the hook, hooking it, the
-- motor, the pull, the game's own rope to see, and the game's own prompts for
-- the keys.
--
-- The pull is ours, not the game's: its rope is kept just long enough to reach,
-- so it only looks. Every game works out the pull of every
-- winch from where it sees both ends, and pushes only the cars it runs: the
-- one its player drives, or an empty one they were last to drive. Core shares
-- those cars' movement as always, so both cars move for everyone.

local DRIVER = -1
local IMPULSE = 1         -- APPLY_FORCE_TO_ENTITY: a change of speed, not a force over time
local SCAN_EVERY = 500    -- ms between looks for the cars of winches
local OFFER_EVERY = 100   -- ms between looks at whether the player is at a bumper
local TELL_EVERY = 5000   -- ms between telling everyone where the cars are now
local LENGTH_EVERY = 100  -- ms between lengths sent while the motor runs
local LOST = 10000        -- ms our own car can't be found before the winch goes
local SAME = 4            -- metres an empty car may be from where it was said to be
local MOST_DT = 0.1       -- seconds: a longer frame pulls no harder than this
local JUMP = 30           -- m/s: ends parting faster were moved, not pulled
local DRAWN = 100         -- metres from the player a rope is drawn
local OVERHANG = 0.8      -- metres from an axle to the bumper, where no bone says
local BUMPER_UP = 0.15    -- metres from the wheels' middles up to the hook
local ORDINARY = 1800     -- kg, when a car's mass can't be read
local HAND = 22798        -- the right hand's bone
local PALM = { x = 0.08, y = 0.0, z = 0.0 } -- from its wrist, in the bone's frame
local SPARE = 0.05        -- metres the game's rope is longer than the way it spans
local RAY = 275           -- what the aim stops at: the map 1, vehicles 2, objects 16, foliage 256

local me                  -- our player id, from the server
local winches = {}        -- owner -> winch as the server says it, with `live` (ours, below)
local motor = 0           -- 1 in, -1 out, 0 off
local typed               -- the way a command told the motor to run, or nil
local ours, theirs = {}, {} -- empty cars we, or someone else, last drove: handle -> true
local power = CONFIG.strongest
local ropes = {}          -- owner -> { id, key, length }: the game's ropes, ours to show
local CARS = 2            -- the same for vehicles only
local look = { kind = CONFIG.ropeKind, thickness = CONFIG.ropeThickness, longest = 200 }
local offered             -- { car, point }: the winch the player stands at, of a car nobody drives

-- live = { car, hookCar: handles; dist, speed: of the ends; pulling; ... }

local function ped()
    return PLAYER.PlayerPedId()
end

local function v3(x, y, z)
    return { x = x, y = y, z = z }
end

local function apart(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function there(e)
    if e == nil or e == 0 then
        return false
    end
    -- Asking about one the game has taken away is an error, not a no.
    local ok, yes = pcall(ENTITY.DoesEntityExist, e)
    return ok and yes == true
end

local function where(e)
    return ENTITY.GetEntityCoords(e, true)
end

local function onCar(car, at)
    return ENTITY.GetOffsetFromEntityInWorldCoords(car, v3(at.x, at.y, at.z))
end

local function hand(p)
    return PED.GetPedBoneCoords(p, HAND, v3(PALM.x, PALM.y, PALM.z))
end

-- Takes away the game's ropes not in `shown`.
local function clear(shown)
    for owner, rope in pairs(ropes) do
        if not shown[owner] then
            ropes[owner] = nil
            Ropes.delete(rope.id)
        end
    end
end

-- The page ------------------------------------------------------------------------------

local opened = false

local function send(kind, data)
    if not opened then
        opened = true
        UI.open("ui/winch.html")
    end
    data.type = kind
    UI.send(data)
end

local function say(text)
    send("said", { text = text })
    Log.info("winch: " .. text)
end

-- Cars ----------------------------------------------------------------------------------

local function modelHex(car)
    return ("0x%016X"):format(ENTITY.GetEntityModel(car))
end

local function iDrive(car)
    return VEHICLE.GetPedInVehicleSeat(car, DRIVER) == ped()
end

local function driverOf(car)
    if iDrive(car) then
        return me or 0
    end
    return Vehicles.driver(car) or 0
end

local function refOf(car)
    local p = where(car)
    return { driver = driverOf(car), model = modelHex(car), pos = v3(p.x, p.y, p.z) }
end

local function nearby()
    local ok, list = pcall(Vehicles.nearby)
    local out = {}
    for _, car in ipairs(ok and list or {}) do
        if there(car) then
            out[#out + 1] = car
        end
    end
    return out
end

-- The car here that `ref` speaks of. `was` is what it was found as before.
local function find(ref, was, cars)
    if there(was) and modelHex(was) == ref.model then
        return was
    end
    local best, bestD
    for _, car in ipairs(cars) do
        if modelHex(car) == ref.model then
            local driver, d = driverOf(car), apart(where(car), ref.pos)
            if ref.driver ~= 0 and driver == ref.driver then
                return car
            elseif d < SAME and (not bestD or d < bestD) then
                best, bestD = car, d
            end
        end
    end
    return best
end

-- Whether this game runs `car`, so that pushing it moves it for everyone. An
-- empty car stays with the game of its last driver; one nobody was seen to
-- drive is taken as the winch owner's.
local function runs(car, owner)
    if iDrive(car) then
        return true
    end
    if Vehicles.driver(car) then
        return false
    end
    -- The client knows. Going by who drove it last, a car that had been handed
    -- on, or made anew here, was pushed by nobody.
    if Vehicles.runs then
        return Vehicles.runs(car)
    end
    return ours[car] == true or (owner == me and not theirs[car])
end

local function noteDrivers(cars)
    local keep = {}
    for _, car in ipairs(cars) do
        keep[car] = true
        if iDrive(car) then
            ours[car], theirs[car] = true, nil
        elseif Vehicles.driver(car) then
            ours[car], theirs[car] = nil, true
        end
    end
    for _, set in ipairs({ ours, theirs }) do
        for car in pairs(set) do
            if not keep[car] and not there(car) then
                set[car] = nil
            end
        end
    end
end

local function massOf(car)
    local ok, m = pcall(ENTITY.N_0xA558E927B96DD88C, car) -- _GET_ENTITY_MASS
    return ok and type(m) == "number" and m > 50 and m < 1e6 and m or ORDINARY
end

-- Where a bone is in the car's frame, or nil if the car has none of that name.
local function bone(car, name)
    local hash = Hash.joaat(name)
    local i = ENTITY.GetEntityBoneIndexByName(car, hash >= 0x80000000 and hash - 0x100000000 or hash)
    if type(i) == "number" and i >= 0 then
        local at = ENTITY.GetWorldPositionOfEntityBone(car, i)
        local p = ENTITY.GetOffsetFromEntityGivenWorldCoords(car, v3(at.x, at.y, at.z))
        if math.abs(p.x) < 5 and math.abs(p.y) < 15 and math.abs(p.z) < 5 then
            return p
        end
    end
end

-- A model's points, worked out once from its wheels: the box of a model takes
-- a 64-bit key, which the client's GET_MODEL_DIMENSIONS doesn't yet.
local points = {}         -- model -> Rope.points

local function pointsOf(car)
    local model = ENTITY.GetEntityModel(car)
    if points[model] then
        return points[model]
    end
    local size = { front = 2.2, rear = -2.2, z = 0.0 } -- an ordinary car
    local ok, why = pcall(function()
        local front = bone(car, "wheel_lf") or bone(car, "wheel_rf")
        local rear = bone(car, "wheel_lr") or bone(car, "wheel_rr")
        if front and rear and front.y - rear.y > 0.5 then
            size.z = (front.z + rear.z) / 2 + BUMPER_UP
            local nose, tail = bone(car, "bumper_f"), bone(car, "bumper_r")
            size.front = math.max(front.y + OVERHANG, nose and nose.y or -99)
            size.rear = math.min(rear.y - OVERHANG, tail and tail.y or 99)
        end
    end)
    if not ok then
        Log.warn("winch: a car's bones can't be read: " .. tostring(why))
    end
    points[model] = Rope.points(size)
    if CONFIG.testing then
        Log.info(("winch: %s: front %.2f, rear %.2f, height %.2f"):format(modelHex(car), size.front, size.rear, size.z))
    end
    return points[model]
end

-- Whether a model stands on two wheels: a bike's are on the left ones' bones and
-- it has no right ones; a quad has all four. By its bones, so that add-on bikes
-- count too.
local bikes = {}          -- model -> true or false

local function twoWheeled(car)
    local model = ENTITY.GetEntityModel(car)
    if bikes[model] == nil then
        bikes[model] = (bone(car, "wheel_lf") or bone(car, "wheel_lr")) ~= nil
            and not bone(car, "wheel_rf") and not bone(car, "wheel_rr")
    end
    return bikes[model]
end

-- Where the winch sits on `car`: on its bodywork, which `point`, worked out from
-- the wheels, may miss. Rays from ahead of the car (or behind) back at it, at a
-- few heights; the one that meets it first is at the bumper.
local function bumper(car, point)
    local ahead, best = point.y > 0 and 1 or -1, nil
    local ok, why = pcall(function()
        for step = -1, 6 do
            local z = point.z + step * 0.1
            local ray = SHAPETEST.StartExpensiveSynchronousShapeTestLosProbe(
                onCar(car, v3(0, point.y + ahead * 1.5, z)), onCar(car, v3(0, 0, z)), CARS, ped(), 7)
            local _, hit, pos, _, entity = SHAPETEST.GetShapeTestResult(ray, false)
            if hit and entity == car then
                local at = ENTITY.GetOffsetFromEntityGivenWorldCoords(car, pos)
                if not best or at.y * ahead > best.y * ahead + 0.01 then
                    best = { name = point.name, x = at.x, y = at.y, z = at.z }
                end
            end
        end
    end)
    if not best then
        Log.debug("winch: no bumper found on the car, its winch is where the wheels say: " .. tostring(ok and "no ray met it" or why))
        return point
    end
    Log.debug(("winch: bumper at %.2f, %.2f, the wheels said %.2f, %.2f"):format(best.y, best.z, point.y, point.z))
    return best
end

-- Along the ground, so a high bumper is no further off than a low one.
local function beside(a, b)
    return math.abs(a.z - b.z) < 2 and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) or math.huge
end

-- The real bumper at a point, looked for again every 2 s: a car changes shape.
local bumpers = {}        -- car -> point's name -> { at, since }

local function bumperOf(car, point)
    local now = Timer.now()
    for c in pairs(bumpers) do
        if not there(c) then
            bumpers[c] = nil
        end
    end
    bumpers[car] = bumpers[car] or {}
    local known = bumpers[car][point.name]
    if not known or now - known.since >= 2000 then
        known = { at = bumper(car, point), since = now }
        bumpers[car][point.name] = known
    end
    return known.at
end

-- The nearest of the cars' bumpers within `reach` of `from`, or nil. The wheels
-- say which are worth a look; they can be 1 m off the real one.
local function nearestBumper(cars, from, reach, wanted)
    local best
    for _, car in ipairs(cars) do
        if there(car) and apart(where(car), from) < reach + 12 and wanted(car) then
            for _, p in ipairs(pointsOf(car)) do
                if beside(onCar(car, p), from) < reach + 1.5 then
                    local at = bumperOf(car, p)
                    local d = beside(onCar(car, at), from)
                    if d < reach and (not best or d < best.d) then
                        best = { car = car, point = at, d = d }
                    end
                end
            end
        end
    end
    return best
end

-- The winch -------------------------------------------------------------------------------

local function mine()
    return me and winches[me]
end

-- Both ends of a winch in the world, or nil while either can't be found.
local function ends(owner, w)
    local live = w.live
    if not there(live.car) then
        return nil
    end
    local a, b = onCar(live.car, w.at), nil
    if w.hook.kind == "world" then
        b = w.hook.pos
    elseif w.hook.kind == "car" then
        b = there(live.hookCar) and onCar(live.hookCar, w.hook.at) or nil
    elseif owner == me then
        b = hand(ped())
    end
    return a, b
end

local function tell(w)
    local hook = { kind = w.hook.kind, pos = w.hook.pos, at = w.hook.at }
    w.car = there(w.live.car) and refOf(w.live.car) or w.car
    if w.hook.kind == "car" then
        w.hook.car = there(w.live.hookCar) and refOf(w.live.hookCar) or w.hook.car
        hook.car = w.hook.car
    end
    w.live.told = Timer.now()
    Net.toServer("winch:set", { car = w.car, at = w.at, hook = hook, length = w.length })
end

-- What this game last saw of a winch's pull, for the server's log: whoever
-- runs the car on the hook has the half of it the owner can't see.
local function report(owner, w)
    local s = w.live.last
    if s then
        Net.toServer("winch:report", owner, s.apart, w.length, s.speed, s.pull, s.pushed)
        Log.info(("winch: before it snapped: ends %.1f m apart, rope %.1f m, parting %.1f m/s, pull %.1f, pushed here: %s"):format(
            s.apart, w.length, s.speed, s.pull, s.pushed))
    end
end

local function off(owner, why)
    if why == "snapped" then
        report(owner, winches[owner])
    end
    if owner == me then
        motor, typed = 0, nil
    end
    winches[owner] = nil
    Log.info("winch: off, " .. (why or "unhooked"))
    Net.toServer("winch:off", owner, why or "off")
end

local function seatedIn()
    local p = ped()
    if PED.IsPedInAnyVehicle(p, false, false, false) then
        return PED.GetVehiclePedIsUsing(p, false)
    end
end

-- The winch nearest to where the player stands, of the cars `wanted`. Bikes have none.
local function winchHere(cars, wanted)
    return nearestBumper(cars, where(ped()), CONFIG.winchReach, function(c)
        return not Vehicles.driver(c) and not twoWheeled(c) and wanted(c)
    end)
end

-- Only on foot, beside the winch.
local function takeHook()
    if seatedIn() then
        return say("Get out to take the winch hook.")
    end
    local near = winchHere(nearby(), function() return true end)
    if not near then
        return say("Stand at the front or rear of your car to take its winch hook.")
    end
    local car, point = near.car, near.point
    local w = {
        car = refOf(car), at = v3(point.x, point.y, point.z), hook = { kind = "hand" },
        length = CONFIG.shortest, live = { car = car },
    }
    winches[me] = w
    motor = 0
    tell(w)
    Log.info("winch: hook taken from the " .. point.name)
end

-- What is at the middle of the screen, within reach of the player:
-- { pos, car, at }, or nil and why not. The ray starts level with the player,
-- not at the camera behind them.
local function aim(w)
    local cam, rot, me3 = CAM.GetGameplayCamCoord(), CAM.GetGameplayCamRot(2), where(ped())
    local flat = math.cos(rot.x)
    local dir = v3(-math.sin(rot.z) * flat, math.cos(rot.z) * flat, math.sin(rot.x))
    local function along(d)
        return v3(cam.x + dir.x * d, cam.y + dir.y * d, cam.z + dir.z * d)
    end
    local from = math.max(0, (me3.x - cam.x) * dir.x + (me3.y - cam.y) * dir.y + (me3.z - cam.z) * dir.z)
    local ray = SHAPETEST.StartExpensiveSynchronousShapeTestLosProbe(along(from), along(from + CONFIG.aimReach + 2), RAY, ped(), 7)
    local _, hit, pos, _, entity = SHAPETEST.GetShapeTestResult(ray, false)
    if not hit or apart(pos, me3) > CONFIG.aimReach then
        return nil, "Nothing in reach there"
    end
    if there(entity) and ENTITY.IsEntityAVehicle(entity) then
        if entity == w.live.car then
            return nil, "That is the winch's own car"
        end
        local at = ENTITY.GetOffsetFromEntityGivenWorldCoords(entity, pos)
        return { pos = pos, car = entity, at = v3(at.x, at.y, at.z) }
    end
    return { pos = v3(pos.x, pos.y, pos.z) }
end

local function hookUp(w)
    if seatedIn() then
        return say("Get out to hook the rope to something.")
    end
    local on, why = aim(w)
    if not on then
        return say(why .. ".")
    end
    if on.car then
        w.hook = { kind = "car", car = refOf(on.car), at = on.at }
        w.live.hookCar = on.car
    else
        w.hook = { kind = "world", pos = on.pos }
    end
    local a, b = ends(me, w)
    w.live.dist, w.live.speed, w.live.now = nil, 0, 0
    w.length = math.max(CONFIG.shortest, math.min(CONFIG.longest, (a and b and apart(a, b) or CONFIG.longest) + 0.2))
    tell(w)
    Log.info(on.car and "winch: hooked to a car" or "winch: hooked to the world")
end

-- Whose hook the player could let go: their own, one on the car they drive,
-- or one within reach.
local function toUnhook()
    if mine() then
        return me
    end
    local seat, at = seatedIn(), where(ped())
    for owner, w in pairs(winches) do
        if w.hook.kind ~= "hand" then
            local _, b = ends(owner, w)
            if (seat and seat == w.live.hookCar and iDrive(seat))
                or (not seat and b and apart(b, at) < CONFIG.unhookReach) then
                return owner
            end
        end
    end
end

-- Our hook comes off what it is on and into the hand, to be put elsewhere.
local function takeBack(w)
    motor, typed = 0, nil
    w.hook = { kind = "hand" }
    w.live.hookCar, w.live.dist = nil, nil
    tell(w)
    Log.info("winch: unhooked, in the hand")
end

local function press()
    if not me then
        return
    end
    local w = mine()
    if w and w.hook.kind == "hand" then
        return hookUp(w)
    elseif w and not seatedIn() then
        local _, b = ends(me, w)
        if b and apart(b, where(ped())) < CONFIG.unhookReach then
            return takeBack(w)
        end
    end
    local owner = toUnhook()
    if owner then
        return off(owner)
    end
    takeHook()
end

local function stop()
    local w = mine()
    motor = 0
    if w then
        Net.toServer("winch:length", w.length)
    end
end

-- The prompts -----------------------------------------------------------------------------
-- The game's own, a word each. Nearly all on E (a controller's D-pad right): a
-- tap, and a hold where E has a second use. Letting rope out is on R (B), as
-- pulling has E.

-- The game's inputs that may be on each key: which one is depends on the player's
-- controls and on whether they are in a car. A prompt on one that isn't is
-- hidden for reason OFF, and the next is tried.
local E = { key = "winchkeye", inputs = { "INPUT_CONTEXT", "INPUT_SCRIPT_PAD_RIGHT", "INPUT_CONTEXT_SECONDARY", "INPUT_PICKUP" } }
local R = { key = "winchkeyr", inputs = { 0xC70BFBB8, "INPUT_SCRIPT_RRIGHT", "INPUT_CONTEXT_B" } } -- the first is the kayaks'
local OFF = 12
local TAP = 300           -- ms: E let go sooner was a tap, held longer a hold
local HOLD = 1500         -- ms E is held for a hold at the most, however the game fills it
local KEY = { tap = E, hold = E, pull = E, release = R }
local MADE = { tap = {}, hold = { hold = true }, pull = { whileHeld = true }, release = { whileHeld = true } }
local ORDER = { "tap", "hold", "pull", "release" }
local prompts = {}        -- one of ORDER -> { id: nil where the game makes none, text, use, input }
local prompting = true    -- false once the game wouldn't make one
local since               -- when E went down, or nil
local eaten = true        -- E has done its thing: nothing more until it is let go

-- Whether the player stands at either end of their winch's rope.
local function atRope(w)
    local a, b = ends(me, w)
    local at = where(ped())
    return a ~= nil and b ~= nil and math.min(apart(a, at), apart(b, at)) < CONFIG.unhookReach
end

-- The prompts there should be: { text, use: what it does, but for the motor's }.
local function wanted(on)
    local w, unhook = mine(), { text = "Unhook", use = press }
    if w and w.hook.kind == "hand" then
        return {
            tap = on and { text = "Hook", use = press } or nil,
            hold = { text = "Cancel", use = function() off(me) end },
        }
    elseif w then
        return {
            tap = not seatedIn() and atRope(w) and unhook or nil,
            pull = w.length > CONFIG.shortest and { text = "Pull" } or nil,
            release = w.length < CONFIG.longest and { text = "Release" } or nil,
        }
    elseif me and toUnhook() then
        return seatedIn() and { hold = unhook } or { tap = unhook }
    elseif me and offered then
        return { tap = { text = "Winch", use = press } }
    end
    return {}
end

local function hashOf(input)
    return type(input) == "string" and Hash.joaat(input) or input
end

-- The input a key's prompts have now, on foot or in a car.
local function inputOf(key)
    local at = seatedIn() and "seated" or "afoot"
    key[at] = key[at] or 1
    return key.inputs[key[at]], at
end

local function make(name, p, now)
    p.input = inputOf(KEY[name])
    p.since, p.seen = now, false
    local ok, id = pcall(Prompts.create, p.text, p.input, MADE[name])
    p.id = ok and id or nil
    if not ok then
        -- The keys work all the same.
        prompting = false
        Log.warn("winch: no prompts: " .. tostring(id))
        say("The winch's prompts can't be shown here. Its keys are E and R, or type /winch, /winchin and /winchout.")
    end
end

-- Logs whether the game shows a prompt, and moves one whose input is off to
-- the key's next.
local function watch(name, p, now)
    if not p.id or now - p.since < 100 then
        return -- new: the game looks at it next frame
    end
    local why = Prompts.hidden(p.id)
    if why ~= p.why or not p.seen then
        p.seen, p.why = true, why
        if why or CONFIG.testing then
            local input = type(p.input) == "string" and p.input or ("0x%08X"):format(p.input)
            Log.info(("winch: prompt %s on %s: %s"):format(p.text, input, why and "hidden, reason " .. why or "shown"))
        end
    end
    local key = KEY[name]
    local input, at = inputOf(key)
    if why == OFF and p.input == input and now - p.since > 200 and key[at] < #key.inputs then
        key[at] = key[at] + 1
        input = key.inputs[key[at]]
    end
    if input ~= p.input and prompting then
        Prompts.delete(p.id)
        make(name, p, now)
    end
end

-- Shows what is wanted, and no more.
local function prompt(want, now)
    for _, name in ipairs(ORDER) do
        local p, to = prompts[name], want[name]
        if p and (not to or p.text ~= to.text) then
            if p.id then
                Prompts.delete(p.id)
            end
            p, prompts[name] = nil, nil
        end
        if to and not p then
            p = { text = to.text }
            prompts[name] = p
            if prompting then
                make(name, p, now)
            end
        end
        if p then
            p.use = to.use
            watch(name, p, now)
        end
    end
end

-- Whether a key is down: the keyboard's own, or a controller's button.
local function down(key)
    return Commands.held(key.key) or PAD.IsControlPressed(0, hashOf((inputOf(key)))) == true
end
for key, input in pairs({ E = E, R = R }) do
    Commands.register { name = input.key, help = "The winch's " .. key .. " key", key = key, run = function() end }
end

-- What the player does with the prompts there are.
local function keys(now)
    local tap, hold, pull, release = prompts.tap, prompts.hold, prompts.pull, prompts.release
    local any, way = tap or hold or pull, 0
    for name in pairs(prompts) do
        PAD.SetInputExclusive(0, hashOf((inputOf(KEY[name])))) -- what else the key does waits
    end
    if not any then
        since, eaten = nil, true
    else
        if not down(E) then
            local tapped = since and not eaten and now - since <= TAP
            since, eaten = nil, false
            if tapped and tap then
                return tap.use()
            end
        elseif not eaten then
            since = since or now
            local use = tap and not hold and not pull and tap.use
                or hold and (hold.id and Prompts.used(hold.id) or now - since >= HOLD) and hold.use
            if use then
                eaten = true
                return use()
            end
            way = pull and (not tap or now - since > TAP) and 1 or 0
        end
    end
    if way == 0 and release and down(R) then
        way = -1
    end
    local w = mine()
    if w and w.hook.kind ~= "hand" and not typed then
        if way == 0 and motor ~= 0 then
            stop()
        end
        motor = way
    end
end

-- Typed, the motor runs until the command comes again.
local function run(way)
    local w = mine()
    if not w or w.hook.kind == "hand" then
        return say("Hook the winch to something first.")
    end
    if typed == way then
        typed = nil
        return stop()
    end
    typed, motor = way, way
end

Commands.register { name = "winch", help = "Take the winch's hook, hook it where you look, or unhook it", run = press }
Commands.register { name = "winchin", help = "Reel the winch in, until typed again", run = function() run(1) end }
Commands.register { name = "winchout", help = "Let rope out, until typed again", run = function() run(-1) end }
Commands.register {
    name = "winchoff",
    help = "Put your winch away",
    run = function()
        if mine() then
            off(me)
        end
    end,
}
if CONFIG.testing then
    Commands.register {
        name = "winchpower",
        help = "Test: how hard your game pulls, 1 to 60",
        params = { { name = "power", type = "number" } },
        run = function(_, args)
            power = math.max(1, math.min(60, args.power))
            say(("Pull set to %.0f."):format(power))
        end,
    }
    Commands.register {
        name = "winchrope",
        help = "Test: the look of the ropes you see: rope, wire or thin, and its thickness in mm",
        params = { { name = "kind", type = "string" }, { name = "mm", type = "number", optional = true } },
        run = function(_, args)
            local kinds = { rope = true, wire = true, thin = true }
            if not kinds[args.kind] then
                return say("The kinds are rope, wire and thin.")
            end
            look.kind = args.kind
            look.thickness = args.mm and math.max(2, math.min(200, args.mm)) / 1000 or nil
            clear({}) -- hung again with the new look
            say(("Rope: %s, %s."):format(args.kind, args.mm and args.mm .. " mm" or "its own thickness"))
        end,
    }
end

-- Each frame -------------------------------------------------------------------------------

-- The native adds the offset to the car's position as it is: it is along the
-- world's axes, whatever the car's heading and the native's flags.
local function push(car, from, to, dv)
    local d = apart(from, to)
    if d < 0.05 then
        return
    end
    local k, middle = dv / d, where(car)
    ENTITY.ApplyForceToEntity(car, IMPULSE, v3((to.x - from.x) * k, (to.y - from.y) * k, (to.z - from.z) * k),
        v3(from.x - middle.x, from.y - middle.y, from.z - middle.z), 0, false, true, true, false, true)
end

-- Pulls one winch's cars together, those this game runs.
local function pull(owner, w, a, b, dt, now)
    local live = w.live
    local d = apart(a, b)
    if live.dist and dt > 0 then
        local speed = (d - live.dist) / dt
        speed = math.abs(speed) > JUMP and 0 or speed
        live.speed, live.now = ((live.speed or 0) + speed) / 2, speed
    end
    live.dist = d
    local hooked = w.hook.kind == "car" and live.hookCar or nil
    local mass, other = massOf(live.car), hooked and massOf(hooked) or nil
    -- The rope brings the ends together with what the winch's force does to both.
    local strongest = power / Rope.share(mass, other)
    if owner == me and motor ~= 0 then
        local was = w.length
        w.length = Rope.reel(w.length, motor, dt, d, strongest)
        if (w.length <= CONFIG.shortest and motor > 0) or (w.length >= CONFIG.longest and motor < 0) then
            motor, typed = 0, nil
            live.sent = nil
        end
        if w.length ~= was and now - (live.sent or -LENGTH_EVERY) >= LENGTH_EVERY then
            live.sent = now
            Net.toServer("winch:length", w.length)
        end
    end
    local stretch = d - w.length
    local acc = Rope.pull(stretch, live.speed or 0, live.now or 0, strongest)
    live.load = acc / strongest
    if owner == me then
        -- A car another game runs answers late, and is seen where it was.
        local far = hooked ~= nil and not runs(hooked, owner)
        live.over = stretch > (far and CONFIG.snapOthers or CONFIG.snap) and (live.over or now) or nil
        if live.over and now - live.over > (far and CONFIG.snapOthersAfter or CONFIG.snapAfter) then
            off(me, "snapped")
            return say("The rope snapped.")
        end
    end
    live.last = { apart = d, speed = live.speed or 0, pull = acc, pushed = "nothing" }
    if acc <= 0 or dt <= 0 then
        return
    end
    local pushed = {}
    if runs(live.car, owner) then
        PHYSICS.ActivatePhysics(live.car)
        push(live.car, a, b, acc * dt * Rope.share(mass, other))
        pushed[1] = "winch car"
    end
    if hooked and runs(hooked, owner) then
        PHYSICS.ActivatePhysics(hooked)
        push(hooked, b, a, acc * dt * Rope.share(other, mass))
        pushed[#pushed + 1] = "hooked car"
    end
    live.last.pushed = #pushed > 0 and table.concat(pushed, " and ") or "nothing"
    if CONFIG.testing and #pushed > 0 and now - (live.logged or -1000) >= 1000 then
        live.logged = now
        Log.info(("winch: pulling %s: rope %.2f m, ends %.2f m apart, parting %.2f m/s, pull %.1f, masses %.0f and %s"):format(
            table.concat(pushed, " and "), w.length, d, live.speed or 0, acc, mass, other and ("%.0f"):format(other) or "fixed"))
    end
end

-- Shows a winch's rope as one of the game's.
local function hang(owner, w, a, b)
    local live, hook, to = w.live, w.hook, nil
    if hook.kind == "world" then
        to = v3(hook.pos.x, hook.pos.y, hook.pos.z)
    elseif hook.kind == "car" then
        to = { entity = live.hookCar, offset = v3(hook.at.x, hook.at.y, hook.at.z) }
    else
        to = { entity = ped(), bone = HAND, offset = v3(PALM.x, PALM.y, PALM.z) }
    end
    local key = ("%s %s %s %.3f %.3f %.3f"):format(hook.kind, live.car, to.entity or 0,
        (to.offset or to).x or 0, (to.offset or to).y or 0, (to.offset or to).z or 0)
    -- Never shorter than the way between its ends, so that it pulls nothing. In
    -- the hand it pays out by itself.
    local length = math.max(apart(a, b), hook.kind == "hand" and 0 or w.length) + SPARE
    length = math.min(length + (hook.kind == "hand" and 0.4 or 0), 200)
    local rope = ropes[owner]
    if rope and rope.key ~= key then
        Ropes.delete(rope.id)
        rope, ropes[owner] = nil, nil
    end
    if not rope then
        local ok, id = pcall(Ropes.create, { entity = live.car, offset = v3(w.at.x, w.at.y, w.at.z) }, to, length, look)
        if not ok then
            Log.warn("winch: the game made no rope: " .. tostring(id))
            return
        end
        ropes[owner] = { id = id, key = key, length = length }
    elseif math.abs(rope.length - length) > 0.01 then
        Ropes.setLength(rope.id, length)
        rope.length = length
    end
end

-- The mark at the middle of the screen while the hook is in hand: `on` is what
-- is there to hook to.
local aiming = false

local function mark(on)
    local w = mine()
    local hand = w ~= nil and w.hook.kind == "hand" and not seatedIn()
    if hand or aiming then
        local seen, x, y
        if on then
            seen, x, y = GRAPHICS.GetScreenCoordFromWorldCoord(on.pos)
        end
        send("aim", { on = hand, dot = seen and { x, y } or false })
    end
    aiming = hand
end

local scanned, last = -SCAN_EVERY, nil

local around, looked = {}, -1000 -- the cars of the last scan

local function tick(now)
    local dt = math.min(MOST_DT, (now - (last or now)) / 1000)
    last = now
    keys(now)
    if now - scanned >= SCAN_EVERY then
        scanned = now
        local cars = nearby()
        around = cars
        noteDrivers(cars)
        for _, w in pairs(winches) do
            w.live.car = find(w.car, w.live.car, cars)
            if w.hook.kind == "car" then
                w.live.hookCar = find(w.hook.car, w.live.hookCar, cars)
            end
        end
    end
    if now - looked >= OFFER_EVERY then
        looked = now
        offered = there(ped()) and not seatedIn() and winchHere(around, function() return true end) or nil
    end
    if not there(ped()) then
        prompt({}, now)
        return clear({})
    end
    local at, shown = where(ped()), {}
    local list = {}
    for owner, w in pairs(winches) do
        list[#list + 1] = { owner, w }
    end
    for _, it in ipairs(list) do
        local owner, w = it[1], it[2]
        local a, b = ends(owner, w)
        if owner == me then
            if a then
                w.live.found = now
                if now - (w.live.told or 0) >= TELL_EVERY then
                    tell(w)
                end
            elseif now - (w.live.found or now) > LOST then
                off(me)
                say("The winch's car is gone.")
            end
            w.live.found = w.live.found or now
        end
        if a and b then
            if w.hook.kind ~= "hand" then
                pull(owner, w, a, b, dt, now)
            elseif apart(a, b) > CONFIG.longest then
                off(me)
                say("The rope is too short: the hook slipped from your hand.")
            end
            if winches[owner] == w and apart(a, at) < DRAWN then
                shown[owner] = true
                hang(owner, w, a, b)
            end
        else
            w.live.dist = nil
        end
    end
    clear(shown)
    local w = mine()
    local on = w and w.hook.kind == "hand" and not seatedIn() and aim(w) or nil
    mark(on)
    prompt(wanted(on), now)
end

-- From the server ----------------------------------------------------------------------------

local function learn(owner, w)
    local known = winches[owner]
    if owner == me and known then
        return -- ours is newer than what comes back
    end
    w.live = known and known.live or {}
    if known and known.hook.kind ~= w.hook.kind then
        w.live.hookCar, w.live.dist = nil, nil
    end
    winches[owner] = w
end

Events.on("winch:all", function(_, id, list)
    me = id
    for _, it in pairs(list) do
        if it.owner ~= me then
            learn(it.owner, it.winch)
        end
    end
end)

Events.on("winch:set", function(_, owner, w)
    if owner ~= me then
        learn(owner, w)
    end
end)

Events.on("winch:length", function(_, owner, length)
    if owner ~= me and winches[owner] then
        winches[owner].length = length
    end
end)

Events.on("winch:gone", function(_, owner, why)
    if owner == me and winches[me] and why == "freed" then
        motor, typed = 0, nil
        say("Someone let your hook go.")
        winches[me] = nil
    elseif owner ~= me then
        if why == "snapped" and winches[owner] then
            report(owner, winches[owner])
        end
        winches[owner] = nil
    end
end)

Events.on("resource:stopping", function()
    UI.close()
end)

Thread.spawn(function()
    Net.toServer("winch:hello")
    while true do
        local ok, err = pcall(tick, Timer.now())
        if not ok then
            Log.warn("winch: " .. tostring(err))
            Thread.sleep(1000)
        end
        -- Cars are looked at now and then even with no winch about, to know
        -- who drove what last.
        Thread.sleep((next(winches) or next(prompts) or aiming) and 0 or SCAN_EVERY)
    end
end)
