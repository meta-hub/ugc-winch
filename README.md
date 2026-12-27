# Winch

A mod for gta6-ugc-mp servers: every car has a winch at its front and rear.
Hook it to a tree or to another car, and reel the rope in or out.

| Key | Does |
| --- | --- |
| B, at the front or rear of a car, or driving it (front) | Takes the hook in your hand |
| B, with the hook, by a car | Hooks it to the nearest point: front, rear, a corner or a side. A dot shows which |
| B, with the hook, anywhere else | Hooks it right there: stand against a tree, post or rock |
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
game pulls; turn it off on a public server.

**How it works.** The mod works out the pull and pushes the cars itself. Each
player's game pushes only the cars it runs, so both cars move for everyone
through the normal sync.

**Not there yet.**

- Resources can't read what a raycast hit, so the hook doesn't check that a
  tree is really there.
- The rope is drawn on a page over the game: it shows through things in front
  of it. The game's own ropes need work in the client and ViceHook.
- Winch points are worked out from a car's wheels. Vehicles without the usual
  wheels (bikes, boats) get an ordinary car's points.

`lua tests/server.lua .` and `lua tests/client.lua .` test both halves against
a fake game (any Lua 5.4).
