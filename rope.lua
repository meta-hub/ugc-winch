-- The rope's sums, with no game in them.
Rope = {}

-- How hard the rope pulls its ends together, m/s2. `stretch` is how far apart
-- they are beyond the rope's length, `apart` how fast they part, m/s, smoothed,
-- and `now` the same as just seen. A rope never pushes, and one whose ends
-- already come together faster than the motor reels lets up, so a caught car
-- isn't flung back.
function Rope.pull(stretch, apart, now, strongest)
    if stretch <= 0 then
        return 0
    end
    local ease = math.max(0, math.min(1, 1 + (math.min(apart, now) + CONFIG.reelIn) / CONFIG.rebound))
    return ease * math.max(0, math.min(strongest, CONFIG.stiffness * stretch + CONFIG.damping * apart))
end

-- The part of the pull that moves an end of mass `mine`, against one of mass
-- `other` (nil for a tree, which never moves): the lighter moves more.
function Rope.share(mine, other)
    if not other then
        return 1
    end
    return other / (mine + other)
end

-- The rope's length after `dt` seconds of the motor: 1 in, -1 out, 0 off.
-- Reeling in waits while the rope is stretched as far as pulls its strongest.
function Rope.reel(length, motor, dt, distance, strongest)
    if motor > 0 and (distance - length) * CONFIG.stiffness < strongest * 1.1 then
        length = length - CONFIG.reelIn * dt
    elseif motor < 0 then
        length = length + CONFIG.reelOut * dt
    end
    return math.max(CONFIG.shortest, math.min(CONFIG.longest, length))
end

-- How far the middle of a slack rope hangs below its ends' line, metres.
function Rope.sag(length, distance)
    if length <= distance then
        return 0
    end
    return math.min(math.sqrt(0.375 * distance * (length - distance)), length / 2)
end

-- Where the hook goes on a car, in the car's frame. `size` is { side, front,
-- rear, z }: how far out its wheels are, where its ends are, how high to hook.
function Rope.points(size)
    local x, z = size.side, size.z
    return {
        { name = "front", x = 0, y = size.front, z = z, winch = true },
        { name = "rear", x = 0, y = size.rear, z = z, winch = true },
        { name = "front left", x = -x * 0.8, y = size.front, z = z },
        { name = "front right", x = x * 0.8, y = size.front, z = z },
        { name = "rear left", x = -x * 0.8, y = size.rear, z = z },
        { name = "rear right", x = x * 0.8, y = size.rear, z = z },
        { name = "left side", x = -x, y = (size.front + size.rear) / 2, z = z },
        { name = "right side", x = x, y = (size.front + size.rear) / 2, z = z },
    }
end
