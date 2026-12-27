-- The server half against a fake host: lua tests/server.lua .   (any Lua 5.4)
local dir = arg[1]
local function check(c, m) if not c then error("FAIL: " .. m, 2) end print("ok  " .. m) end
local handlers, sent, at = {}, {}, { [1] = { x = 0, y = 0, z = 0 }, [2] = { x = 50, y = 0, z = 0 }, [3] = { x = 500, y = 0, z = 0 } }
local env = setmetatable({
    Net = { expose = function() end, toClient = function(p, n, ...) sent[#sent + 1] = { p, n, ... } end,
        broadcast = function(n, ...) sent[#sent + 1] = { "all", n, ... } end },
    Events = { on = function(n, f) handlers[n] = f end },
    Players = { position = function(p) return at[p] end },
    Log = { warn = function() end, info = function() end },
}, { __index = _G })
for _, f in ipairs({ "config", "rope", "server" }) do assert(loadfile(dir .. "/" .. f .. ".lua", "t", env))() end
local function fire(n, p, ...) sent = {}; handlers[n]({ source = p }, ...); return sent[1], #sent end

local ref = { driver = 1, model = "0x0123456789ABCDEF", pos = { x = 1, y = 2, z = 3 } }
local function winch(hook, length) return { car = ref, at = { x = 0, y = 2, z = 0 }, hook = hook, length = length or 10 } end
local m = fire("winch:set", 1, winch({ kind = "hand" }))
check(m[1] == "all" and m[3] == 1 and m[4].hook.kind == "hand", "taking the hook reaches everyone")
m = fire("winch:set", 1, winch({ kind = "car", car = ref, at = { x = 0, y = -2, z = 0 } }, 900))
check(m[4].length == 40 and m[4].hook.car.model == ref.model, "hooked to a car, the length held to the longest")
for name, bad in pairs({
    ["a made-up hook"] = winch({ kind = "moon" }),
    ["no place"] = winch({ kind = "world" }),
    ["not a number"] = winch({ kind = "world", pos = { x = 0 / 0, y = 0, z = 0 } }),
    ["a point far off the car"] = winch({ kind = "car", car = ref, at = { x = 0, y = 999, z = 0 } }),
    ["no car"] = { at = { x = 0, y = 0, z = 0 }, hook = { kind = "hand" }, length = 5 },
}) do check(fire("winch:set", 1, bad) == nil, "refused: " .. name) end
m = fire("winch:length", 1, 7.5)
check(m[2] == "winch:length" and m[4] == 7.5, "the length goes to everyone")
check(fire("winch:length", 2, 7.5) == nil, "no winch, no length")
m = fire("winch:hello", 2)
check(m[1] == 2 and m[3] == 2 and #m[4] == 1 and m[4][1].winch.length == 7.5, "who joins later is told, and their id")
check(fire("winch:off", 3, 1) == nil, "someone far off can't let it go")
m = fire("winch:off", 2, 1)
check(m[2] == "winch:gone" and m[4] == "freed", "someone near can")
fire("winch:set", 1, winch({ kind = "hand" }))
m = fire("player:dropped", 0, 1)
check(m and m[2] == "winch:gone", "gone when its owner leaves")
