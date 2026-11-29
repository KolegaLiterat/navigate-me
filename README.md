# Navigate Me

Made for [GitHub Game Off 2026](https://itch.io/jam/game-off-2026). Theme: **SHIFT**.

**Play it on itch.io:** https://kolegaliterat.itch.io/navigate-me

It is the night shift at the harbour radio station. Ships are coming in through thick fog, and the only thing they can see is your signal.

Two beacons broadcast the same tone. Where their waves meet in step, a bright lane opens on the water. The ship follows the brightest lane. **Shift the phase** and the lanes slide across the sea, pulling the ship with them.

Guide it past rocks, whirlpools, currents and drifting storms, through the gate and into the next stretch of coast.

## About the game in a few bullet points

- **Wave interference steering.** You never touch the ship directly. Just vibes!
- **Procedurally generated coastline**, tested for fairness by a simulated player. Yeah, sometimes it's still not fair enough, but that's part of the experience.
- **Fog that only lifts where the ship has been.** No peeking!
- **Hull damage**, hearts to repair it, and a short tutorial. Like, very short.

## Controls

- **A / D**, **← / →** or **mouse wheel**: shift the phase (steer the ship)
- **TAB**: map of the run (**S** saves it as a PNG)
- **ESC**: pause and settings
- **M**: music on / off

## Assets are not included

This repository holds the code only: game logic, shaders, tests and tools. Art, audio and fonts are not in the repo (some of them are third-party, see Credits), so the project will not build as is. To play, use the itch.io page above.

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
- Programming: Clankers Duo (Claude Code and Cursor)
- Engine: [Defold](https://defold.com)
- Tiles and UI: [Kenney](https://kenney.nl), CC0
- Additional art: Adrian "Literat" Jaworek (AI-assisted, because I suck at drawing)
- Storm art: Kinga Baranowska-Jaworek (my wife is much better at drawing)
- Font: New HiScore by Rodrigo Andrade ([bsl.itch.io](https://bsl.itch.io)), CC BY 4.0
- Music: generated with ACE-Step 1.5
- Sound effects: synthesized for this game
- Ambient sounds ([Freesound](https://freesound.org), CC0): sengjinn, lennyboy, eardeer, colorsCrimsonTears

## License

Code: MIT, see `LICENSE`. The license does not cover the assets.
