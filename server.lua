-- The half of Winch that keeps who has what hooked to what, one winch to a
-- player, and tells everyone. The pulling is done by the players' games, each
-- on the cars it runs (client.lua).
--
-- A winch: { car = ref, at = offset, hook = hook, length = metres }
--   ref     { driver = player id or 0, model = "0x<16 hex>", pos = { x, y, z } }:
--           how other games find the same car
--   offset  { x, y, z } in the car's frame
--   hook    { kind = "hand" } | { kind = "world", pos } | { kind = "car", car = ref, at = offset }

local FARTHEST = 20       -- metres from a car's middle a point on it can be
local NEAR = 100          -- metres from the winch's owner to let their hook go
local winches = {}        -- player id -> winch

local function vec(v, most)
    if type(v) ~= "table" then
        return nil
    end
    local out = {}
    for _, a in ipairs({ "x", "y", "z" }) do
        local n = v[a]
        if type(n) ~= "number" or n ~= n or math.abs(n) > most then
            return nil
        end
        out[a] = n
    end
    return out
end

local function refOf(r)
    if type(r) ~= "table" or math.type(r.driver) ~= "integer" or r.driver < 0
        or type(r.model) ~= "string" or not r.model:match("^0x%x+$") or #r.model ~= 18 then
        return nil
    end
    local pos = vec(r.pos, 1e5)
    return pos and { driver = r.driver, model = r.model, pos = pos }
end

local function hookOf(h)
    if type(h) ~= "table" then
        return nil
    elseif h.kind == "hand" then
        return { kind = "hand" }
    elseif h.kind == "world" then
        local pos = vec(h.pos, 1e5)
        return pos and { kind = "world", pos = pos }
    elseif h.kind == "car" then
        local car, at = refOf(h.car), vec(h.at, FARTHEST)
        return car and at and { kind = "car", car = car, at = at }
    end
end

local function lengthOf(n)
    if type(n) == "number" and n == n then
        return math.max(CONFIG.shortest, math.min(CONFIG.longest, n))
    end
end

local function drop(owner, why)
    if winches[owner] then
        winches[owner] = nil
        Net.broadcast("winch:gone", owner, why)
    end
end

Net.expose("winch:hello", { args = {}, rate = "2/s" })
Events.on("winch:hello", function(ctx)
    local list = {}
    for owner, w in pairs(winches) do
        list[#list + 1] = { owner = owner, winch = w }
    end
    Net.toClient(ctx.source, "winch:all", ctx.source, list)
end)

Net.expose("winch:set", { args = { "table" }, rate = "10/s" })
Events.on("winch:set", function(ctx, w)
    local car, at, hook, length = refOf(w.car), vec(w.at, FARTHEST), hookOf(w.hook), lengthOf(w.length)
    if not (car and at and hook and length) then
        return Log.warn(("winch: player %d sent a winch that isn't one"):format(ctx.source))
    end
    winches[ctx.source] = { car = car, at = at, hook = hook, length = length }
    Net.broadcast("winch:set", ctx.source, winches[ctx.source])
end)

Net.expose("winch:length", { args = { "number" }, rate = "20/s" })
Events.on("winch:length", function(ctx, n)
    local w, length = winches[ctx.source], lengthOf(n)
    if w and length then
        w.length = length
        Net.broadcast("winch:length", ctx.source, length)
    end
end)

-- What a game saw of a winch that snapped, for whoever reads the server's log.
local PUSHED = { ["nothing"] = true, ["winch car"] = true, ["hooked car"] = true, ["winch car and hooked car"] = true }

Net.expose("winch:report", { args = { "integer", "number", "number", "number", "number", "string" }, rate = "2/s" })
Events.on("winch:report", function(ctx, owner, apart, length, speed, pull, pushed)
    if PUSHED[pushed] then
        Log.info(("winch: player %d's snapped; player %d's game saw the ends %.1f m apart on %.1f m of rope, parting at %.1f m/s, pull %.1f, and pushed %s"):format(
            owner, ctx.source, apart, length, speed, pull, pushed))
    end
end)

-- An owner puts their own away, or anyone near lets someone's hook go: the
-- one being towed may want out.
Net.expose("winch:off", { args = { "integer", "string?" }, rate = "5/s" })
Events.on("winch:off", function(ctx, owner, why)
    if owner == ctx.source then
        return drop(owner, why == "snapped" and "snapped" or "off")
    end
    local a, b = Players.position(ctx.source), Players.position(owner)
    if a and b and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 < NEAR * NEAR then
        drop(owner, "freed")
    end
end)

Events.on("player:dropped", function(_, player)
    drop(player, "left")
end)
