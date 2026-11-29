-- Watch segment generator v1. Deterministic in (seed, n, entry_y).
-- Land from templates (game/data/templates.lua): islets, capes, rock groups.

local config = require("game.data.config")
local bot = require("game.logic.bot")
local level = require("game.logic.level")
local map = require("game.data.map")
local templates = require("game.logic.templates")

local M = {}

local COLS = map.COLS or 30
local ROWS = map.ROWS or 17
local TILE = map.TILE or 16

local function diff_for(n)
	local table_ = config.GEN_DIFF or {}
	local best = table_[1]
	for i = 1, #table_ do
		local row = table_[i]
		if n >= row.n then
			best = row
		end
	end
	return best or {
		rocks = 6,
		clusters = 0,
		cluster_size = 2,
		gap = 40,
		gate_spread = 30,
		whirls = 0,
		currents = 0,
		speed = 28,
		rock_r = 9,
		capes = 1,
		islands = 1,
		rock_groups = 1,
	}
end

local function clamp(v, a, b)
	if v < a then
		return a
	end
	if v > b then
		return b
	end
	return v
end

local function mix_seed(seed, n, entry_y, attempt)
	local s = seed % 2147483647
	if s <= 0 then
		s = s + 2147483646
	end
	s = (s + n * 9973 + math.floor(entry_y + 0.5) * 131 + (attempt or 0) * 7919) % 2147483647
	if s <= 0 then
		s = s + 2147483646
	end
	return s
end

local function clear_of_path(x, y, r, entry_y, gate_y, gap)
	local x0, y0 = config.SHIP_SPAWN_X, entry_y
	local x1 = config.GATE_X
	local y1 = gate_y
	local dx, dy = x1 - x0, y1 - y0
	local len2 = dx * dx + dy * dy
	local t = 0
	if len2 > 1 then
		t = ((x - x0) * dx + (y - y0) * dy) / len2
		if t < 0 then
			t = 0
		elseif t > 1 then
			t = 1
		end
	end
	local px, py = x0 + dx * t, y0 + dy * t
	local ddx, ddy = x - px, y - py
	local dist = math.sqrt(ddx * ddx + ddy * ddy)
	local frac = config.GEN_PATH_KEEPOUT or 0.32
	local keepout = (gap or 36) * frac + (r or 8) * 0.6
	return dist < keepout
end

local function new_land_grid()
	local land = {}
	for y = 1, ROWS do
		land[y] = {}
		for x = 1, COLS do
			land[y][x] = 0
		end
	end
	return land
end

local function set_land(land, tx, ty, v)
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then
		return
	end
	land[ty + 1][tx + 1] = v and 1 or 0
end

local function get_land(land, tx, ty)
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then
		return 0
	end
	return land[ty + 1][tx + 1]
end

local function fill_base_land(land)
	local land_cols = config.GATE_LAND_COLS or 3
	local x0 = COLS - land_cols
	for y = 0, 1 do
		for x = 0, COLS - 1 do
			set_land(land, x, y, true)
		end
	end
	for y = ROWS - 2, ROWS - 1 do
		for x = 0, COLS - 1 do
			set_land(land, x, y, true)
		end
	end
	for y = 2, ROWS - 3 do
		for x = x0, COLS - 1 do
			set_land(land, x, y, true)
		end
	end
	return x0
end

local function cut_strait(land, gate_y_hint, land_x0)
	local pass_h = config.GATE_PASS_TILES or 2
	local ty_mid = math.floor(gate_y_hint / TILE)
	local ty0 = ty_mid - math.floor((pass_h - 1) / 2)
	ty0 = clamp(ty0, 2, ROWS - 3 - pass_h)
	local ty1 = ty0 + pass_h - 1

	for y = ty0, ty1 do
		for x = land_x0, COLS - 1 do
			set_land(land, x, y, false)
		end
	end

	local gate_y = (ty0 + ty1 + 1) * TILE * 0.5
	local mast_tx = land_x0 + math.floor((COLS - 1 - land_x0) * 0.5)
	local mast_left = { x = mast_tx * TILE + TILE * 0.5, y = (ty0 - 1) * TILE + TILE * 0.5 }
	local mast_right = { x = mast_tx * TILE + TILE * 0.5, y = (ty1 + 1) * TILE + TILE * 0.5 }
	set_land(land, mast_tx, ty0 - 1, true)
	set_land(land, mast_tx, ty1 + 1, true)

	local gate_open = pass_h * TILE
	return gate_y, gate_open, mast_left, mast_right, ty0, ty1
end

local function tile_on_path(tx, ty, entry_y, gate_y, gap)
	local wx = tx * TILE + TILE * 0.5
	local wy = ty * TILE + TILE * 0.5
	return clear_of_path(wx, wy, TILE * 0.6, entry_y, gate_y, gap)
end

local function pick_weighted(rng, list)
	if #list < 1 then
		return nil
	end
	local sum = 0
	for i = 1, #list do
		sum = sum + (list[i].weight or 1)
	end
	local r = rng:next() * sum
	local acc = 0
	for i = 1, #list do
		acc = acc + (list[i].weight or 1)
		if r <= acc then
			return list[i]
		end
	end
	return list[#list]
end

local function template_oy(kind, h)
	if kind == "cape_top" then
		-- row 1 ASCII at shore y=ROWS-2 → ty_top = ROWS-3; oy = ty_bottom
		return (ROWS - 2) - h
	elseif kind == "cape_bottom" then
		return 2
	end
	return nil
end

--- Whether a template rectangle (with margin) is free. Returns ok, ox, oy.
local function can_stamp(land, tmpl, ox, oy, opts)
	opts = opts or {}
	local margin = opts.margin or config.GEN_TEMPLATE_MARGIN or 1
	local entry_y, gate_y, gap = opts.entry_y, opts.gate_y, opts.gap
	local land_x0 = opts.land_x0
	local kind = tmpl.kind
	local fixed = template_oy(kind, tmpl.h)
	if fixed then
		oy = fixed
	end
	if oy < 2 or oy + tmpl.h - 1 > ROWS - 3 then
		return false
	end
	if ox < 2 or ox + tmpl.w - 1 >= land_x0 - 1 then
		return false
	end

	for r = 1, tmpl.h do
		for c = 1, tmpl.w do
			local ch = tmpl.cells[r][c]
			local tx = ox + c - 1
			local ty = oy + (tmpl.h - r)
			if templates.is_land_char(ch) or templates.is_rock_char(ch) then
				if tile_on_path(tx, ty, entry_y, gate_y, gap) then
					return false
				end
				if get_land(land, tx, ty) == 1 then
					return false
				end
			end
		end
	end

	-- Margines water around bbox; at cyplach shore (y≤1 / y≥ROWS-2) wolno borders.
	local x0 = ox - margin
	local x1 = ox + tmpl.w - 1 + margin
	local y0 = oy - margin
	local y1 = oy + tmpl.h - 1 + margin
	for ty = y0, y1 do
		for tx = x0, x1 do
			if tx >= 0 and ty >= 0 and tx < COLS and ty < ROWS then
				local inside = tx >= ox and tx < ox + tmpl.w and ty >= oy and ty < oy + tmpl.h
				if not inside and get_land(land, tx, ty) == 1 then
					local shore_ok = (kind == "cape_top" and ty >= ROWS - 2)
						or (kind == "cape_bottom" and ty <= 1)
						or (tx >= land_x0)
					if not shore_ok then
						return false
					end
				end
			end
		end
	end
	return true, ox, oy
end

local function stamp_template(land, tmpl, ox, oy, state)
	local island = tmpl.kind == "island"
	for r = 1, tmpl.h do
		for c = 1, tmpl.w do
			local ch = tmpl.cells[r][c]
			local tx = ox + c - 1
			local ty = oy + (tmpl.h - r)
			local wx = tx * TILE + TILE * 0.5
			local wy = ty * TILE + TILE * 0.5
			if templates.is_land_char(ch) then
				set_land(land, tx, ty, true)
				if island then
					state.island_cells[ty * 100 + tx] = true
				end
				state.deco[ty * 100 + tx] = ch
				if templates.is_building_char(ch) then
					state.buildings[#state.buildings + 1] = {
						x = wx,
						y = wy,
						tx = tx,
						ty = ty,
						kind = ch,
					}
				end
			elseif templates.is_rock_char(ch) then
				state.rocks[#state.rocks + 1] = {
					x = wx,
					y = wy,
					r = config.WALL_ROCK_R or 9,
					y_off = config.ROCK_Y_OFFSET or -2,
				}
			end
		end
	end
	state.placed[#state.placed + 1] = { id = tmpl.id, kind = tmpl.kind, ox = ox, oy = oy, w = tmpl.w, h = tmpl.h }
end

local function try_place_kind(land, rng, kind, n, density, state, ctx)
	local want = math.max(0, math.floor((n or 0) * density + 0.5))
	local pool = templates.by_kind(kind, ctx.segment_n)
	if #pool < 1 then
		return 0
	end
	local placed = 0
	for _ = 1, want do
		local ok = false
		for _try = 1, 14 do
			local tmpl = pick_weighted(rng, pool)
			if not tmpl then
				break
			end
			local ox, oy
			if kind == "cape_top" or kind == "cape_bottom" then
				ox = rng:int(3, math.max(3, ctx.land_x0 - tmpl.w - 3))
				oy = 0 -- can_stamp ustawi
			else
				ox = rng:int(4, math.max(4, ctx.land_x0 - tmpl.w - 4))
				oy = rng:int(3, math.max(3, ROWS - 4 - tmpl.h))
			end
			local can, fox, foy = can_stamp(land, tmpl, ox, oy, {
				margin = config.GEN_TEMPLATE_MARGIN or 1,
				entry_y = ctx.entry_y,
				gate_y = ctx.gate_y,
				gap = ctx.gap,
				land_x0 = ctx.land_x0,
			})
			if can then
				stamp_template(land, tmpl, fox, foy, state)
				placed = placed + 1
				ok = true
				break
			end
		end
		if not ok then
			break
		end
	end
	return placed
end

--- Whether circle (wx, wy, radius_px) overlaps any land tile (AABB).
local function land_near(land, wx, wy, radius_px)
	local r = radius_px or config.GEN_HAZARD_LAND_MARGIN or 16
	if r < 0 then
		r = 0
	end
	local x0 = math.floor((wx - r) / TILE)
	local x1 = math.floor((wx + r) / TILE)
	local y0 = math.floor((wy - r) / TILE)
	local y1 = math.floor((wy + r) / TILE)
	local r2 = r * r
	for ty = y0, y1 do
		for tx = x0, x1 do
			if get_land(land, tx, ty) == 1 then
				local left = tx * TILE
				local right = left + TILE
				local bottom = ty * TILE
				local top = bottom + TILE
				local cx = wx
				if cx < left then
					cx = left
				elseif cx > right then
					cx = right
				end
				local cy = wy
				if cy < bottom then
					cy = bottom
				elseif cy > top then
					cy = top
				end
				local dx, dy = wx - cx, wy - cy
				if dx * dx + dy * dy <= r2 then
					return true
				end
			end
		end
	end
	return false
end

local function add_loose_rock(rocks, land, x, y, r, entry_y, gate_y, gap, land_x0)
	x = clamp(x, 48, land_x0 * TILE - 20)
	y = clamp(y, config.START_Y_MIN + 4, config.START_Y_MAX - 4)
	r = r or 8
	if clear_of_path(x, y, r, entry_y, gate_y, gap) then
		return false
	end
	if get_land(land, math.floor(x / TILE), math.floor(y / TILE)) == 1 then
		return false
	end
	-- Approach to the strait: band before the gate kept free of rocks (sail in without a slalom).
	local ax0 = land_x0 * TILE - (config.GATE_APPROACH_LEN or 64)
	if x + r >= ax0 then
		local ry = y + (config.ROCK_Y_OFFSET or -2)
		if math.abs(ry - gate_y) < (config.GATE_APPROACH_HALF or 20) + r then
			return false
		end
	end
	-- Whole radius rocks + ~1 tile from land.
	local margin = (config.GEN_HAZARD_LAND_MARGIN or 16) + r
	if land_near(land, x, y, margin) then
		return false
	end
	rocks[#rocks + 1] = {
		x = x,
		y = y,
		r = r,
		loose = true,
		y_off = config.ROCK_Y_OFFSET or -2,
	}
	return true
end

--- A raw segment (no bot validation).
function M.segment_raw(seed, n, entry_y, opts)
	opts = opts or {}
	local attempt = opts.attempt or 0
	local density = opts.density or 1
	entry_y = clamp(entry_y or 135, config.START_Y_MIN, config.START_Y_MAX)
	local d = diff_for(n)
	local rng = bot.rng_new(mix_seed(seed, n, entry_y, attempt))

	local spread = d.gate_spread or 30
	local gate_y_hint = clamp(entry_y + rng:range(-spread, spread), config.START_Y_MIN + 10, config.START_Y_MAX - 10)
	local gap = d.gap or 36
	gap = gap - math.min(8, math.floor((n - 1) * 0.35))
	gap = math.max(config.MIN_GAP, gap)

	local land = new_land_grid()
	local land_x0 = fill_base_land(land)
	local gate_y, gate_open, mast_left, mast_right = cut_strait(land, gate_y_hint, land_x0)

	local state = {
		island_cells = {},
		deco = {},
		buildings = {},
		rocks = {},
		placed = {},
	}
	local ctx = {
		segment_n = n,
		entry_y = entry_y,
		gate_y = gate_y,
		gap = gap,
		land_x0 = land_x0,
	}

	try_place_kind(land, rng, "island", d.islands or 1, density, state, ctx)
	try_place_kind(land, rng, "cape_top", math.ceil((d.capes or 1) * 0.5), density, state, ctx)
	try_place_kind(land, rng, "cape_bottom", math.floor((d.capes or 1) * 0.5 + 0.5), density, state, ctx)
	try_place_kind(land, rng, "rocks", d.rock_groups or 1, density, state, ctx)

	local rocks = state.rocks
	local rock_r = d.rock_r or 8
	local n_rocks = math.max(0, math.floor((d.rocks or 6) * density + 0.5))
	for _ = 1, n_rocks do
		for _try = 1, 10 do
			local x = rng:range(70, land_x0 * TILE - 24)
			local y = rng:range(config.START_Y_MIN + 8, config.START_Y_MAX - 8)
			if add_loose_rock(rocks, land, x, y, rock_r, entry_y, gate_y, gap, land_x0) then
				break
			end
		end
	end

	local n_clusters = math.max(0, math.floor((d.clusters or 0) * density + 0.5))
	local csize = d.cluster_size or 2
	local land_px = land_x0 * TILE
	for _ = 1, n_clusters do
		local cx = rng:range(90, land_px - 40)
		local cy = rng:range(config.START_Y_MIN + 16, config.START_Y_MAX - 16)
		if clear_of_path(cx, cy, 14, entry_y, gate_y, gap) or land_near(land, cx, cy, 16) then
			cy = clamp(cy + (cy >= entry_y and 28 or -28), config.START_Y_MIN + 16, config.START_Y_MAX - 16)
		end
		local k = rng:int(2, math.max(2, csize))
		for _j = 1, k do
			local ang = rng:range(0, math.pi * 2)
			local rad = rng:range(8, 16)
			add_loose_rock(rocks, land, cx + math.cos(ang) * rad, cy + math.sin(ang) * rad, rock_r, entry_y, gate_y, gap, land_x0)
		end
	end

	local whirlpools = {}
	local n_wh = math.max(0, math.floor((d.whirls or 0) * density + 0.5))
	local whirl_R = (config.WHIRL_R or 36) * 0.85
	local whirl_land_r = whirl_R + (config.GEN_HAZARD_LAND_MARGIN or 16)
	local whirl_sep = config.GEN_WHIRL_SEP or 16
	local rock_whirl_m = config.GEN_ROCK_WHIRL_MARGIN or 8
	local function whirl_clear(x, y, R)
		for i = 1, #whirlpools do
			local w = whirlpools[i]
			local need = (w.R or R) + R + whirl_sep
			local dx, dy = w.x - x, w.y - y
			if dx * dx + dy * dy < need * need then
				return false
			end
		end
		for i = 1, #rocks do
			local r = rocks[i]
			if r.loose then
				local need = R + (r.r or 8) + rock_whirl_m
				local dx, dy = r.x - x, r.y - y
				if dx * dx + dy * dy < need * need then
					return false
				end
			end
		end
		return true
	end
	if n >= 4 then
		for _ = 1, n_wh do
			for _try = 1, 24 do
				local x = rng:range(120, land_px - 50)
				local y = rng:range(config.START_Y_MIN + 24, config.START_Y_MAX - 24)
				-- Whole radius whirl + margines — not only center; gap from whirls i loose rocks.
				if not clear_of_path(x, y, whirl_R, entry_y, gate_y, gap + 4)
					and get_land(land, math.floor(x / TILE), math.floor(y / TILE)) == 0
					and not land_near(land, x, y, whirl_land_r)
					and whirl_clear(x, y, whirl_R)
				then
					whirlpools[#whirlpools + 1] = {
						x = x,
						y = y,
						R = whirl_R,
						core = config.WHIRL_CORE,
						pull = config.WHIRL_PULL,
					}
					break
				end
			end
		end
	end

	-- Remove loose rocks, which arrived w whirl (klastry / order).
	do
		local kept = {}
		for i = 1, #rocks do
			local r = rocks[i]
			local ok = true
			if r.loose then
				for j = 1, #whirlpools do
					local w = whirlpools[j]
					local need = (w.R or whirl_R) + (r.r or 8) + rock_whirl_m
					local dx, dy = r.x - w.x, r.y - w.y
					if dx * dx + dy * dy < need * need then
						ok = false
						break
					end
				end
			end
			if ok then
				kept[#kept + 1] = r
			end
		end
		rocks = kept
	end

	local currents = {}
	local n_cu = math.max(0, math.floor((d.currents or 0) * density + 0.5))
	if n >= 7 then
		for _ = 1, n_cu do
			local x1 = rng:range(140, 260)
			local w = (config.CURRENT_ZONE_WIDTH or 70) * 0.85
			local x2 = x1 + w
			local vy = (rng:next() < 0.5) and -(config.CURRENT_ZONE_VY or 30) or (config.CURRENT_ZONE_VY or 30)
			currents[#currents + 1] = { x1 = x1, x2 = x2, vy = vy }
		end
	end

	local entry_w = config.FOG_ENTRY_W or 40
	local land_left_x = land_x0 * TILE
	local fog = {
		{
			x1 = entry_w,
			x2 = land_left_x,
			y1 = config.START_Y_MIN - 4,
			y2 = config.START_Y_MAX + 4,
		},
	}

	return {
		id = n,
		name = string.format("Seg-%d", n),
		watch = true,
		segment_n = n,
		seed = seed,
		entry_y = entry_y,
		gate_y = gate_y,
		gate_open = gate_open,
		gate_save_x = config.GATE_SAVE_X,
		mast_left = mast_left,
		mast_right = mast_right,
		land = land,
		island_cells = state.island_cells,
		deco_chars = state.deco,
		buildings = state.buildings,
		templates_placed = state.placed,
		islands_placed = #state.placed,
		land_x0 = land_x0,
		goal = 999,
		speed = d.speed or config.SHIP_SPEED,
		starts = { entry_y },
		rocks = rocks,
		walls = {},
		whirlpools = whirlpools,
		currents = currents,
		fog = fog,
		tree_seed = mix_seed(seed, n, entry_y, attempt + 1000),
	}
end

local function density_for_attempt(attempt, max_att, relax)
	if attempt >= math.floor(max_att * 0.55) then
		return relax * relax
	end
	if attempt >= math.floor(max_att * 0.3) then
		return relax
	end
	return 1
end

function M.begin_job(seed, n, entry_y, opts)
	opts = opts or {}
	return {
		seed = seed,
		n = n,
		entry_y = entry_y or 135,
		attempt = 0,
		max_attempts = opts.max_attempts or config.GEN_MAX_ATTEMPTS or 16,
		relax = opts.density_relax or config.GEN_DENSITY_RELAX or 0.65,
		t0 = os.clock(),
		accepted_first = false,
	}
end

function M.step_job(job)
	if not job then
		return true, nil, { ok = false }
	end
	local max_att = job.max_attempts
	local density = density_for_attempt(job.attempt, max_att, job.relax)
	local def = M.segment_raw(job.seed, job.n, job.entry_y, { attempt = job.attempt, density = density })
	local prepared = level.prepare_def(def)
	local ok = bot.can_clear(prepared, job.entry_y, { fast = true })
	job.attempt = job.attempt + 1
	if ok then
		local ms = (os.clock() - job.t0) * 1000
		return true, prepared, {
			ok = true,
			attempts = job.attempt,
			accepted_first = (job.attempt == 1),
			gen_ms = ms,
			density = density,
		}
	end
	if job.attempt >= max_att then
		def = M.segment_raw(job.seed, job.n, job.entry_y, { attempt = max_att + 3, density = 0.2 })
		prepared = level.prepare_def(def)
		ok = bot.can_clear(prepared, job.entry_y, { fast = true })
		local ms = (os.clock() - job.t0) * 1000
		return true, prepared, {
			ok = ok and true or false,
			attempts = job.attempt + 1,
			accepted_first = false,
			gen_ms = ms,
			density = 0.2,
		}
	end
	return false, nil, nil
end

function M.segment(seed, n, entry_y, opts)
	local job = M.begin_job(seed, n, entry_y, opts)
	while true do
		local done, def, meta = M.step_job(job)
		if done then
			return def, meta
		end
	end
end

M.diff_for = diff_for
M.mix_seed = mix_seed
M.COLS = COLS
M.ROWS = ROWS
M.land_near = land_near

return M
