-- Level logic: one ship, wrecks, goal N. No Defold API.

local ship_logic = require("game.logic.ship")
local config = require("game.data.config")
local map = require("game.data.map")
local hazards = require("game.logic.hazards")
local fog = require("game.logic.fog")
local storm = require("game.logic.storm")

local M = {}

--- Rock collision center. y_off only when set on the rock (sprite); wall reefs use 0.
function M.rock_center(o)
	local y_off = (o and o.y_off) or 0
	return o.x, o.y + y_off
end

local function hit_circle(ship, obstacles, kind)
	local sr = config.SHIP_RADIUS
	local default_r = (kind == "rock") and (config.WALL_ROCK_R or 9) or config.WRECK_RADIUS
	local use_rock_off = kind == "rock"
	for i = 1, #obstacles do
		local o = obstacles[i]
		local ox, oy = o.x, o.y
		if use_rock_off then
			ox, oy = M.rock_center(o)
		end
		local dx = ship.x - ox
		local dy = ship.y - oy
		local rr = (o.r or default_r) + sr
		if kind == "rock" then
			rr = rr - (config.ROCK_HIT_SHRINK or 0)
		end
		if dx * dx + dy * dy <= rr * rr then
			return true, ox, oy, rr
		end
	end
	return false
end

local function knockback_ship(ship, dist)
	dist = dist or config.HIT_KNOCKBACK or 12
	local spd = math.sqrt((ship.vx or 0) ^ 2 + (ship.vy or 0) ^ 2)
	if spd < 1e-3 then
		ship.x = ship.x - dist
		return
	end
	ship.x = ship.x - (ship.vx / spd) * dist
	ship.y = ship.y - (ship.vy / spd) * dist
end

local function eject_from_whirl(ship, w)
	if not w then
		knockback_ship(ship)
		return
	end
	local R = w.R or config.WHIRL_R or 36
	local dx, dy = ship.x - w.x, ship.y - w.y
	local d2 = dx * dx + dy * dy
	if d2 < 1e-8 then
		dx, dy, d2 = 1, 0, 1
	end
	local d = math.sqrt(d2)
	-- Tangent, outward from the field (plus a little spare).
	local tx, ty = -dy / d, dx / d
	local out = R + 4
	ship.x = w.x + (dx / d) * out + tx * 6
	ship.y = w.y + (dy / d) * out + ty * 6
end

--- Push off land onto the nearest water (rings every 2 px, 16 directions).
local function push_out_land(state, ship)
	if not M.ship_hits_land(ship.x, ship.y, state.def) then
		return
	end
	local x0, y0 = ship.x, ship.y
	local max_r = config.LAND_PUSH_MAX or 24
	for r = 2, max_r, 2 do
		for i = 0, 15 do
			local ang = i * (math.pi / 8)
			local x = x0 + math.cos(ang) * r
			local y = y0 + math.sin(ang) * r
			if not M.ship_hits_land(x, y, state.def) then
				ship.x, ship.y = x, y
				return
			end
		end
	end
	-- Awaryjnie: cofnij po kierunku ruchu.
	knockback_ship(ship, max_r)
end

--- While invulnerable the ship passes through rocks and wrecks, is pushed off land, and is thrown out of a whirl core.
local function resolve_block(state, ship)
	push_out_land(state, ship)
	local in_core, w = hazards.in_core(ship.x, ship.y, state.def)
	if in_core then
		eject_from_whirl(ship, w)
	end
end

--- Whether the ship overlaps a rock (extends invulnerability while passing through).
function M.ship_in_rock(state)
	local ship = state and state.ship
	if not ship then
		return false
	end
	return (hit_circle(ship, state.def.rocks or {}, "rock"))
end

local function emit_watch_hit(state, ship, cause, extra)
	extra = extra or {}
	-- A rock: no knockback; the ship sails through it while invulnerable.
	if cause == "whirl" and extra.whirl then
		eject_from_whirl(ship, extra.whirl)
	elseif cause ~= "rock" then
		resolve_block(state, ship)
	end
	ship.invuln = config.HIT_INVULN or 1.5
	state.events[#state.events + 1] = {
		type = "hit",
		cause = cause or "rock",
		ship = ship,
		x = ship.x,
		y = ship.y,
	}
end

function M.emitters_from_phase(phase, def)
	local left = config.MAST_LEFT
	local right = config.MAST_RIGHT
	if def and def.mast_left and def.mast_right then
		left = def.mast_left
		right = def.mast_right
	end
	return {
		{ x = left.x, y = left.y, phase = 0 },
		{ x = right.x, y = right.y, phase = phase },
	}
end

--- Whether a point is in the passage (port channel or gate corridor).
function M.in_passage(x, y, def)
	if def and def.gate_y then
		return M.through_gate(x, y, def)
	end
	return map.in_channel(x, y)
end

--- Gate crossing (watch): x ≥ GATE_SAVE_X and y inside the opening.
function M.through_gate(x, y, def)
	if not def or not def.gate_y then
		return false
	end
	local half = (def.gate_open or config.MIN_GAP) * 0.5
	local save_x = def.gate_save_x or config.GATE_SAVE_X
	return x >= save_x and math.abs(y - def.gate_y) <= half
end

--- Land blocks a point. A watch with def.land uses the shore pixel mask plus the grid.
function M.blocks_land(x, y, def)
	local land = def and def.land or nil
	if not map.is_land(x, y, land) then
		return false
	end
	if land then
		return true
	end
	if def and def.gate_y then
		-- Fallback for the old watch without a land grid.
		local open_x = config.GATE_LAND_OPEN_X or 390
		if x >= open_x and y >= config.START_Y_MIN - 8 and y <= config.START_Y_MAX + 8 then
			return false
		end
		return true
	end
	return not map.in_channel(x, y)
end

local function land_grid_at(land, tx, ty)
	if not land then
		return map.is_land(tx * map.TILE + 8, ty * map.TILE + 8, nil)
	end
	if tx < 0 or ty < 0 or tx >= map.COLS or ty >= map.ROWS then
		return true
	end
	return land[ty + 1][tx + 1] == 1
end

--- Whether the ship circle can reach land or the shore rim (grid; +1 tile for the rim).
local function ship_near_land_tiles(x, y, r, land)
	local tile = map.TILE
	local x0 = math.floor((x - r) / tile) - 1
	local x1 = math.floor((x + r) / tile) + 1
	local y0 = math.floor((y - r) / tile) - 1
	local y1 = math.floor((y + r) / tile) + 1
	for ty = y0, y1 do
		for tx = x0, x1 do
			if land_grid_at(land, tx, ty) then
				return true
			end
		end
	end
	return false
end

--- Ship vs land: the center plus 8 points on the SHIP_RADIUS circle.
function M.ship_hits_land(x, y, def)
	local land = def and def.land or nil
	local r = config.SHIP_RADIUS
	if not ship_near_land_tiles(x, y, r, land) then
		return false
	end
	if M.blocks_land(x, y, def) then
		return true
	end
	for i = 0, 7 do
		local ang = i * (math.pi * 0.25)
		local px = x + math.cos(ang) * r
		local py = y + math.sin(ang) * r
		if M.blocks_land(px, py, def) then
			return true
		end
	end
	return false
end

--- Water range in column x (first and last non-land).
function M.water_y_range(x, def)
	local land = def and def.land or nil
	local ymin, ymax = nil, nil
	for y = 0, config.WORLD_HEIGHT do
		if not map.is_land(x, y, land) then
			if not ymin then
				ymin = y
			end
			ymax = y
		end
	end
	return ymin or config.WALL_Y_MIN, ymax or config.WALL_Y_MAX
end

--- Vertical span of a reef: shore to shore by default; y_min/y_max clip it (a short wall).
local function wall_y_bounds(wall)
	local water_lo, water_hi = M.water_y_range(wall.x)
	local y_min = wall.y_min
	local y_max = wall.y_max
	if y_min == nil then
		y_min = water_lo
	end
	if y_max == nil then
		y_max = water_hi
	end
	if y_min < water_lo then
		y_min = water_lo
	end
	if y_max > water_hi then
		y_max = water_hi
	end
	return y_min, y_max
end

--- Expand one reef into rocks. gaps.w is the free width for the ship center.
-- The reef closes to the shore (the water); optional y_min/y_max makes a short wall.
function M.expand_wall(wall)
	local rocks = {}
	if not wall or wall.x == nil then
		return rocks
	end
	local x = wall.x
	local r = wall.r or config.WALL_ROCK_R
	local spacing = wall.spacing or config.WALL_SPACING
	local y_min, y_max = wall_y_bounds(wall)
	local gaps = wall.gaps or {}
	local R = r + config.SHIP_RADIUS -- block radius measured from the ship center

	-- Open intervals for the ship center.
	local opens = {}
	for i = 1, #gaps do
		local g = gaps[i]
		local half = (g.w or 0) * 0.5
		opens[#opens + 1] = { g.y - half, g.y + half }
	end
	table.sort(opens, function(a, b)
		return a[1] < b[1]
	end)

	-- Segments to block (the complement of opens inside [y_min, y_max]).
	local segments = {}
	local cursor = y_min
	for i = 1, #opens do
		local lo, hi = opens[i][1], opens[i][2]
		if lo > cursor then
			segments[#segments + 1] = { cursor, math.min(lo, y_max) }
		end
		cursor = math.max(cursor, hi)
	end
	if cursor < y_max then
		segments[#segments + 1] = { cursor, y_max }
	end

	local function add_rock(y)
		rocks[#rocks + 1] = { x = x, y = y, r = r }
	end

	for si = 1, #segments do
		local lo, hi = segments[si][1], segments[si][2]
		if hi > lo + 1e-9 then
			-- lo/hi are the edges of free passages or of the water.
			-- Beside a gap: first rock at lo+R (the ship at lo stays free), last at hi−R.
			-- At the water's edge: a rock on lo / hi so the gap closes.
			local after_gap = lo > y_min + 1e-6
			local before_gap = hi < y_max - 1e-6
			local c0 = after_gap and (lo + R) or lo
			local c1 = before_gap and (hi - R) or hi
			if c1 < c0 then
				add_rock((lo + hi) * 0.5)
			else
				add_rock(c0)
				local y = c0 + spacing
				while y < c1 - 1e-6 do
					add_rock(y)
					y = y + spacing
				end
				if c1 - c0 > 1e-6 then
					add_rock(c1)
				end
			end
		end
	end
	return rocks
end

function M.expand_walls(walls)
	local rocks = {}
	walls = walls or {}
	for i = 1, #walls do
		local wr = M.expand_wall(walls[i])
		for j = 1, #wr do
			rocks[#rocks + 1] = wr[j]
		end
	end
	return rocks
end


function M.prepare_def(def)
	local rocks = {}
	local src = def.rocks or {}
	for i = 1, #src do
		local r = src[i]
		rocks[#rocks + 1] = {
			x = r.x,
			y = r.y,
			r = r.r or 10,
			gate_buoy = r.gate_buoy,
			loose = r.loose,
		}
	end
	local wall_rocks = M.expand_walls(def.walls)
	for i = 1, #wall_rocks do
		rocks[#rocks + 1] = wall_rocks[i]
	end
	local copy = {}
	for k, v in pairs(def) do
		copy[k] = v
	end
	copy.rocks = rocks
	-- Base without fog variants (they are applied on every spawn).
	copy._base_rocks = rocks
	local whirls = {}
	local wp = def.whirlpools or {}
	for i = 1, #wp do
		whirls[#whirls + 1] = wp[i]
	end
	copy._base_whirlpools = whirls
	copy.whirlpools = whirls
	return copy
end

--- Apply fog variants (fog_rocks / fog_whirlpools) from indices or a seed.
function M.apply_fog_variants(state, indices_or_seed)
	local def = state.def
	local fog_rects = def.fog
	local rocks = {}
	local base = def._base_rocks or def.rocks or {}
	for i = 1, #base do
		rocks[#rocks + 1] = base[i]
	end
	local whirls = {}
	local base_w = def._base_whirlpools or {}
	for i = 1, #base_w do
		whirls[#whirls + 1] = base_w[i]
	end

	local fog_rocks_add, fog_whirls_add
	if type(indices_or_seed) == "table" then
		fog_rocks_add, fog_whirls_add = fog.apply_combo(def.fog_rocks, def.fog_whirlpools, indices_or_seed)
	else
		local seed = indices_or_seed or state.variant_seed or 1
		fog_rocks_add = fog.choose_variants(def.fog_rocks, seed)
		fog_whirls_add = fog.choose_variants(def.fog_whirlpools, seed + 100)
	end
	for i = 1, #fog_rocks_add do
		local r = fog_rocks_add[i]
		rocks[#rocks + 1] = { x = r.x, y = r.y, r = r.r or 10, fog_variant = true }
	end
	for i = 1, #fog_whirls_add do
		whirls[#whirls + 1] = fog_whirls_add[i]
	end
	def.rocks = rocks
	def.whirlpools = whirls
	state.fog_variant_rocks = fog_rocks_add
	state.fog_variant_whirls = fog_whirls_add
	return fog_rects
end

local function spawn_ship(state)
	local def = state.def
	-- Before each new ship: roll positions under the fog (old levels with fog_* only) and reset the trail.
	if def.fog and #def.fog > 0 then
		local has_variants = (def.fog_rocks and #def.fog_rocks > 0)
			or (def.fog_whirlpools and #def.fog_whirlpools > 0)
		if has_variants and not def.watch then
			state.variant_seed = (state.variant_seed or 0) + 1
			M.apply_fog_variants(state, state.variant_seed)
			state.events[#state.events + 1] = { type = "hazards_changed" }
		end
		if state.fog then
			fog.clear_trail(state.fog)
		else
			state.fog = fog.new_state(def.fog)
		end
	end

	local starts = def.starts
	local idx = ((state.start_i - 1) % #starts) + 1
	state.start_i = state.start_i + 1
	local y = starts[idx]
	-- Jednorazowy override startu (np. zrzuty): force_start_y.
	if state.force_start_y then
		y = state.force_start_y
		state.force_start_y = nil
	end
	local vx = def.speed or config.SHIP_SPEED
	local color = ((idx - 1) % 5) + 1
	local ship = ship_logic.new(config.SHIP_SPAWN_X, y, vx, { color = color })
	state.ship = ship
	state.phase_of_play = "sail"
	state.events[#state.events + 1] = { type = "spawn", ship = ship }
end

function M.new(def, map_ref, opts)
	opts = opts or {}
	local prepared = M.prepare_def(def)
	local state = {
		def = prepared,
		map = map_ref,
		saved = 0,
		wreck_count = 0,
		wrecks = {},
		start_i = 1,
		ship = nil,
		pause = 0,
		status = "playing",
		message = nil,
		events = {},
		phase_of_play = "idle",
		time = 0,
		death_stats = { whirl = 0, rock = 0, other = 0 },
		variant_seed = opts.variant_seed or 0,
		force_start_y = opts.force_start_y,
		fog = nil,
	}
	if prepared.fog and #prepared.fog > 0 then
		state.fog = fog.new_state(prepared.fog)
	end
	spawn_ship(state)
	return state
end

local function begin_between(state)
	local pause = config.SHIP_PAUSE
	-- The fog returns (FOG_RETURN_TIME) before the next ship sails in.
	if state.fog and state.def.fog and #state.def.fog > 0 then
		fog.begin_return(state.fog)
		local ret = config.FOG_RETURN_TIME or 2
		if ret > pause then
			pause = ret
		end
	end
	state.pause = pause
	state.phase_of_play = "between"
	state.status = "between"
end

local function fail_or_between(state)
	-- Watch: run.lua owns the next ships and the end of the run.
	if state.def and state.def.watch then
		state.status = "wrecked"
		state.phase_of_play = "wrecked"
		return
	end
	if state.wreck_count >= config.MAX_WRECKS then
		state.status = "failed"
		state.message = "3 WRECKS — PRESS R"
		state.phase_of_play = "failed"
		state.events[#state.events + 1] = { type = "failed", wrecks = state.wreck_count }
	else
		begin_between(state)
	end
end

local function on_wreck(state, ship, cause)
	ship_logic.mark_wreck(ship)
	state.wreck_count = state.wreck_count + 1
	-- Sinking in a whirl leaves no wreck obstacle; a rock, shore or buoy does.
	if cause ~= "whirl" then
		state.wrecks[#state.wrecks + 1] = {
			x = ship.x,
			y = ship.y,
			r = config.WRECK_RADIUS,
		}
	end
	state.death_stats = state.death_stats or { whirl = 0, rock = 0, other = 0 }
	local c = cause or "rock"
	if c == "whirl" then
		state.death_stats.whirl = state.death_stats.whirl + 1
	elseif c == "rock" then
		state.death_stats.rock = state.death_stats.rock + 1
	else
		state.death_stats.other = state.death_stats.other + 1
	end
	state.events[#state.events + 1] = { type = "wreck", ship = ship, cause = c }
	fail_or_between(state)
end

--- Sinking in a whirl counts toward the wreck limit, with no sprite and no obstacle.
local function on_whirl_sink(state, ship)
	on_wreck(state, ship, "whirl")
	-- Override the event type (HUD / main pick the sprite from it).
	local ev = state.events[#state.events]
	if ev and ev.type == "wreck" then
		ev.type = "whirl_sink"
	end
end

local function on_saved(state, ship)
	ship_logic.mark_saved(ship)
	state.saved = state.saved + 1
	if state.def and state.def.watch then
		state.status = "gate"
		state.phase_of_play = "gate"
		state.events[#state.events + 1] = {
			type = "gate",
			ship = ship,
			gate_y = state.def.gate_y,
			segment = state.def.segment_n,
		}
		return
	end
	state.events[#state.events + 1] = { type = "saved", ship = ship }
	if state.saved >= state.def.goal then
		state.status = "complete"
		state.message = "LEVEL CLEAR"
		state.phase_of_play = "complete"
		state.events[#state.events + 1] = {
			type = "complete",
			saved = state.saved,
			goal = state.def.goal,
		}
	else
		begin_between(state)
	end
end

function M.update(state, dt, phase)
	state.events = {}
	if state.fog and state.fog.returning then
		fog.update_return(state.fog, dt)
	elseif state.fog and not state.fog.returning then
		fog.update_trail(state.fog, dt)
	end

	if state.status == "failed" or state.status == "complete" then
		if state.ship and (state.ship.state == "wreck" or state.ship.state == "saved") then
			state.ship.timer = state.ship.timer + dt
		end
		return state.events
	end

	if state.status == "between" then
		if state.ship and (state.ship.state == "wreck" or state.ship.state == "saved") then
			state.ship.timer = state.ship.timer + dt
		end
		state.pause = state.pause - dt
		if state.pause <= 0 then
			state.status = "playing"
			spawn_ship(state)
		end
		return state.events
	end

	local ship = state.ship
	if not ship or ship.state ~= "sail" then
		return state.events
	end

	state.time = (state.time or 0) + dt
	-- ship.invuln is touched by run/hull (or set locally on the non-watch hit path).

	local emitters = M.emitters_from_phase(phase or 0, state.def)
	local k = config.WAVE_K
	local rocks = state.def.rocks or {}
	local watch = state.def and state.def.watch

	local in_pass = M.in_passage(ship.x, ship.y, state.def)
	ship_logic.update(ship, dt, emitters, k, in_pass, { def = state.def, t = state.time })

	-- Storm: rain shrinks the reveal; lightning clears under the cloud.
	local storm_def = state.def.storm
	if state.fog then
		state.fog.storm_flash = nil
	end
	if storm_def and state.fog and not state.fog.returning then
		local cx, cy = storm.pos(state.time, storm_def)
		local flash = storm.lightning(state.time, storm_def)
		if flash > 0 then
			local fr = storm_def.r or config.STORM_R or 48
			state.fog.storm_flash = { x = cx, y = cy, r = fr, amount = flash }
			local idx = storm.flash_index(state.time, storm_def)
			if idx and state._storm_flash_marked ~= idx then
				state._storm_flash_marked = idx
				state.events[#state.events + 1] = {
					type = "storm_flash",
					x = cx,
					y = cy,
					r = fr,
					index = idx,
				}
			end

		end
	end

	-- Reveal trail: center ahead of the bow (FOG_REVEAL_AHEAD); rain shrinks r.
	if state.fog and not state.fog.returning then
		local rx, ry = fog.reveal_center(ship.x, ship.y, ship.vx, ship.vy)
		local rr = config.FOG_REVEAL_R
		if storm_def then
			rr = rr * storm.rain_factor(ship.x, ship.y, state.time, storm_def)
		end
		fog.add_reveal(state.fog, rx, ry, rr)
		state.fog.fog_alpha = 1
	end

	local saved = false
	if state.def.gate_y then
		saved = M.through_gate(ship.x, ship.y, state.def)
	else
		saved = in_pass and ship.x >= config.PORT_SAVE_X
	end

	local in_core, whirl = hazards.in_core(ship.x, ship.y, state.def)
	local hit_rock = hit_circle(ship, rocks, "rock")
	local hit_wreck = hit_circle(ship, state.wrecks or {}, "wreck")
	local hit_land = M.ship_hits_land(ship.x, ship.y, state.def)
	local oob = ship.x > config.WORLD_WIDTH + 16 or ship.y < -8 or ship.y > config.WORLD_HEIGHT + 8

	if watch then
		-- Watch: damage → a "hit" event plus knockback; sinking only via M.sink (HP=0 in run).
		local inv = (ship.invuln or 0) > 0
		if hit_land or oob then
			-- Land: run rewinds the ship along the trail; damage only outside invulnerability.
			state.events[#state.events + 1] = { type = "land", x = ship.x, y = ship.y, ship = ship }
		elseif in_core or hit_rock or hit_wreck then
			if inv then
				resolve_block(state, ship)
			else
				local cause = "rock"
				if in_core then
					cause = "whirl"
				elseif hit_land or oob then
					cause = "other"
				end
				emit_watch_hit(state, ship, cause, { whirl = whirl })
			end
		elseif saved then
			on_saved(state, ship)
		end
	elseif in_core then
		on_whirl_sink(state, ship)
	elseif hit_rock or hit_wreck then
		on_wreck(state, ship, "rock")
	elseif hit_land then
		on_wreck(state, ship, "other")
	elseif saved then
		on_saved(state, ship)
	elseif oob then
		on_wreck(state, ship, "other")
	end

	return state.events
end

--- Watch: sink at HP 0 (the existing wreck animation).
function M.sink(state, cause)
	if not state or not state.ship or state.ship.state ~= "sail" then
		return
	end
	on_wreck(state, state.ship, cause or "hull")
	-- The watch does not leave a wreck obstacle behind.
	if state.def and state.def.watch then
		state.wrecks = {}
		local ev = state.events[#state.events]
		if ev and ev.type == "wreck" then
			ev.type = "sink"
		end
	end
end

--- Teleport (tow) onto a trail point.
function M.tow_to(state, x, y)
	if not state or not state.ship then
		return
	end
	local ship = state.ship
	ship.x, ship.y = x, y
	ship.state = "sail"
	ship.invuln = math.max(ship.invuln or 0, 0.4)
	resolve_block(state, ship)
end

--- Whether a point is revealed (outside fog / trail) — the same threshold as the shader.
function M.obstacle_visible(state, x, y)
	if not state.fog or not state.def.fog then
		return true
	end
	local fog_rects = state.def.fog
	return not fog.is_covered(x, y, fog_rects, {
		trail = state.fog.trail,
		reveal_fade = state.fog.reveal_fade,
		fog_rects = fog_rects,
		ship = state.fog.ship,
		storm_flash = state.fog.storm_flash,
	})
end

return M
