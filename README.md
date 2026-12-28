# Winch

A mod for gta6-ugc-mp servers: every car has a winch at its front and rear.
Motorbikes and bicycles have none, but a hook can be put on one. Quads have one.
Hook it to a tree or to another car, and reel the rope in or out.

The keys are the game's own prompts. On a controller E is the D-pad's right, R is B.

| Prompt | Key | When |
| --- | --- | --- |
| Winch | E | On foot, at the front or rear of any car nobody is driving: takes the hook |
| Hook | E | With the hook, for exactly where you look: a spot on a car, a tree, a rock. A dot marks it when it is in reach (3.5 m) |
| Cancel | Hold E | With the hook: puts it away |
| Pull | Hold E | Once hooked, on foot or in a car: reels in while held |
| Release | Hold R | The same, letting rope out |
| Unhook | E | On foot at your hook: takes it back in your hand, to hook to something else. At your car's end it puts the winch away. At someone else's hook, or held in a car they hooked, it lets their hook go |

The hook can't be taken from inside a car. Typed, `/winch` takes, hooks and
unhooks, and `/winchin` and `/winchout` run until
typed again.

`/winchoff` puts your winch away. A player has one winch at a time. The rope
is at most 40 m; stretched 3 m for a second, it snaps (8 m for three with
another player's car on the hook, which answers late). A heavier car has a
stronger winch, and between two cars the lighter one moves first.

`config.lua` has the rope and the strength. With `testing = true` the
pull is logged once a second and `/winchpower 1-60` changes how hard your own
game pulls, and `/winchrope wire 16` the kind (wire, rope, thin) and
thickness in mm of the ropes you see; leave it off on a public server.

**How it works.** The mod works out the pull and pushes the cars itself. Each
player's game pushes only the cars it runs, so both cars move for everyone
through the normal sync.

The rope you see is the game's own. It is kept just long enough to reach, so
it hangs and swings but doesn't pull. Each player's game hangs its own.

**Needs** player Beta 0.1.62 or newer (`Ropes` and `Prompts`); between two
players' cars, 0.1.65 (`Vehicles.runs`).

It works in the game for one player. Between two
players' cars it is still being tested; when a rope snaps, the server's log
says what each player's game saw.

The winch some trucks have at the rear is the game's own. The mod leaves it alone.

**Not there yet.**

- Another player's hook shows a rope only once it is hooked, not while they
  carry it.
- A hook on a loose object stays where it was put when the object moves.
- Cars have no bone for a winch, so the rope starts on the bodywork, at the
  middle of the bumper. There is no winch to see on the car.

`lua tests/server.lua .` and `lua tests/client.lua .` test both halves against
a fake game (any Lua 5.4).
