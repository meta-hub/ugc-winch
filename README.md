# Winch

A mod for gta6-ugc-mp servers: every car has a winch at its front and rear.
Hook it to a tree or to another car, and reel the rope in or out.

| Key | Does |
| --- | --- |
| B, at the front or rear of a car, or driving it (front) | Takes the hook in your hand |
| B, with the hook | Hooks it exactly where you look: a spot on a car, a tree, a rock. A dot in the middle of the screen says it is in reach (3.5 m) |
| Page Up | Reels in while held |
| Page Down | Lets rope out while held |
| B twice | Unhooks. Also for someone else's hook: on the car you drive, or beside you |

Holding needs a client with `Commands.held` (gta6-ugc-mp N321). On an older one,
and for `/winchin` and `/winchout` typed, press or type once to start and again
to stop.

`/winchoff` puts your winch away. A player has one winch at a time. The rope
is at most 40 m; stretched too far for a second, it snaps. A heavier car has a
stronger winch, and between two cars the lighter one moves first.

`config.lua` has the keys, the rope and the strength. With `testing = true` the
pull is logged once a second and `/winchpower 1-60` changes how hard your own
game pulls, and `/winchrope wire 16` the kind (wire, rope, thin) and
thickness in mm of the ropes you see; turn it off on a public server.

**How it works.** The mod works out the pull and pushes the cars itself. Each
player's game pushes only the cars it runs, so both cars move for everyone
through the normal sync.

The rope you see is the game's own. It is kept just long enough to reach, so
it hangs and swings but doesn't pull. Each player's game hangs its own.

**Older clients.** Aiming and the game's rope need a client with `Ropes` and a
callable `GetShapeTestResult` (gta6-ugc-mp N322). Without them the hook goes on
the nearest corner, end or side of a car, or wherever you stand, and a page
over the game draws the rope.

**Not there yet.**

- Another player's hook shows a rope only once it is hooked, not while they
  carry it.
- A hook on a loose object stays where it was put when the object moves.
- Cars have no bone for a winch, so the rope starts on the bodywork, at the
  middle of the bumper. There is no winch to see on the car.

`lua tests/server.lua .` and `lua tests/client.lua .` test both halves against
a fake game (any Lua 5.4).
