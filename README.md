# Spectator

A mod for [btm](https://github.com/ozgb/btm). When you are out of a match between three or more players, you no longer stare at grey fog: you see the whole battle until it ends.

- It starts by itself, about two to three seconds after your last unit is gone.
- You see every player's units, and all of the map that anyone still playing has explored. Move the view and use the minimap as always.
- Units under water have a ring in their owner's colour, since btm draws them only for a player with sonar.
- The players who are still in see what they always do.

It is a match mod: the host adds it to the room in btm-lobby, and everyone gets it.

## Good to know

- **In a team game, a player who is out sees the enemy too, and can tell a team mate who is still playing.** Leave the mod out where that matters.
- Cloaked units stay hidden, and so do other players' metal and energy.
- Ground that nobody still playing has explored stays black.
- In a match against computer players only, the match ends when you are out, as always, so there is nothing to watch.
- If another mod gives you new units, you see with those alone again.

It needs btm 0.3.0 or later.

## How it works

`src/spectator.c` is a small WebAssembly module that btm calls once a second on every machine of the match (the hook `GameFrame`). It finds the players who are out and has btm open the map's sight for them alone; the comments in the file say how. `marks.lua` draws the rings.

To build it, with clang and wasm-ld 22, wasm-tools 1.262.0 and Python 3 on PATH:

    BTM=/path/to/a/btm/checkout sh build.sh
    python3 -I /path/to/a/btm/checkout/tools/mod_store.py --fix STORE .

The second command corrects the digests in `mod.json` and prints the mod's own.

MIT licence.
