-- What owners may want to change. Both sides read it.
CONFIG = {
    ropeKind = "wire",     -- "wire", "rope" or "thin"
    ropeThickness = 0.016, -- metres; nil for the kind's own
    longest = 40,          -- metres of rope
    shortest = 1.5,
    reelIn = 0.8,          -- metres a second
    reelOut = 1.5,

    -- The strongest pull, as the speed it adds each second to the winch's own
    -- car (m/s2): a heavier car has a stronger winch. About 10 holds that car's
    -- weight on a vertical rope.
    strongest = 14,
    stiffness = 40,        -- for each metre the rope is stretched
    damping = 8,           -- for each m/s the ends move apart
    rebound = 1.0,         -- m/s faster than the motor at which it stops pulling
    snap = 3.0,            -- the rope snaps when stretched this far ...
    snapAfter = 1000,      -- ... for this long, ms
    snapOthers = 8.0,      -- the same with another player's car on the hook,
    snapOthersAfter = 3000, -- which answers the pull a moment late

    winchReach = 1.0,      -- how near a car's bumper the hook can be taken, metres
    aimReach = 3.5,        -- how far from the player the hook can be put where they look
    unhookReach = 3.0,     -- how near someone else's hook it can be let go

    -- For tuning, not for a public server: logs the pull once a second, and
    -- /winchpower changes a player's own pull until they leave.
    testing = false,
}
