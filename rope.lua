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

-- Where a car's winches are, in the car's frame. `size` is { front, rear, z }:
-- where its ends are, and how high its winches sit.
function Rope.points(size)
    return {
        { name = "front", x = 0, y = size.front, z = size.z },
        { name = "rear", x = 0, y = size.rear, z = size.z },
    }
end
