# Spectator

A mod for [btm](https://github.com/ozgb/btm). When you are out of a match between three or more players, you no longer stare at grey fog: you see the whole battle until it ends.

- It starts by itself, about two to three seconds after your last unit is gone.
- You see every player's units, and all of the map that anyone still playing has explored. Move the view and use the minimap as always.
- Point at any unit, of any player, to see its health, its kills and its rank, with what the rank gives it. A commander's health shows too.
- Units with a rank have chevrons beside them.
- Units under water are drawn like any other, also beside a sonar jammer.
- Cloaked units are drawn half transparent, as their owner sees them.
- A unit on ground that nobody still playing has explored isn't drawn, but has a ring in its owner's colour. Point at the ring to see which
  unit it is, and all of the above.
- The players who are still in see what they always do.

With [Factory roulette](https://github.com/HectorBailey/btm-factory-roulette) in the same match you also see what every player rolled: the
unit's rolled name, its tier and each of its modifiers when you point at it, and a mark in the tier's colour beside each unit that isn't a
Standard one. Ranks are then that mod's own: Veteran, Elite and Heroic. Builders earn them by building.

It is a match mod: the host adds it to the room in btm-lobby, and everyone gets it.

## Good to know

- **In a team game, a player who is out sees the enemy too, cloaked units included, and can tell a team mate who is still playing.** Leave the mod out where that matters.
- Other players' metal and energy stay hidden.
- Ground that nobody still playing has explored stays black.
- In a match against computer players only, the match ends when you are out, as always, so there is nothing to watch.
- If another mod gives you new units, you see with those alone again.
- The numbers of ranks and kills, a commander's health and all about a unit with a ring are up to a second old.
- Without Factory roulette the ranks are the game's own. A mod of another kind that changes what kills are worth isn't known here, so the
  bonuses shown can be wrong with it.
- Factory roulette's rolls are read as version 0.11.0 keeps them. If a later version keeps them in another way, they may be missing here
  until this mod follows.

It needs btm 0.4.0 or later. Units under water and cloaked units are drawn from btm 0.5.0 on; before that they have a ring like the units on unexplored ground.

## How it works

`src/spectator.c` is a small WebAssembly module that btm calls once a second on every machine of the match (the hook `GameFrame`). It finds the players who are out and has btm open the map's sight for them alone; the comments in the file say how. While somebody is out it also copies each
unit's kills, health, type and roll to the mod's store, as btm shows a player no such thing of another player's unit. `marks.lua` reads
the store and draws the rings, the marks and the panel at the pointer.

To build it, with clang and wasm-ld 22, wasm-tools 1.262.0 and Python 3 on PATH:

    BTM=/path/to/a/btm/checkout sh build.sh
    python3 -I /path/to/a/btm/checkout/tools/mod_store.py --fix STORE .

The second command corrects the digests in `mod.json` and prints the mod's own.

MIT licence.
