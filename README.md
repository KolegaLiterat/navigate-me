# Navigate Me

A night shift at a harbour radio station, made for [GitHub Game Off 2026](https://itch.io/jam/game-off-2026) (theme: **Shift**).

Two beacons broadcast the same tone. Where their waves meet in step, a bright lane opens on the water, and the ship follows the brightest lane. Shift the phase and the lanes slide across the sea, pulling the ship with them. Guide it past rocks, whirlpools, currents and storms, through the gate and into the next stretch of coast. Fog hides the water ahead.

**Play it on itch.io:** https://kolegaliterat.itch.io/navigate-me

## Assets are not included

This repository holds the code only: game logic, shaders, tests and tools. Art, audio and fonts are not in the repo (some of them are third-party, see Credits), so the project will not build as is. To play, use the itch.io page above.

## Controls

| Input | Action |
|---|---|
| A / D, ← / →, mouse wheel | shift the phase (steer the ship) |
| Tab | map of the run |
| S (on the map) | save the map as a PNG |
| Esc | pause and settings |
| M | music on / off |
| Enter | confirm |

## Code layout

- `NavigateMeDefold/game/logic/`: pure Lua, no engine calls (wave field, ship, bot, generator, run state). Runs under plain LuaJIT.
- `NavigateMeDefold/game/view/`, `game/client/`: Defold side (rendering, input, screens).
- `NavigateMeDefold/game/data/config.lua`: all tuning numbers.
- `NavigateMeDefold/materials/`: fog, interference, lights and storm shaders.
- `docs/GENERATOR.md`: how the segment generator works and how it is tested.
- `tools/`: build scripts, the generator simulator, sheet and mask tools.

Made with Defold 1.14.0. The world is 480×270 pixels.

## Build and tests

With Defold bob 1.14 in `tools/bob.jar` (and the assets in place):

```
tools/test.sh      # unit tests on LuaJIT
tools/build.sh
tools/bundle.sh    # macOS, Windows, HTML5 release bundles
```

Generator check (from `NavigateMeDefold`):

```
GEN_VERSION=3 RUN_SEEDS=3 luajit -e 'package.path="./?.lua;"..package.path' ../tools/sim.lua run
```

## Credits

- Game design: Adrian "Literat" Jaworek
- Programming: Claude Code and Cursor
- Engine: Defold
- Tiles and UI: Kenney (kenney.nl), CC0
- Additional art: Adrian "Literat" Jaworek (AI-assisted)
- Storm art: Kinga Baranowska-Jaworek
- Font: New HiScore by Rodrigo Andrade (bsl.itch.io), CC BY 4.0
- Music: generated with ACE-Step 1.5
- Sound effects: synthesized for this game
- Ambient sounds (Freesound, CC0): sengjinn, lennyboy, eardeer, colorsCrimsonTears

## License

Code: MIT, see `LICENSE`. The license does not cover the assets.
