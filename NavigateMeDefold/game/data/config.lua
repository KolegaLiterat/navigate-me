-- World, wave, top-down map and steering constants. Tune gameplay here.

local M = {}

M.WORLD_WIDTH = 480
M.WORLD_HEIGHT = 270
M.TILE_SIZE = 16

-- Harbor mouth on the right edge, on the axis between the masts.
M.PORT = { x = 400, y = 128 }

-- Masts above and below the mouth, 100 apart (see docs/fan-reference.png).
-- MAST_LEFT is south (phase 0), MAST_RIGHT is north (player phase).
M.MAST_LEFT = { x = 456, y = 85 }
M.MAST_RIGHT = { x = 456, y = 185 }

M.REEFS = {}

-- Wavelength in px. Shorter lambda packs more beams at the left edge.
M.WAVE_LAMBDA = 24
M.WAVE_K = (math.pi * 2) / M.WAVE_LAMBDA
M.WAVE_OMEGA = 2.2
M.NIGHT_STRENGTH = 1.0

-- Cool, darkened night tint for land, buildings and masts.
M.NIGHT_TINT = { x = 0.42, y = 0.52, z = 0.78, w = 1.0 }
M.WATER_NIGHT_TINT = { x = 0.20, y = 0.28, z = 0.48, w = 1.0 }
M.MAST_LIGHT_COLOR = { x = 1.0, y = 0.85, z = 0.45, w = 1.0 }
M.MAST_LIGHT_PERIOD = 1.1

-- Phase rate for mast 1 (rad/s, or rad per wheel step).
M.PHASE_SPEED = 0.9
M.PHASE_SPEED_FAST = 1.6
M.PHASE_WHEEL_STEP = 0.2

-- Vertical steering from the intensity gradient (px/s).
M.STEER_SAMPLE = 2
M.STEER_GAIN = 85
M.STEER_MAX = 56 -- px/s, about 63 degrees
M.STEER_SMOOTH = 14.0 -- how fast vy catches the beam

-- SHIP_RADIUS from the ship1 sprite (tight circle ~8.5) so 8 is the hull.
M.SHIP_SPEED = 28
M.SHIP_SPAWN_X = 16
M.SHIP_PAUSE = 1.2
M.SHIP_RADIUS = 8
M.WRECK_RADIUS = 8 -- legacy non-watch tests; the watch has no wreck obstacles
M.MAX_WRECKS = 3 -- legacy non-watch (hazards_test)
M.SAVED_FLASH = 0.6
-- One hull. All HP / hit tuning lives in this block.
M.SHIP_HP = 7
M.HIT_INVULN = 1.5 -- s of invulnerability after a hit (blinks, no HP loss)
M.HIT_KNOCKBACK = 12 -- px, opposite the velocity
M.PICKUP_HEAL = 2
M.PICKUP_GLOW_MIN = 0.15 -- glow alpha while the pickup blinks above the fog
M.PICKUP_GLOW_MAX = 0.7
M.PICKUP_GLOW_PERIOD = 0.8 -- s, half cycle
M.TELEPORT_HITS = 3 -- hits inside TELEPORT_WINDOW s teleport to the segment start
M.TELEPORT_WINDOW = 5.0
M.TELEPORT_INVULN = 1.0 -- s of invulnerability after a teleport
M.LAND_STUCK_TOUCHES = 3 -- land touches (even while invulnerable) with no progress
M.LAND_STUCK_WINDOW = 6.0
M.LAND_STUCK_SPAN = 24 -- px of x; touches inside this span count as no progress
M.LAND_PUSH_MAX = 24 -- px, max search for water when shoved off land
M.LAND_REWIND_S = 1.0 -- s of trail the ship rewinds after hitting land
M.LAND_REWIND_ANIM = 0.25 -- s, rewind animation
-- HP 0 plays the explosion; the end screen waits for EXPLODE_DUR.
M.EXPLODE_DUR = 1.5 -- s, whole effect
M.EXPLODE_FLASH = 0.16 -- s, flash
M.EXPLODE_DEBRIS_N = 8
M.EXPLODE_RING_FRAME = 0.2 -- s per ring frame
M.EXPLODE_FLASH_SCALE = 2.4 -- flash sprite scale, readable under fog
-- Mixer group gains and beacon / ambient / SFX tuning.
M.AUDIO_GAIN_UI = 0.85
M.AUDIO_GAIN_SFX = 1.0
M.AUDIO_GAIN_BEACON = 0.35 -- beacon ping group
M.BEACON_MODE = "ping" -- "ping": short ping on leaving the lane; "tone": looping beacons
M.BEACON_PING_ON = 0.6 -- lane intensity that re-arms the ping
M.BEACON_PING_OFF = 0.35 -- below this the ship has left the lane
M.BEACON_PING_GAP = 1.2 -- s, minimum gap between pings
M.AUDIO_GAIN_MUSIC = 0.5
M.AUDIO_GAIN_AMBIENT = 0.5
M.SEA_LOOP_GAIN = 0.35 -- multiplier on the ambient group
M.AMBIENT_FAR_MULT = 2.5 -- gain hits 0 at 2.5 × R (whirl) or half-width (current)
M.THUNDER_MIN_GAP = 3.0 -- s
M.THUNDER_DELAY_MIN = 0.2
M.THUNDER_DELAY_MAX = 0.8
M.THUNDER_GAIN_MIN = 0.3
M.ROCK_HIT_MIN_GAP = 0.35 -- s, at most one rock_hit
M.BEACON_FADE_IN = 0.5 -- s
M.BEACON_FADE_OUT = 0.45 -- s
M.BEACON_BEAT_MAX_HZ = 6 -- beat rate in a dark band
M.BEACON_BASE_HZ = 220 -- tone Hz (speed = 1 + beat/BASE)
M.BEACON_SMOOTH = 8 -- exponential smoothing of speed and gain
-- Tutorial cards and the run key-hint fade. Lesson forces stay below.
M.TUTORIAL_MSG_MIN_S = 0.8 -- s a card stays up before any key can close it
M.RUN_HINT_SHOW_S = 3.5 -- full-strength key hint at the start of a segment
M.RUN_HINT_FADE_S = 0.45
M.RUN_HINT_LOW_A = 0.35 -- alpha after that opening, or after the first steer
M.TUTORIAL_GATE_DY = 40 -- lesson 1: min |gate_y − entry_y|
M.TUTORIAL_LOOSE_ROCKS = 3 -- lesson 2: loose rock count
M.TUTORIAL_LOOSE_CLEAR = 16 -- px from the route (min)
M.TUTORIAL_LOOSE_NEAR = 40 -- px from the route (max "near the route")

-- Predicted route dots, horizon ~1 s.
M.PREDICT_DURATION = 1.0
M.PREDICT_SPACING = 8

-- Reefs (walls → rocks). Measured from the rock sprite (r≈8.75, center near the base).
-- WALL_Y_* is only the fallback when a column has no water (usually water_y_range).
M.WALL_ROCK_R = 9
M.ROCK_Y_OFFSET = -2 -- collision center, world px down from the sprite
M.ROCK_HIT_SHRINK = 3 -- px off rock+ship contact so hits match the sprite (rock ~6 px, hull ~7 px drawn)
M.WALL_SPACING = 14
M.WALL_Y_MIN = 32
M.WALL_Y_MAX = 239
-- Spawns under the HUD (panel ~35 world units from the top).
M.START_Y_MAX = 215
M.START_Y_MIN = 48
-- Min passage width: free y for the ship center (SHIP_RADIUS is added in collision).
M.MIN_GAP = 28

-- x in the channel that counts as saved, from the channel's left edge.
M.PORT_SAVE_X = 448

-- Whirlpools. A level may override these in whirlpools[].
M.WHIRL_R = 48 -- px; sprite is 32 × 3 so pixels stay sharp
M.WHIRL_CORE = 11
M.WHIRL_PULL = 22
-- Fraction of radial force added as a tangent (the turn).
M.WHIRL_TANGENTIAL = 0.35

-- Current zones (currents[]): rect [x1,x2]×[y1?,y2?], vy ≈ 30 px/s.
-- Missing y1/y2 means the whole water column; width ≈ 70.
M.CURRENT_ZONE_VY = 30
M.CURRENT_ZONE_WIDTH = 70
-- Band look in the water shader. fill/chevron/edge are mix strengths; ref_vy is |vy| at full strength.
-- Chevron alpha ≈ 0.5, every 3rd row; edges stay thin.
M.CURRENT_VIS_FILL = 0.28
M.CURRENT_VIS_CHEVRON = 0.50
M.CURRENT_VIS_EDGE = 0.32
M.CURRENT_VIS_REF_VY = 22

-- Storm cloud: drift, wind, rain, lightning. Tune only here.
M.STORM_R = 56 -- px, radius of force / rain / flash
M.STORM_WIND = 34 -- px/s at the cloud center (direction = current cloud motion)
M.STORM_GUST = 0.5 -- gusts: force ±50%
M.STORM_GUST_FREQ = 1.7 -- rad/s
M.STORM_WOB_AMP = 36 -- px, amplitude of the cloud's turns
M.STORM_SEGS = 16 -- drift legs: a new random map target every SEG_MIN–SEG_MAX s
M.STORM_SEG_MIN = 1.2
M.STORM_SEG_MAX = 3.5
M.STORM_SEG_SPEED_MUL = 1.6 -- leg speed cap = DRIFT_MAX × this
M.STORM_RAIN_FACTOR = 0.45 -- multiplier on FOG_REVEAL_R under rain
M.STORM_FLASH_EVERY = 3.5 -- s between flashes
M.STORM_FLASH_DUR = 0.35 -- s, flash length
M.STORM_FRAME_DUR = 0.35 -- s, legacy ping-pong; v4 uses flash columns
M.STORM_DIR_HYST = 10 -- degrees of hysteresis when the direction row changes
M.STORM_DRIFT_MIN = 8
M.STORM_DRIFT_MAX = 16
M.STORM_SHADOW_OX = 10 -- px, shadow offset so it reads against a whirl
M.STORM_SHADOW_OY = -8
M.STORM_SHADOW_A = 0.55
M.STORM_CLOUD_W = 64 -- content size inside the tile (scale / center)
M.STORM_CLOUD_H = 91
M.STORM_CLOUD_BRIGHT = 1.6 -- tint multiplier so the tornado reads against the night water
M.STORM_WAVE_AMP = 0.10 -- edge-alpha wave (v4); 0 disables it

-- Fog: a layer over the world, revealed ahead of the bow.
M.FOG_REVEAL_R = 40
M.FOG_REVEAL_AHEAD = 16
-- A trail point ages and shrinks during the sail, not only at the end.
M.FOG_TRAIL_LIFE = 1.5
-- After port or wreck the rest of the trail closes quickly.
M.FOG_RETURN_TIME = 0.5
-- Denser trail samples; the shader joins them into one polyline.
M.FOG_TRAIL_SPACING = 5

-- Watch: a chain of segments and a gate instead of a port. One ship, with HP.
M.MEMORY_CELL = 4
M.FOG_ENTRY_W = 40
-- Gate and masts at the right edge of a segment.
M.GATE_X = 456
M.GATE_SAVE_X = 448
M.GATE_BUOY_R = 10
-- Land in the port channel stops blocking from this x (old levels / fallback without a land grid).
M.GATE_LAND_OPEN_X = 390
-- Watch strait: right-hand land columns plus a tile-aligned gap.
M.GATE_LAND_COLS = 3
M.GATE_PASS_TILES = 3 -- 2 tiles left only ~4 px of slack once the pixel mask is applied
M.GATE_TEST_SLACK = 6 -- test: ship at gate axis ± this many px must not collide
M.GATE_APPROACH_LEN = 64 -- gen: px of clear water before the gate land, no loose rocks
M.GATE_APPROACH_HALF = 20 -- gen: half-height of that band around gate_y; > SHIP_RADIUS + GATE_TEST_SLACK
-- Segment generator. 1 = gen.lua, 3 = gen3.lua (coast motifs, the default).
M.GEN_VERSION = 3
M.GEN_MAX_ATTEMPTS = 20
M.GEN_DENSITY_RELAX = 0.50
-- gen3 coast motifs. Tune only here.
M.GEN3_TRIES = 600 -- layout rolls per segment
M.GEN3_CAND_LIMIT = 40 -- stop early after this many successful candidates
M.GEN3_TOP_K = 5 -- pick among the K best candidates
M.GEN3_MAX_ATTEMPTS = 48 -- bot/const checks on candidates, plus rerolls
M.GEN3_MAX_REROLLS = 8 -- top-K rerolls before the guaranteed fallback
M.GEN3_RED_MAX = 10 -- max unreachable-but-not-on-the-way-to-gate cells outside a dead bay
M.GEN3_COST3_MIN_N = 9 -- motifs of cost ≥ 3 only from this segment on
M.GEN3_PORT_OVERLAP = 3 -- min shared water rows where two motifs meet
M.GEN3_BREATH_NS = { 3, 5, 8, 11, 14 } -- then every 3
M.GEN3_BUDGET_BASE = 1.0 -- B(n) = min(GEN3_BUDGET_CAP, BASE + SLOPE*(n-1))
M.GEN3_BUDGET_SLOPE = 0.35
M.GEN3_BUDGET_CAP = 5.0
M.GEN3_BUDGET_TOL = 1.0 -- |cost − B(n)| ≤ tol, except on a breath
M.GEN3_BREATH_COST_MAX = 1 -- on a breath the cost sum stays ≤ this
M.GEN3_REP_PENALTY = 6 -- penalty for a motif used in the previous 3 segments
M.GEN3_USE_PENALTY = 0.55 -- penalty per use so far in the run
M.GEN3_USE_SOFT_CAP = 4 -- extra penalty from this many uses
M.GEN3_USE_CAP_PENALTY = 6
M.GEN3_USE_HARD_CAP = 6 -- pick_variant weights; report target ≤ 6/30
M.GEN3_TRAP_GAP = 2 -- min segments between dead bays (2 = not back to back)
M.GEN3_TRAP_EVERY = 4 -- at least one dead bay per this many segments
M.GEN3_STORM_FROM_N = 8 -- storms from this segment; the debut segment always has one
M.GEN3_STORM_CHANCE = 0.3 -- chance on a later normal segment (max 1 per screen)
M.GEN3_COMFORT_COLS = 2 -- comfortable reach: at most 1 row of vertical change per this many columns
M.GEN3_COMFORT_START_COLS = 3 -- first row change only after this many columns from the entrance
M.GEN3_COMFORT_WATER_ROWS = 3 -- water rows stacked (y-1, y, y+1), one tile of spare
M.GEN3_GATE_ROW_MIN = 4 -- gate row in motif space, 0 = top
M.GEN3_GATE_ROW_MAX = 12
M.GEN3_ROUTE_DT = 0.25 -- s between bot-route samples
-- Obstacles vs the route. B_obst is separate from motif cost.
M.GEN3_OBST_BASE = 0.25 -- B_obst(n) = BASE + SLOPE*(n-1), no cap
M.GEN3_OBST_SLOPE = 0.32
M.GEN3_OBST_BOOST_FROM = 4 -- from this segment, add BOOST (more whirls and currents)
M.GEN3_OBST_BOOST = 1.0
M.GEN3_OBST_BREATH_FACTOR = 0.40 -- breath segments multiply the obstacle budget (sawtooth)
M.GEN3_OBST_COST_ROCK = 1
M.GEN3_OBST_COST_WHIRL = 2
M.GEN3_OBST_COST_CURRENT = 2
M.GEN3_ROCK_CLEAR = 16 -- min px from the bot route to a rock
M.GEN3_ROCK_R = 8
M.GEN3_ROCK_GROUP_MIN = 1
M.GEN3_ROCK_GROUP_MAX = 2
M.GEN3_ROCK_LAND_MAX = 18 -- a shore-stuck rock is at most this many px from land
M.GEN3_ROCK_TRIES = 20
M.GEN3_ROCK_COMFORT_SCALE = 0.2 -- fraction of ROCK_CLEAR when comfort blocks a placement
M.GEN3_SLICE_MS = 4 -- max generator ms per frame (step_job); the rest continues next frame
M.GEN3_LOOSE_FROM_N = 2 -- loose rocks on open water from this segment
M.GEN3_LOOSE_EVERY = 2 -- +1 loose rock every this many segments
M.GEN3_LOOSE_MAX = 10 -- cap per screen (breath: half)
M.GEN3_LOOSE_START = 2 -- loose rocks on the first segment that has them
M.GEN3_LOOSE_BOOST_FROM = 4 -- from this segment, +1 loose rock per segment
M.GEN3_LOOSE_CLEAR = 16 -- min px from the bot route; half the rocks stay within 2.5× this
M.GEN3_LOOSE_ENTRY_COLS = 7 -- no loose rocks in this many columns from the entrance
M.GEN3_LOOSE_TRIES = 120
M.GEN3_LOOSE_GAP_OPEN = 26 -- px: rock–land gap at least this (16 px ship + spare)…
M.GEN3_LOOSE_GAP_CLOSED = 3 -- …or at most this (rock on the shore, no fake passage)
M.GEN3_LOOSE_NEAR_MIN = 10 -- px from the route, min offset of a loose rock
M.GEN3_LOOSE_NEAR_MAX = 34 -- px from the route, max offset (rocks sit on the sailing line)
M.GEN3_LOOSE_NEAR_D = 40 -- px: a rock counts as "near the route"
M.GEN3_LOOSE_NEAR_GAP_X = 80 -- px min x between near-route rocks (~3 s)
M.GEN3_LOOSE_GATE_LEN = 128 -- px before the gate land with no loose rocks at gate height
M.GEN3_LOOSE_GATE_DY = 28 -- px from gate_y
M.GEN3_LOOSE_START_ZONE_X = 160 -- px: no loose rocks near the entrance height in this zone
M.GEN3_LOOSE_START_ZONE_DY = 40 -- px from entry_y
M.GEN3_LOOSE_SPACING = 2 -- tiles, min gap from a loose rock to other rocks
M.GEN3_WHIRL_MIN_N = 3 -- whirl debut (a breath segment)
M.GEN3_WHIRL_DEBUT_DIST = 40 -- debut: far from the route (px)
M.GEN3_WHIRL_NEAR_DIST = 22 -- later: closer, still beside the route
M.GEN3_WHIRL_MAX_DIST = 85 -- not so far that a drift misses the pull
M.GEN3_WHIRL_R_SCALE = 1.0 -- full radius: the route should cross the whirl field
M.GEN3_WHIRL_LAND_MARGIN = 10 -- min px from land (open water on the side)
M.GEN3_WHIRL_PULL_SCALE = 1.528 -- +5% (28.11)
M.GEN3_WHIRL_FRAC_MIN = 0.55 -- center this fraction of R from the route: in the field, outside the core
M.GEN3_WHIRL_FRAC_MAX = 0.7
M.GEN3_WHIRL_FAR_FRAC = 0.8 -- used where the far side of the route is near land
M.GEN3_WHIRL_ESCAPE = 40 -- px of open water needed opposite a close whirl
M.GEN3_WHIRL_DEBUT_FRAC = 0.9 -- debut: the route only grazes the field
M.GEN3_CURRENT_MIN_N = 5 -- current debut (a breath segment)
M.GEN3_CURRENT_DEBUT_VY = 15.2 -- weak debut
M.GEN3_CURRENT_VY = 27.8 -- typical strength
M.GEN3_CURRENT_WIDTH = 52
M.GEN3_PICKUP_MIN_N = 4 -- pickup debut
M.GEN3_PICKUP_CHANCE = 0.50
M.GEN3_PICKUP_X_MIN = 240 -- px: only the second half of the map
M.GEN3_PICKUP_OFF_MAX = 72 -- px: max distance from the bot route
M.GEN3_PICKUP_PHYS_TRIES = 5 -- max candidates checked with ship physics per segment
M.GEN3_PICKUP_PHASES = 12 -- phase samples in the route fan (where the ship actually sails)
M.GEN3_PICKUP_FAN_DUR = 4.0 -- s, length of each fan route
M.GEN3_PICKUP_BAY_SHARE = 0.35 -- chance to sit at the end of a dead bay, when one exists
M.GEN3_PICKUP_OFF_ROUTE = 20 -- px min off the bot route (the player has to leave the line)
M.GEN3_PICKUP_ROCK_MIN = 18 -- px from a rock center: collectable, but tight
M.GEN3_PICKUP_ROCK_MAX = 28
M.GEN3_PICKUP_R = 12 -- px, collect radius
M.GEN3_SPEED = {
	{ n = 1, speed = 28 },
	{ n = 3, speed = 29 },
	{ n = 5, speed = 30 },
	{ n = 7, speed = 32 },
	{ n = 10, speed = 34 },
	{ n = 15, speed = 36 },
}
-- Difficulty curve for gen v1. islands/capes/rock_groups are template counts; rocks are loose.
-- Shore masks plus the SHIP_RADIUS outline need wider gaps.
M.GEN_DIFF = {
	{ n = 1, rocks = 4, clusters = 0, cluster_size = 2, gap = 56, gate_spread = 22, whirls = 0, currents = 0, speed = 28, rock_r = 9, capes = 1, islands = 1, rock_groups = 1 },
	{ n = 3, rocks = 6, clusters = 0, cluster_size = 2, gap = 52, gate_spread = 28, whirls = 0, currents = 0, speed = 29, rock_r = 9, capes = 1, islands = 1, rock_groups = 1 },
	{ n = 5, rocks = 8, clusters = 1, cluster_size = 2, gap = 48, gate_spread = 36, whirls = 1, currents = 0, speed = 30, rock_r = 9, capes = 2, islands = 2, rock_groups = 1 },
	{ n = 7, rocks = 9, clusters = 1, cluster_size = 2, gap = 46, gate_spread = 44, whirls = 1, currents = 1, speed = 32, rock_r = 9, capes = 2, islands = 2, rock_groups = 2 },
	{ n = 10, rocks = 10, clusters = 2, cluster_size = 2, gap = 44, gate_spread = 52, whirls = 2, currents = 1, speed = 34, rock_r = 9, capes = 3, islands = 2, rock_groups = 2 },
	{ n = 15, rocks = 12, clusters = 2, cluster_size = 3, gap = 42, gate_spread = 60, whirls = 2, currents = 2, speed = 36, rock_r = 9, capes = 3, islands = 3, rock_groups = 2 },
}
M.GEN_PATH_KEEPOUT = 0.42 -- fraction of gap used as corridor half-width (narrower leaves more rocks beside it)
M.GEN_TREE_COUNT = 2 -- extra trees outside templates (on the shores)
M.GEN_TEMPLATE_MARGIN = 1 -- tiles of water around a template (no overlap)
M.GEN_HAZARD_LAND_MARGIN = 24 -- px: loose rocks / whirl from land (shore rim + ship outline)
M.GEN_WHIRL_SEP = 16 -- px between whirl edges
M.GEN_ROCK_WHIRL_MARGIN = 8 -- px between a rock edge and a whirl edge
-- Night window lights (emissive tile layer).
M.BLD_LIGHT_COLOR = { x = 0.78, y = 0.42, z = 0.08 } -- amber, darker than the beams (atlas)
M.BLD_LIGHT_PERIOD = 2.8 -- slow flicker
-- Under fog: separate color / alpha / radius (a soft blob, not the building shape).
M.BLD_LIGHT_FOG_COLOR = { x = 0.78, y = 0.42, z = 0.08 } -- dim amber, same as BLD_LIGHT_COLOR
M.BLD_LIGHT_FOG_ALPHA = 0.6 -- soft disc under the fog and up to 80 px from it (premultiplied)
M.BLD_LIGHT_FOG_RADIUS = 14 -- game px; soft gauss from the tile center
M.BLD_LIGHT_OFF_CHANCE = 0.4 -- fraction of buildings left dark (hash of position)

-- Segment map (CPU texture → sprite).
M.MAP_TEX_W = 240
M.MAP_TEX_H = 135
M.MAP_MIN_HEIGHT_FRAC = 0.60
M.MAP_SCROLL_STEP = 40
M.MAP_SCROLL_WHEEL = 24
M.MAP_TRAIL_THICK = 2 -- routes stay readable on the thumbnail
M.MAP_NUM_HEADER = 0 -- no segment numbers above the map
-- Thumbnail strip in the 480×270 world; the GUI adds header, scrollbar and footer.
M.MAP_TOP_PAD = 48
M.MAP_BOT_PAD = 36
M.MAP_RUNOVER_TOP_PAD = 48
M.MAP_RUNOVER_BOT_PAD = 54

-- UI. Mockup is 960×540 (2× game); the display is 1920×1080 (4× game). Values are display px.
M.UI = {
	W = 1920,
	H = 1080,
	COL_BG = { 0.043, 0.051, 0.078, 1 }, -- #0b0d14
	COL_BG_HUD = { 0.043, 0.051, 0.078, 0.85 },
	COL_TEXT = { 0.953, 0.902, 0.769, 1 }, -- #f3e6c4
	COL_AMBER = { 0.969, 0.659, 0.208, 1 }, -- #f7a835
	COL_MUTED = { 0.420, 0.447, 0.565, 1 }, -- #6b7290
	COL_NEWBEST = { 0.949, 0.608, 0.502, 1 }, -- #f29b80
	COL_EMPTY = { 0.227, 0.247, 0.322, 1 }, -- #3a3f52
	COL_HINT = { 0.788, 0.761, 0.678, 1 }, -- #c9c2ad
	COL_SHIP = {
		{ 0.961, 0.773, 0.259, 1 }, -- #f5c542
		{ 0.373, 0.890, 0.941, 1 }, -- #5fe3f0
		{ 0.941, 0.376, 0.478, 1 }, -- #f0607a
	},
	COL_SCROLL_BG = { 0.110, 0.129, 0.192, 1 }, -- #1c2131
	COL_OUTLINE = { 0, 0, 0, 1 },
	FINDS_MAX = 0, -- find counter off; a pickup heals HP
	SHIP_ICON = 64, -- legacy
	HP_SEG_W = 10, -- HP bar segment width (display px, scaled in the HUD)
	HP_SEG_H = 28,
	HP_SEG_GAP = 2,
	FIND_DOT = 16, -- 4 game px × 4
	HIT_FLASH = 0.35, -- s the HP bar flashes after a hit
}

return M
