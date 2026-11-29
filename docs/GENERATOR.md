# Segment generator (gen3)

How the watch segment generator works today. Source of truth: `game/logic/gen3.lua`, with the bot in `game/logic/bot.lua`, the run loop in `game/logic/run.lua`, and tunables in `game/data/config.lua` (`GEN3_*`). Default `GEN_VERSION = 3`.

## Overview

Each screen is assembled from hand-authored coast **motifs**, then decorated with obstacles relative to a bot sailing route, then validated. The public API matches gen v1: `segment_raw`, `segment`, `begin_job`, `step_job`.

A segment is deterministic in `(seed, n, entry_y[, attempt])`. The run seed is random per playthrough; tutorial lessons use fixed seeds.

## Motifs

Motifs were drawn as text grids with an internal tool (not included in this repo) and exported to `game/data/motifs.lua`. Each motif has:

- `name`, width `w` (9 or 18 tiles), `kind`, `cost`, optional vertical `flip`
- a 17-row character grid (first row = top of the screen)

Kinds include open water, channels, capes, dead bays, and breath layouts. Motif names in the data file are Polish identifiers (e.g. `otwarte_morze`, `przesmyk`); code keys off `kind` and `cost`.

The playable coast is `MOTIF_COLS = 30 − GATE_LAND_COLS` (27) tiles wide. Layouts stitch widths `{9,18}`, `{18,9}`, or `{9,9,9}`. Neighbouring motifs must share at least `GEN3_PORT_OVERLAP` (3) water rows at the joint. Cost-≥3 motifs only from segment `GEN3_COST3_MIN_N` (9). After stitching, the generator cuts a gate in the right-hand land band, keeps a calm water approach, and rejects lone land tiles / 1-tile water gaps at joints.

## Difficulty budget B(n) and breath segments

Motif cost budget:

```
B(n) = min(GEN3_BUDGET_CAP, GEN3_BUDGET_BASE + GEN3_BUDGET_SLOPE * (n − 1))
```

With current values: base `1.0`, slope `0.35`, cap `5.0`. Non-breath segments must satisfy `|cost − B(n)| ≤ GEN3_BUDGET_TOL` (`1.0`).

**Breath** segments drop the pressure: `GEN3_BREATH_NS = { 3, 5, 8, 11, 14 }`, then every 3 after 14. On a breath, total motif cost ≤ `GEN3_BREATH_COST_MAX` (`1`) and the layout must include an open/breath kind. Ship speed grows separately via `GEN3_SPEED`.

Repeat penalties (`GEN3_REP_PENALTY`, `GEN3_USE_PENALTY`, soft/hard use caps) bias motif picks away from recent and overused names. The run passes `recent` (last 3 segments) and `used` (counts) through `run.lua`.

## Obstacle budget and placement

A second budget, independent of motif cost:

```
B_obst(n) = GEN3_OBST_BASE + GEN3_OBST_SLOPE * (n − 1)
```

(`0.25 + 0.32*(n−1)`, no cap). From segment `GEN3_OBST_BOOST_FROM` (4), add `GEN3_OBST_BOOST` (`1.0`). Breath segments multiply by `GEN3_OBST_BREATH_FACTOR` (`0.40`) — the sawtooth.

Costs: rock `GEN3_OBST_COST_ROCK` (1), whirl (2), current (2). Placement uses a cheap **route**: the centre line of cells that can reach both the entrance and the gate (`route_from_reach`). Obstacles that fail the fast bot are stripped layer by layer (storm → loose rocks one-by-one → currents/whirls → remaining rocks) instead of discarding the whole coast.

### Loose rocks

From `GEN3_LOOSE_FROM_N` (2): start with `GEN3_LOOSE_START` (2), then `+1` every `GEN3_LOOSE_EVERY` (2) segments, and from `GEN3_OBST_BOOST_FROM` another `+1` per segment, capped at `GEN3_LOOSE_MAX` (10; half on breath).

Each loose rock sits **on the sailing line**: offset `GEN3_LOOSE_NEAR_MIN`…`GEN3_LOOSE_NEAR_MAX` (10–34 px) from the route, random side. Spacing between near-route rocks ≥ `GEN3_LOOSE_NEAR_GAP_X` (80 px). No loose rocks in the first `GEN3_LOOSE_ENTRY_COLS` (7) columns, near entry height in the first `GEN3_LOOSE_START_ZONE_X` (160 px) within `GEN3_LOOSE_START_ZONE_DY` (40 px), or at gate height in the last `GEN3_LOOSE_GATE_LEN` (128 px) before gate land (`GEN3_LOOSE_GATE_DY` 28). Rock–land gap must be wide (`≥ GEN3_LOOSE_GAP_OPEN` 26 px) or closed (`≤ GEN3_LOOSE_GAP_CLOSED` 3 px) — no fake passages.

### Whirls

Debut at `GEN3_WHIRL_MIN_N` (3, a breath). Centre sits at `GEN3_WHIRL_FRAC_MIN`…`GEN3_WHIRL_FRAC_MAX` (0.55–0.7)×R from the route so the path crosses the field outside the core; debut uses `GEN3_WHIRL_DEBUT_FRAC` (0.9). When the far side of the route lacks `GEN3_WHIRL_ESCAPE` (40 px) of open water, fall back to `GEN3_WHIRL_FAR_FRAC` (0.8). Land margin `GEN3_WHIRL_LAND_MARGIN` (10). Pull scale `GEN3_WHIRL_PULL_SCALE` (1.528). At most one whirl per segment.

### Currents

Debut at `GEN3_CURRENT_MIN_N` (5). Strength `GEN3_CURRENT_DEBUT_VY` (15.2) then `GEN3_CURRENT_VY` (27.8); width `GEN3_CURRENT_WIDTH` (52).

### Storm

From `GEN3_STORM_FROM_N` (8): the debut segment always gets a storm; later non-breath segments roll `GEN3_STORM_CHANCE` (0.3). At most one per screen. Built by `game.logic.storm.make` (deterministic drift + dual-wave wobble from the seed).

### Hearts (HP pickups)

From `GEN3_PICKUP_MIN_N` (4), chance `GEN3_PICKUP_CHANCE` (0.50), at most one. Only on the right half (`GEN3_PICKUP_X_MIN` 240), always off-route (`GEN3_PICKUP_OFF_ROUTE` 20 … `GEN3_PICKUP_OFF_MAX` 72). Candidates are points the ship actually sails (phase fan: `GEN3_PICKUP_PHASES` 12, `GEN3_PICKUP_FAN_DUR` 4 s). Prefer a dead-bay end with probability `GEN3_PICKUP_BAY_SHARE` (0.35) when one exists; otherwise rock/whirl/current/shore risk slots. Collect radius `GEN3_PICKUP_R` (12). Heals `PICKUP_HEAL` (1) HP, up to `SHIP_HP` (5).

## Dead bays / traps

At most one dead bay per screen. `GEN3_TRAP_GAP` (2) forbids back-to-back traps; `GEN3_TRAP_EVERY` (4) forces at least one every four segments via `force_trap` / `since_trap` (kept across relax — separate from `recent`). Trap state is tracked in `run.lua` (`prev_trap`, `since_trap`).

## Comfort and reach

Before accepting a coast, gen3 requires a **comfortable** path from entry to gate: at most one row change per `GEN3_COMFORT_COLS` (2) columns, first change only after `GEN3_COMFORT_START_COLS` (3), and `GEN3_COMFORT_WATER_ROWS` (3) stacked water cells. Gate row in motif space stays in `GEN3_GATE_ROW_MIN`…`GEN3_GATE_ROW_MAX` (4…12). Unreachable-but-harmless water cells outside a dead bay are capped by `GEN3_RED_MAX` (10).

## Validation

For each candidate, after decorating:

1. **Constant phase must fail** — `const_phase0_clears`: holding phase 0 (no steering) must not reach the gate (unless the gate is already aligned with entry within the opening). A segment that clears on phase 0 alone is rejected (`reason = "const"`).
2. **Fast bot must clear** — `bot.can_clear(..., { fast = true })` with fewer phase samples / shorter horizon.
3. Tutorial-specific constraints when `opts.tutorial` is set (see below).

The offline sim (`tools/sim.lua`) also runs a **human-like** bot (`bot.human_trials`, 20 trials):

| Segment band | Required clearances |
|---|---|
| n ≤ 13 | ≥ 16 / 20 |
| n > 13 | ≥ 8 / 20 |

Target acceptance in the sim is ~95% of segments meeting their band threshold (`HUMAN_PCT` for gen3).

## Candidate search and fallback

Per segment: up to `GEN3_TRIES` (600) layout rolls, keep up to `GEN3_CAND_LIMIT` (40) candidates, score and keep top `GEN3_TOP_K` (5). Bot/const checks allow `GEN3_MAX_ATTEMPTS` (48); after failures, up to `GEN3_MAX_REROLLS` (8) top-K rerolls (relax drops `recent`/`used` but keeps trap state). If nothing works, a guaranteed cheap open/channel fallback is built.

## Determinism and frame slicing

`mix_seed(seed, n, entry_y, attempt)` derives the RNG. Same inputs → same segment.

Generation can exceed one frame. `begin_job` / `step_job` run the work in a coroutine that yields when a slice exceeds `GEN3_SLICE_MS` (4 ms). The bot’s `yield_hook` cooperates during validation. Result matches the synchronous `segment` path. The run prefetches n+1 via sliced jobs (`run.tick_gen`); tutorial lessons stay synchronous so constraints apply.

## Tutorial

Three lessons from fixed seeds in `game/data/tutorial.lua` (all currently `seed = 1` with different `entry_y` / `opts.tutorial`). Started only from the menu. `opts.tutorial`:

1. Open water, `|gate_y − entry_y| ≥ TUTORIAL_GATE_DY` (40) — steering lesson  
2. ~`TUTORIAL_LOOSE_ROCKS` (3) loose rocks + a forced heart  
3. One clear-water whirl beside the route + a current further along; no rocks  

0 HP restarts the lesson (no run-over). After lesson 3, a normal run starts at segment 1.

## Running the sim

From `NavigateMeDefold`:

```bash
GEN_VERSION=3 RUN_SEEDS=3 luajit -e 'package.path="./?.lua;"..package.path' ../tools/sim.lua run
```

Prints clearability, human-trial bands, obstacle counts, and must end with `RUN_SIM OK`. Default without `RUN_SEEDS` is 20 seeds × 30 segments.
