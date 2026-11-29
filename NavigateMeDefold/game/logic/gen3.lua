-- Segment generator v3: hand-authored coast motifs. See docs/GENERATOR.md.
-- Same interface as gen: segment_raw / segment / begin_job / step_job.

local config = require("game.data.config")
local storm_mod = require("game.logic.storm")
local bot = require("game.logic.bot")
local level = require("game.logic.level")
local map = require("game.data.map")
local autotile = require("game.logic.autotile")

-- Frame slicing: step_job resumes a coroutine that yields once a slice
-- exceeds GEN3_SLICE_MS. The result matches the synchronous path.
local slice = { active = false, t0 = 0, ms = 4 }

local function maybe_yield()
	if slice.active and (os.clock() - slice.t0) * 1000 >= slice.ms then
		coroutine.yield()
	end
end
bot.yield_hook = maybe_yield

local motifs_data = require("game.data.motifs")

local M = {}

local COLS = map.COLS or 30
local ROWS = map.ROWS or 17
local TILE = map.TILE or 16
local MOTIF_COLS = COLS - (config.GATE_LAND_COLS or 3) -- 27
local LAND_CH = { ["#"] = true, H = true, B = true, T = true, ["="] = true }
local BUILD_CH = { H = true, B = true }

local LAYOUTS = {
	{ 9, 18 },
	{ 18, 9 },
	{ 9, 9, 9 },
}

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

local function table_lookup(rows, n, key, default)
	local best = rows and rows[1]
	for i = 1, #(rows or {}) do
		local row = rows[i]
		if n >= row.n then
			best = row
		end
	end
	if not best then
		return default
	end
	return best[key] or default
end

local function speed_for(n)
	return table_lookup(config.GEN3_SPEED, n, "speed", config.SHIP_SPEED or 28)
end

local function is_breath(n)
	local list = config.GEN3_BREATH_NS or { 3, 5, 8, 11, 14 }
	for i = 1, #list do
		if list[i] == n then
			return true
		end
	end
	local last = list[#list] or 14
	if n > last and (n - last) % 3 == 0 then
		return true
	end
	return false
end

local function budget(n)
	local base = config.GEN3_BUDGET_BASE or 1.0
	local slope = config.GEN3_BUDGET_SLOPE or 0.35
	local cap = config.GEN3_BUDGET_CAP or 5.0
	return math.min(cap, base + slope * (n - 1))
end

--- Obstacle budget: grows with no cap, lower on a breath segment (sawtooth).
local function obst_budget(n)
	local base = config.GEN3_OBST_BASE or 0.0
	local slope = config.GEN3_OBST_SLOPE or 0.28
	local B = base + slope * (n - 1)
	if n >= (config.GEN3_OBST_BOOST_FROM or 1e9) then
		B = B + (config.GEN3_OBST_BOOST or 0)
	end
	if is_breath(n) then
		B = B * (config.GEN3_OBST_BREATH_FACTOR or 0.35)
	end
	return B
end

local function force_trap_needed(opts)
	opts = opts or {}
	if opts.force_trap ~= nil then
		return opts.force_trap == true
	end
	local since = opts.since_trap or 0
	local every = config.GEN3_TRAP_EVERY or 4
	return since >= every - 1
end

--- Motif row (0 = top of the screen) ↔ land ty (0 = bottom of the world).
local function motif_row_to_ty(r)
	return ROWS - 1 - r
end

local function ty_to_motif_row(ty)
	return ROWS - 1 - ty
end

local function entry_to_motif_row(entry_y)
	local ty = clamp(math.floor(entry_y / TILE), 0, ROWS - 1)
	return ty_to_motif_row(ty)
end

local function is_land_ch(ch)
	return LAND_CH[ch] == true
end

local function ports_of_grid(grid, col)
	local out = {}
	local start = nil
	local w = #grid[1]
	col = clamp(col, 1, w)
	for r = 0, ROWS do
		local water = r < ROWS and not is_land_ch(grid[r + 1]:sub(col, col))
		if water and start == nil then
			start = r
		end
		if not water and start ~= nil then
			out[#out + 1] = { start, r - 1 }
			start = nil
		end
	end
	return out
end

local function flip_grid(grid)
	local out = {}
	for i = #grid, 1, -1 do
		out[#out + 1] = grid[i]
	end
	return out
end

local function covers(port_list, a, b)
	for i = 1, #port_list do
		local p = port_list[i]
		if p[1] <= a and b <= p[2] then
			return true
		end
	end
	return false
end

local function overlap(pa, pb)
	local best = 0
	for i = 1, #pa do
		for j = 1, #pb do
			local o = math.min(pa[i][2], pb[j][2]) - math.max(pa[i][1], pb[j][1]) + 1
			if o > best then
				best = o
			end
		end
	end
	return best
end

-- Motif variants with ports counted once (0 = no flip, 1 = vertical flip).
local VARIANTS = {} -- [motif_i][flip01] = { grid, ports_L, ports_R, motif, flip }
local BY_W = {} -- [w] = variants (both flips, when allowed)

do
	for i = 1, #motifs_data do
		local m = motifs_data[i]
		local flips = { false }
		if (m.flip or ""):find("v", 1, true) then
			flips[2] = true
		end
		VARIANTS[i] = {}
		BY_W[m.w] = BY_W[m.w] or {}
		for _, fl in ipairs(flips) do
			local g = fl and flip_grid(m.grid) or m.grid
			local v = {
				motif = m,
				flip = fl,
				grid = g,
				ports_L = ports_of_grid(g, 1),
				ports_R = ports_of_grid(g, m.w),
			}
			VARIANTS[i][fl and 1 or 0] = v
			BY_W[m.w][#BY_W[m.w] + 1] = v
		end
	end
end

local MOTIFS = motifs_data

local KIND_BY_NAME = {}
for i = 1, #motifs_data do
	KIND_BY_NAME[motifs_data[i].name] = motifs_data[i].kind
end

-- Preallocated 30×17 grids (0-index motif columns/rows).
local WATER = {}
local VALID = {}
local FWD = {}
local BWD = {}
local CCOST = {} -- comfort: columns since the last row change, from the entrance
local TRAP = {}
for x = 0, COLS - 1 do
	WATER[x] = {}
	VALID[x] = {}
	FWD[x] = {}
	BWD[x] = {}
	CCOST[x] = {}
	TRAP[x] = false
	for y = 0, ROWS - 1 do
		WATER[x][y] = false
		VALID[x][y] = false
		FWD[x][y] = false
		BWD[x][y] = false
		CCOST[x][y] = 9999
	end
end

local function gate_row_min()
	return config.GEN3_GATE_ROW_MIN or 4
end

local function gate_row_max()
	return config.GEN3_GATE_ROW_MAX or 12
end

--- Whether recent already holds a dead bay (diagnostics / compatibility).
local function recent_blocks_trap(recent)
	local gap = config.GEN3_TRAP_GAP or 2
	if not recent or gap <= 1 then
		return false
	end
	local look = math.min(#recent, gap - 1)
	for i = #recent - look + 1, #recent do
		local set = recent[i]
		if set then
			for name, _ in pairs(set) do
				if KIND_BY_NAME[name] == "deadbay" then
					return true
				end
			end
		end
	end
	return false
end

--- Trap block: opts.prev_trap (separate from recent, so it survives relax) or recent.
local function should_block_trap(opts)
	opts = opts or {}
	if opts.block_trap ~= nil then
		return opts.block_trap == true
	end
	if opts.prev_trap ~= nil then
		return opts.prev_trap == true
	end
	return recent_blocks_trap(opts.recent)
end

local function def_has_trap(def)
	if not def or not def.motifs then
		return false
	end
	for i = 1, #def.motifs do
		if KIND_BY_NAME[def.motifs[i]] == "deadbay" then
			return true
		end
	end
	return false
end

--- A comfortable cell has GEN3_COMFORT_WATER_ROWS of water stacked (default 3: y-1, y, y+1).
--- VALID stays a 1:1 overlay (2 tiles); this check uses a thicker band.
local function comfort_cell_ok(x, y)
	local band = config.GEN3_COMFORT_WATER_ROWS or 3
	local half = math.floor((band - 1) / 2)
	local wx = WATER[x]
	if not wx or not wx[y] then
		return false
	end
	for d = -half, half do
		local yy = y + d
		if yy < 0 or yy >= ROWS or not wx[yy] then
			return false
		end
	end
	return true
end

--- Local comfort: a 1-row change at most every GEN3_COMFORT_COLS columns, and the first
--- only after GEN3_COMFORT_START_COLS columns from the entrance (player reaction time).
--- The path may only step on cells with GEN3_COMFORT_WATER_ROWS of water.
--- CCOST[x][y] = columns since the last row change (higher = more freedom), NONE = no path.
local function comfort_reaches_gate(entry_row, gate)
	local k = config.GEN3_COMFORT_COLS or 2
	local start_cols = config.GEN3_COMFORT_START_COLS or 3
	local NONE = -9999
	for x = 0, COLS - 1 do
		local cx = CCOST[x]
		for y = 0, ROWS - 1 do
			cx[y] = NONE
		end
	end
	if entry_row < 0 or entry_row >= ROWS or not comfort_cell_ok(0, entry_row) then
		return false
	end
	-- A negative counter at the start delays the first row change until column start_cols.
	CCOST[0][entry_row] = k - start_cols
	for x = 1, COLS - 1 do
		local cx, cprev = CCOST[x], CCOST[x - 1]
		for y = 0, ROWS - 1 do
			if comfort_cell_ok(x, y) then
				local best = NONE
				-- same row: the counter grows (capped at k - 1)
				if cprev[y] > NONE then
					best = math.min(cprev[y] + 1, k - 1)
				end
				-- a 1-row change only after k columns since the previous one
				for dy = -1, 1, 2 do
					local py = y - dy
					if py >= 0 and py < ROWS and cprev[py] > NONE and cprev[py] >= k - 1 and best < 0 then
						best = 0
					end
				end
				cx[y] = best
			end
		end
	end
	local last = CCOST[COLS - 1]
	for g = gate - 1, gate + 1 do
		if g >= 0 and g < ROWS and last[g] > NONE then
			return true
		end
	end
	return false
end

-- Profil (ms) ostatniego segment(): ports / reach / bot
M._prof = { ports = 0, reach = 0, bot = 0 }

local function reach_scratch()
	-- WATER is already filled. Writes VALID/FWD/BWD (preallocated).
	for x = 0, COLS - 1 do
		local wx = WATER[x]
		local vx = VALID[x]
		for y = 0, ROWS - 1 do
			local w = wx[y]
			local up = y > 0 and wx[y - 1]
			local dn = y < ROWS - 1 and wx[y + 1]
			vx[y] = w and (up or dn)
			FWD[x][y] = false
			BWD[x][y] = false
		end
	end
	for y = 0, ROWS - 1 do
		FWD[0][y] = VALID[0][y]
		BWD[COLS - 1][y] = VALID[COLS - 1][y]
	end
	for x = 1, COLS - 1 do
		local vx, fx, fprev = VALID[x], FWD[x], FWD[x - 1]
		for y = 0, ROWS - 1 do
			if vx[y] then
				fx[y] = fprev[y] or (y > 0 and fprev[y - 1]) or (y < ROWS - 1 and fprev[y + 1]) or false
			end
		end
	end
	for x = COLS - 2, 0, -1 do
		local vx, bx, bnext = VALID[x], BWD[x], BWD[x + 1]
		for y = 0, ROWS - 1 do
			if vx[y] then
				bx[y] = bnext[y] or (y > 0 and bnext[y - 1]) or (y < ROWS - 1 and bnext[y + 1]) or false
			end
		end
	end
end

local function copy_bool_grid(src)
	local out = {}
	for x = 0, COLS - 1 do
		local col = {}
		local s = src[x]
		for y = 0, ROWS - 1 do
			col[y] = s[y]
		end
		out[x] = col
	end
	return out
end

local function new_land_grid(fill)
	local land = {}
	local v = fill and 1 or 0
	for y = 1, ROWS do
		land[y] = {}
		for x = 1, COLS do
			land[y][x] = v
		end
	end
	return land
end

-- Test / dump compatibility: ports(grid, col) still works.
local function ports(grid, col)
	return ports_of_grid(grid, col)
end

local function reach(rows)
	-- Legacy: fill WATER from row strings, then scratch.
	for r = 0, ROWS - 1 do
		local row = rows[r + 1]
		for x = 0, COLS - 1 do
			WATER[x][r] = not is_land_ch(row:sub(x + 1, x + 1))
		end
	end
	reach_scratch()
	return copy_bool_grid(FWD), copy_bool_grid(BWD)
end

local function set_land(land, tx, ty, on)
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then
		return
	end
	land[ty + 1][tx + 1] = on and 1 or 0
	autotile.invalidate(land)
end

local function plan_strait(gate_y_hint, land_x0)
	local pass_h = config.GATE_PASS_TILES or 3
	local ty_mid = math.floor(gate_y_hint / TILE)
	local ty0 = ty_mid - math.floor((pass_h - 1) / 2)
	ty0 = clamp(ty0, 2, ROWS - 3 - pass_h)
	local ty1 = ty0 + pass_h - 1
	local gate_y = (ty0 + ty1 + 1) * TILE * 0.5
	local mast_tx = land_x0 + math.floor((COLS - 1 - land_x0) * 0.5)
	local mast_left = { x = mast_tx * TILE + TILE * 0.5, y = (ty0 - 1) * TILE + TILE * 0.5 }
	local mast_right = { x = mast_tx * TILE + TILE * 0.5, y = (ty1 + 1) * TILE + TILE * 0.5 }
	local gate_open = pass_h * TILE
	return gate_y, gate_open, mast_left, mast_right, ty0, ty1, mast_tx
end

local function cut_strait(land, gate_y_hint, land_x0)
	local gate_y, gate_open, mast_left, mast_right, ty0, ty1, mast_tx = plan_strait(gate_y_hint, land_x0)
	for y = ty0, ty1 do
		for x = land_x0, COLS - 1 do
			set_land(land, x, y, false)
		end
	end
	set_land(land, mast_tx, ty0 - 1, true)
	set_land(land, mast_tx, ty1 + 1, true)
	return gate_y, gate_open, mast_left, mast_right, ty0, ty1
end

--- Calm approach to the strait: a water band before land_x0, coast shape left alone.
local function ensure_gate_approach(land, gate_y, land_x0)
	local approach_len = config.GATE_APPROACH_LEN or 64
	local approach_half = (config.GATE_APPROACH_HALF or 20) + (config.GATE_TEST_SLACK or 6) + 2
	local x0 = land_x0 * TILE - approach_len
	for ty = 0, ROWS - 1 do
		for tx = 0, COLS - 1 do
			local wx = tx * TILE + TILE * 0.5
			local wy = ty * TILE + TILE * 0.5
			if wx >= x0 and tx < land_x0 and math.abs(wy - gate_y) <= approach_half then
				set_land(land, tx, ty, false)
			end
		end
	end
end

local function pick_layout(rng)
	return LAYOUTS[rng:int(1, #LAYOUTS)]
end

local function pick_variant(pool, rng, used, name_set)
	local hard = config.GEN3_USE_HARD_CAP or 6
	-- Weight falls as used grows; once used is tracked, a motif at the hard cap weighs 0.
	local weights = {}
	local sum = 0
	for i = 1, #pool do
		local name = pool[i].motif.name
		local w = 0
		if not name_set[name] then
			local u = (used and used[name]) or 0
			if used and u >= hard then
				w = 0.12 -- rare; zero emptied the pool and forced a fallback
			else
				w = math.max(1, (hard + 1) - u)
			end
		end
		weights[i] = w
		sum = sum + w
	end
	if sum <= 0 then
		-- Everything is capped or taken: pick uniformly (relax / no alternative).
		return pool[rng:int(1, #pool)]
	end
	local r = rng:next() * sum
	for i = 1, #pool do
		r = r - weights[i]
		if r <= 0 then
			return pool[i]
		end
	end
	return pool[#pool]
end

local function pick_deadbay_variant(pool, rng, used, name_set)
	local dead = {}
	for i = 1, #pool do
		local v = pool[i]
		if v.motif.kind == "deadbay" and not name_set[v.motif.name] then
			dead[#dead + 1] = v
		end
	end
	if #dead == 0 then
		return nil
	end
	return pick_variant(dead, rng, used, {})
end

local function try_segment(rng, n, entry_row, opts)
	opts = opts or {}
	local t_ports0 = os.clock()
	local layout = pick_layout(rng)
	local variants = {}
	local name_set = {}
	local dead_count = 0
	local force_trap = opts.force_trap == true
	local block_trap = (opts.block_trap == true) and not force_trap
	local used = opts.used
	-- With force_trap: one slot deliberately gets a dead bay (the rest at random).
	local trap_slot = force_trap and rng:int(1, #layout) or 0
	for i = 1, #layout do
		local pool = BY_W[layout[i]]
		if not pool or #pool == 0 then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
		local v
		if i == trap_slot then
			v = pick_deadbay_variant(pool, rng, used, name_set)
			if not v then
				M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
				return nil
			end
		else
			v = pick_variant(pool, rng, used, name_set)
		end
		if name_set[v.motif.name] then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
		if v.motif.kind == "deadbay" then
			dead_count = dead_count + 1
			if dead_count > 1 or block_trap then
				M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
				return nil
			end
		end
		name_set[v.motif.name] = true
		variants[i] = v
	end
	if force_trap and dead_count < 1 then
		M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
		return nil
	end

	local cost = 0
	for i = 1, #variants do
		cost = cost + (variants[i].motif.cost or 0)
	end
	local breath = is_breath(n)
	if breath then
		-- Under force_trap allow a dead bay of cost≤2 (breakwater=1, bay=2) so breakwaters are not glued on.
		local breath_max = config.GEN3_BREATH_COST_MAX or 1
		if force_trap then
			breath_max = math.max(breath_max, 2)
		end
		if cost > breath_max then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
		local ok_kind = false
		for i = 1, #variants do
			local k = variants[i].motif.kind
			if k == "breath" or k == "open" or (force_trap and k == "deadbay") then
				ok_kind = true
				break
			end
		end
		if not ok_kind then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
	else
		if math.abs(cost - budget(n)) > (config.GEN3_BUDGET_TOL or 1.0) then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
		for i = 1, #variants do
			if variants[i].motif.kind == "breath" then
				M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
				return nil
			end
		end
	end
	if n <= 2 then
		for i = 1, #variants do
			if (variants[i].motif.cost or 0) > 1 then
				M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
				return nil
			end
		end
	end
	local cost3_min = config.GEN3_COST3_MIN_N or 9
	if n < cost3_min then
		for i = 1, #variants do
			if (variants[i].motif.cost or 0) >= 3 then
				M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
				return nil
			end
		end
	end

	-- Ports from the cache (before the grid is assembled / reach).
	if not covers(variants[1].ports_L, entry_row - 1, entry_row + 1) then
		M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
		return nil
	end
	local min_ov = config.GEN3_PORT_OVERLAP or 3
	for i = 1, #variants - 1 do
		if overlap(variants[i].ports_R, variants[i + 1].ports_L) < min_ov then
			M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
			return nil
		end
	end
	local last_ports = variants[#variants].ports_R
	local gates, n_gates = {}, 0
	local best_far, best_far_d = nil, 99
	local gmin, gmax = gate_row_min(), gate_row_max()
	for g = gmin, gmax do
		if covers(last_ports, g - 1, g + 1) then
			n_gates = n_gates + 1
			gates[n_gates] = g
			local d = math.abs(g - entry_row)
			-- Nearest gate with |g−entry|≥2: constant phase 0 fails, the bot has little vertical room.
			if d >= 2 and d < best_far_d then
				best_far_d = d
				best_far = g
			elseif d >= 2 and d == best_far_d and rng:next() < 0.5 then
				best_far = g
			end
		end
	end
	if n_gates == 0 then
		M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000
		return nil
	end
	local gate = best_far or gates[rng:int(1, n_gates)]
	M._prof.ports = M._prof.ports + (os.clock() - t_ports0) * 1000

	-- Fill WATER from motifs + the gate (no new tables / string concat).
	local t_reach0 = os.clock()
	for x = 0, COLS - 1 do
		TRAP[x] = false
	end
	local x0 = 0
	local bounds = {}
	local parts = {}
	for i = 1, #variants do
		local v = variants[i]
		local gw = v.motif.w
		local g = v.grid
		parts[i] = { motif = v.motif, flip = v.flip, grid = g, ports_L = v.ports_L, ports_R = v.ports_R }
		if v.motif.kind == "deadbay" then
			for xx = x0, x0 + gw - 1 do
				TRAP[xx] = true
			end
		end
		for r = 0, ROWS - 1 do
			local row = g[r + 1]
			for c = 0, gw - 1 do
				WATER[x0 + c][r] = not is_land_ch(row:sub(c + 1, c + 1))
			end
		end
		x0 = x0 + gw
		bounds[i] = x0
	end
	for r = 0, ROWS - 1 do
		local open = (gate - 1 <= r and r <= gate + 1)
		for c = 0, 2 do
			WATER[x0 + c][r] = open
		end
	end

	reach_scratch()
	local red = 0
	local reaches_gate = false
	for xx = 0, COLS - 1 do
		for y = 0, ROWS - 1 do
			if FWD[xx][y] and not BWD[xx][y] and not TRAP[xx] then
				red = red + 1
			end
		end
	end
	for y = 0, ROWS - 1 do
		if FWD[COLS - 1][y] then
			reaches_gate = true
			break
		end
	end
	-- The entrance must be reachable (2 water tiles + fwd).
	local entry_ok = FWD[0][entry_row]
		or (entry_row > 0 and FWD[0][entry_row - 1])
		or (entry_row < ROWS - 1 and FWD[0][entry_row + 1])
	-- Comfort: the entrance row (±0) reaches the gate at slope 1:COMFORT_COLS.
	local comfort_ok = comfort_reaches_gate(entry_row, gate)
	M._prof.reach = M._prof.reach + (os.clock() - t_reach0) * 1000
	if red > (config.GEN3_RED_MAX or 10) or not reaches_gate or not entry_ok or not comfort_ok then
		return nil
	end

	-- Row strings only for build_def / the sheet (once, after the filters pass).
	local rows = {}
	for r = 0, ROWS - 1 do
		local chunks = {}
		for i = 1, #parts do
			chunks[i] = parts[i].grid[r + 1]
		end
		chunks[#parts + 1] = (gate - 1 <= r and r <= gate + 1) and "..." or "###"
		rows[r + 1] = table.concat(chunks)
	end

	local trap_cols = {}
	for xx = 0, COLS - 1 do
		if TRAP[xx] then
			trap_cols[xx] = true
		end
	end

	return {
		rows = rows,
		gate = gate,
		cost = cost,
		red = red,
		parts = parts,
		bounds = bounds,
		fwd = copy_bool_grid(FWD),
		bwd = copy_bool_grid(BWD),
		trap_cols = trap_cols,
		breath = breath,
	}
end

local function score_candidate(c, rng, recent, used)
	local rep = 0
	local use = 0
	local cap_extra = 0
	local pen = config.GEN3_REP_PENALTY or 6
	local use_pen = config.GEN3_USE_PENALTY or 1
	local soft_cap = config.GEN3_USE_SOFT_CAP or 5
	local cap_pen = config.GEN3_USE_CAP_PENALTY or 10
	for i = 1, #c.parts do
		local name = c.parts[i].motif.name
		if recent then
			for ri = 1, #recent do
				if recent[ri][name] then
					rep = rep + 1
					break
				end
			end
		end
		if used then
			local u = used[name] or 0
			use = use + u
			if u >= soft_cap then
				cap_extra = cap_extra + cap_pen * (u - soft_cap + 1)
			end
		end
	end
	return c.red + pen * rep + use_pen * use + cap_extra + 2 * rng:next()
end

local function build_def_from_cand(cand, seed, n, entry_y, attempt)
	local land_x0 = COLS - (config.GATE_LAND_COLS or 3)
	local land = new_land_grid(false)
	local deco = {}
	local buildings = {}
	local pickup_slots = {}
	local rows = cand.rows

	for r = 0, ROWS - 1 do
		local row = rows[r + 1]
		local ty = motif_row_to_ty(r)
		for tx = 0, COLS - 1 do
			local ch = row:sub(tx + 1, tx + 1)
			if is_land_ch(ch) then
				set_land(land, tx, ty, true)
				if ch ~= "#" then
					deco[ty * 100 + tx] = ch
					if BUILD_CH[ch] then
						buildings[#buildings + 1] = {
							x = tx * TILE + TILE * 0.5,
							y = ty * TILE + TILE * 0.5,
							tx = tx,
							ty = ty,
							kind = ch,
						}
					end
				end
			elseif ch == "*" or ch == "D" then
				-- '*' = a motif slot; 'D' = the end of a dead bay (also a slot).
				pickup_slots[#pickup_slots + 1] = {
					x = tx * TILE + TILE * 0.5,
					y = ty * TILE + TILE * 0.5,
					tx = tx,
					ty = ty,
					kind = (ch == "D") and "deadbay" or "star",
				}
			end
			-- '.' = open water
		end
	end

	-- Force the right-hand band and the strait via cut_strait (the towers).
	local gate_ty = motif_row_to_ty(cand.gate)
	local gate_y_hint = gate_ty * TILE + TILE * 0.5
	for y = 0, ROWS - 1 do
		for x = land_x0, COLS - 1 do
			set_land(land, x, y, true)
		end
	end
	local gate_y, gate_open, mast_left, mast_right = cut_strait(land, gate_y_hint, land_x0)
	ensure_gate_approach(land, gate_y, land_x0)

	local motif_names = {}
	local motif_flips = {}
	for i = 1, #cand.parts do
		motif_names[i] = cand.parts[i].motif.name
		motif_flips[i] = cand.parts[i].flip and true or false
	end

	local fog = {
		{
			x1 = config.FOG_ENTRY_W or 40,
			x2 = land_x0 * TILE,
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
		island_cells = {},
		deco_chars = deco,
		buildings = buildings,
		templates_placed = {},
		islands_placed = 0,
		land_x0 = land_x0,
		goal = 999,
		speed = speed_for(n),
		starts = { entry_y },
		rocks = {},
		walls = {},
		whirlpools = {},
		currents = {},
		fog = fog,
		tree_seed = mix_seed(seed, n, entry_y, attempt + 1000),
		route = {},
		route_hops = 0,
		channel_w = 0,
		narrowest_tiles = 0,
		breath = cand.breath,
		dead_bay = nil,
		gen_version = 3,
		motifs = motif_names,
		motif_flips = motif_flips,
		motif_cost = cand.cost,
		motif_budget = budget(n),
		red = cand.red,
		pickup_slots = pickup_slots,
		_cand_gate = cand.gate,
		_fwd = cand.fwd,
		_bwd = cand.bwd,
		_trap_cols = cand.trap_cols,
		_bounds = cand.bounds,
	}
end

local function const_phase0_clears(def, entry_y)
	-- Phase 0 holds y ≈ entry_y: a gate that is too high or low fails a constant phase immediately.
	local half = (def.gate_open or ((config.GATE_PASS_TILES or 3) * TILE)) * 0.5
	local sr = config.SHIP_RADIUS or 6
	if math.abs((def.gate_y or entry_y) - entry_y) + sr > half then
		return false
	end
	local prepared = level.prepare_def(def)
	local ship_logic = require("game.logic.ship")
	local DT = bot.DT
	local ship = ship_logic.new(config.SHIP_SPAWN_X or 24, entry_y, prepared.speed or config.SHIP_SPEED, {})
	local phase = 0
	local t = 0
	while t < 16 do
		local em = level.emitters_from_phase(phase, prepared)
		local inch = level.in_passage(ship.x, ship.y, prepared)
		ship_logic.update(ship, DT, em, config.WAVE_K, inch, { def = prepared, t = t })
		t = t + DT
		if level.ship_hits_land(ship.x, ship.y, prepared) then
			return false
		end
		if ship.x >= (prepared.gate_save_x or config.GATE_SAVE_X or 448) then
			return true
		end
	end
	return false
end

--- Cheap route: center of cells that are fwd and bwd (the reach corridor axis), no second bot sim.
local function route_from_reach(def, entry_y)
	local fwd, bwd = def._fwd, def._bwd
	local route = { { x = config.SHIP_SPAWN_X or 24, y = entry_y } }
	if fwd and bwd then
		local step = math.max(1, math.floor((config.GEN3_ROUTE_DT or 0.25) * (def.speed or 28) / TILE))
		for tx = 0, COLS - 1, step do
			local sum_y, n = 0, 0
			for r = 0, ROWS - 1 do
				if fwd[tx][r] and bwd[tx][r] then
					sum_y = sum_y + motif_row_to_ty(r)
					n = n + 1
				end
			end
			if n > 0 then
				local ty = sum_y / n
				route[#route + 1] = {
					x = tx * TILE + TILE * 0.5,
					y = ty * TILE + TILE * 0.5,
				}
			end
		end
	end
	route[#route + 1] = { x = config.GATE_X or 456, y = def.gate_y }
	def.route = route
end

local function dist_point_seg(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local len2 = dx * dx + dy * dy
	local t = 0
	if len2 > 1e-9 then
		t = ((px - ax) * dx + (py - ay) * dy) / len2
		if t < 0 then
			t = 0
		elseif t > 1 then
			t = 1
		end
	end
	local qx, qy = ax + dx * t, ay + dy * t
	local ddx, ddy = px - qx, py - qy
	return math.sqrt(ddx * ddx + ddy * ddy)
end

local function dist_to_route(x, y, route)
	if not route or #route < 2 then
		return 1e9
	end
	local best = 1e9
	for i = 1, #route - 1 do
		local a, b = route[i], route[i + 1]
		local d = dist_point_seg(x, y, a.x, a.y, b.x, b.y)
		if d < best then
			best = d
		end
	end
	return best
end

local function route_y_at(route, x)
	if not route or #route == 0 then
		return 0
	end
	if x <= route[1].x then
		return route[1].y
	end
	for i = 1, #route - 1 do
		local a, b = route[i], route[i + 1]
		if x <= b.x then
			local t = (b.x > a.x) and (x - a.x) / (b.x - a.x) or 0
			return a.y + (b.y - a.y) * t
		end
	end
	return route[#route].y
end

local function land_get(land, tx, ty)
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then
		return 1
	end
	return land[ty + 1][tx + 1]
end

local function land_adjacent(land, tx, ty)
	for dy = -1, 1 do
		for dx = -1, 1 do
			if not (dx == 0 and dy == 0) and land_get(land, tx + dx, ty + dy) == 1 then
				return true
			end
		end
	end
	return false
end

local function water_band_rows(land, tx)
	-- Water tiles in the column (channel width in tiles).
	local n = 0
	for ty = 0, ROWS - 1 do
		if land_get(land, tx, ty) == 0 then
			n = n + 1
		end
	end
	return n
end

local function in_gate_approach(x, y, def)
	local land_x0 = def.land_x0 or (COLS - (config.GATE_LAND_COLS or 3))
	local ax0 = land_x0 * TILE - (config.GATE_APPROACH_LEN or 64)
	local r = config.GEN3_ROCK_R or 9
	if x + r < ax0 then
		return false
	end
	local gate_y = def.gate_y or 135
	return math.abs(y - gate_y) < (config.GATE_APPROACH_HALF or 20) + r
end

--- Temporarily block cells under rocks (as land, plus spare) in WATER, then recheck comfort.
local function comfort_ok_with_rocks(def, entry_y, rocks)
	local entry_row = entry_to_motif_row(entry_y)
	local gate = def._cand_gate
	if not gate then
		return true
	end
	-- WATER z land
	for ty = 0, ROWS - 1 do
		local mr = ty_to_motif_row(ty)
		for tx = 0, COLS - 1 do
			WATER[tx][mr] = land_get(def.land, tx, ty) == 0
		end
	end
	local clear = config.GEN3_ROCK_CLEAR or 14
	local scale = config.GEN3_ROCK_COMFORT_SCALE or 0.25
	for i = 1, #(rocks or {}) do
		local rk = rocks[i]
		local rr = (rk.r or 9) + clear * scale
		local r2 = rr * rr
		for ty = 0, ROWS - 1 do
			local wy = ty * TILE + TILE * 0.5
			local mr = ty_to_motif_row(ty)
			for tx = 0, COLS - 1 do
				local wx = tx * TILE + TILE * 0.5
				local dx, dy = wx - rk.x, wy - (rk.y + (rk.y_off or 0))
				if dx * dx + dy * dy <= r2 then
					WATER[tx][mr] = false
				end
			end
		end
	end
	return comfort_reaches_gate(entry_row, gate)
end

local function bot_ok_fast(def, entry_y)
	maybe_yield()
	local prepared = level.prepare_def(def)
	return select(1, bot.can_clear(prepared, entry_y, { fast = true }))
end

--- Pickup: at most one, on a reach slot (FWD), chance from config.
--- Bot-route y at x (linear interpolation). nil off the route.

--- Whether a pickup spot is risky (pickups are always placed with a risk). → kind, or nil.
local function pickup_risk(def, x, y, tx, ty)
	for _, r in ipairs(def.rocks or {}) do
		local dx, dy = x - r.x, y - r.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d >= (config.GEN3_PICKUP_ROCK_MIN or 18) and d <= (config.GEN3_PICKUP_ROCK_MAX or 28) then
			return "rock"
		end
	end
	for _, w in ipairs(def.whirlpools or {}) do
		local R = w.R or config.WHIRL_R or 48
		local dx, dy = x - w.x, y - w.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d >= R * 0.5 and d <= R * 0.85 then
			return "whirl"
		end
	end
	for _, c in ipairs(def.currents or {}) do
		if x >= c.x1 and x <= c.x2 then
			return "current"
		end
	end
	if land_adjacent(def.land, tx, ty) then
		return "shore"
	end
	return nil
end

--- HP pickup: from GEN3_PICKUP_MIN_N, at most one per segment, always off the bot route
--- in a risky spot. Candidates are points the ship actually sails through (a phase fan
--- off the bot route), so the heart is always collectable; the way back to the gate must stay on water.
--- A dead-bay end only has to be reachable (it is a trap by definition).
--- opts.tutorial: 2 = force a heart; 1/3 = no heart.
local function place_pickup(def, rng, n, entry_y, opts)
	opts = opts or {}
	def.pickup = nil
	local tut = opts.tutorial
	if tut == 1 or tut == 3 then
		return
	end
	local force = tut == 2
	local min_n = config.GEN3_PICKUP_MIN_N or 4
	if not force and n < min_n then
		return
	end
	if not force and rng:next() > (config.GEN3_PICKUP_CHANCE or 0.35) then
		return
	end
	local route = def.route
	local off = config.GEN3_PICKUP_OFF_ROUTE or 20
	local off_max = config.GEN3_PICKUP_OFF_MAX or 72
	local x_min = config.GEN3_PICKUP_X_MIN or 240
	local r = config.GEN3_PICKUP_R or 12
	local function free(x, y)
		for _, o in ipairs(def.rocks or {}) do
			local dx, dy = x - o.x, y - o.y
			if dx * dx + dy * dy < 18 * 18 then
				return false
			end
		end
		return true
	end
	local prepared = level.prepare_def(def)
	local trace = {}
	bot.can_clear(prepared, entry_y, { fast = true, trace = trace })
	local pts = bot.fan_points(prepared, trace, {
		x_from = x_min - 120, x_to = (config.GATE_X or 456) - 60,
		phases = config.GEN3_PICKUP_PHASES or 12, dur = config.GEN3_PICKUP_FAN_DUR or 4.0,
	})
	-- Dead bays: a 'D' slot the fan actually reaches.
	local bays = {}
	for _, s in ipairs(def.pickup_slots or {}) do
		if s.kind == "deadbay" and s.x >= x_min and free(s.x, s.y) then
			for _, p in ipairs(pts) do
				local dx, dy = p.x - s.x, p.y - s.y
				if dx * dx + dy * dy <= r * r then
					bays[#bays + 1] = { x = s.x, y = s.y, tx = s.tx, ty = s.ty, kind = "deadbay" }
					break
				end
			end
		end
	end
	if #bays > 0 and (force or rng:next() < (config.GEN3_PICKUP_BAY_SHARE or 0.35)) then
		def.pickup = bays[rng:int(1, #bays)]
		return
	end
	-- Open water: fan points in the second half, off the route, in a risky spot.
	local by = {}
	for _, p in ipairs(pts) do
		if p.x >= x_min and not in_gate_approach(p.x, p.y, def) and free(p.x, p.y) then
			local dr = dist_to_route(p.x, p.y, route)
			if dr >= off and dr <= off_max then
				local tx, ty = math.floor(p.x / TILE), math.floor(p.y / TILE)
				local kind = pickup_risk(def, p.x, p.y, tx, ty)
				if kind then
					by[kind] = by[kind] or {}
					table.insert(by[kind], { x = p.x, y = p.y, tx = tx, ty = ty, kind = kind, st = p })
				end
			end
		end
	end
	local W = config.GEN3_PICKUP_RISK_W or { rock = 3, whirl = 3, current = 2, shore = 1 }
	local order = { "rock", "whirl", "current", "shore" }
	for _ = 1, (config.GEN3_PICKUP_PHYS_TRIES or 5) do
		local total = 0
		for _, k in ipairs(order) do
			if by[k] and #by[k] > 0 then
				total = total + (W[k] or 1)
			end
		end
		if total <= 0 then
			break
		end
		local roll = rng:next() * total
		local c
		for _, k in ipairs(order) do
			if by[k] and #by[k] > 0 then
				roll = roll - (W[k] or 1)
				if roll <= 0 then
					c = table.remove(by[k], rng:int(1, #by[k]))
					break
				end
			end
		end
		if c and bot.can_return(prepared, entry_y, c.st) then
			def.pickup = { x = c.x, y = c.y, tx = c.tx, ty = c.ty, kind = c.kind }
			return
		end
	end
	if #bays > 0 then
		def.pickup = bays[rng:int(1, #bays)]
	end
	-- Tutorial lesson 2: if there is still no heart, place one on the route (reachable).
	if force and not def.pickup and route and #route >= 4 then
		local i = math.min(#route - 1, math.max(3, math.floor(#route * 0.65)))
		local p = route[i]
		local x = (p[1] or p.x) or 280
		local y = (p[2] or p.y) or entry_y
		local side = (rng:next() < 0.5) and -1 or 1
		local off = config.GEN3_PICKUP_OFF_ROUTE or 20
		def.pickup = {
			x = x,
			y = clamp(y + side * (off + 8), config.START_Y_MIN + 8, config.START_Y_MAX - 8),
			kind = "shore",
		}
	end
end

--- Tutorial: 2–3 loose rocks beside the route (dodge them, or pay HP).
local function tutorial_place_loose(def, rng, entry_y, want)
	route_from_reach(def, entry_y)
	local route = def.route
	local land = def.land
	local land_x0 = def.land_x0 or (COLS - 3)
	local rock_r = config.GEN3_ROCK_R or 9
	local clear_min = config.TUTORIAL_LOOSE_CLEAR or 16
	local near_max = config.TUTORIAL_LOOSE_NEAR or 40
	local placed = 0
	for _ = 1, 80 do
		if placed >= want then
			break
		end
		local tx = rng:int(math.floor(((config.GEN3_LOOSE_ENTRY_COLS or 5) * TILE) / TILE) + 2, land_x0 - 4)
		local ty = rng:int(2, ROWS - 3)
		local x = tx * TILE + TILE * 0.5
		local y = ty * TILE + TILE * 0.5
		if land_get(land, tx, ty) == 0 and not in_gate_approach(x, y, def) then
			local d = dist_to_route(x, y, route)
			if d >= clear_min and d <= near_max then
				local ok_sep = true
				for i = 1, #def.rocks do
					local o = def.rocks[i]
					local sp = (config.GEN3_LOOSE_SPACING or 2) * TILE
					if (o.x - x) * (o.x - x) + (o.y - y) * (o.y - y) < sp * sp then
						ok_sep = false
						break
					end
				end
				if ok_sep then
					def.rocks[#def.rocks + 1] = {
						x = x,
						y = y,
						r = rock_r,
						loose = true,
						y_off = config.ROCK_Y_OFFSET or -2,
					}
					placed = placed + 1
				end
			end
		end
	end
	return placed
end

--- The whole whirl disc (radius R) is water — no land inside the circle.
local function whirl_disk_clear(land, x, y, R)
	local step = math.max(4, TILE * 0.5)
	for ang = 0, 15 do
		local a = ang * (math.pi / 8)
		local ca, sa = math.cos(a), math.sin(a)
		for rad = 0, R, step do
			local wx, wy = x + ca * rad, y + sa * rad
			if map.is_land(wx, wy, land) then
				return false
			end
		end
		-- sample the circle edge more tightly
		if map.is_land(x + ca * R, y + sa * R, land) then
			return false
		end
	end
	return true
end

--- Tutorial: one whirl beside the route (full R on water) plus a current band further along.
local function tutorial_place_whirl_current(def, rng, entry_y)
	route_from_reach(def, entry_y)
	local route = def.route
	local land = def.land
	local land_x0 = def.land_x0 or (COLS - 3)
	local R = (config.WHIRL_R or 36) * (config.GEN3_WHIRL_R_SCALE or 0.85)
	local pull0 = (config.WHIRL_PULL or 22) * (config.GEN3_WHIRL_PULL_SCALE or 0.75)
	local placed_w = false
	local whirl_x = nil
	local x_lo = (config.GEN3_LOOSE_ENTRY_COLS or 5) * TILE + R + 4
	local x_hi = land_x0 * TILE - R - 40
	if route and #route >= 4 then
		-- Prefer the middle of the route (room for a current further on).
		local i_lo = math.max(2, math.floor(#route * 0.25))
		local i_hi = math.min(#route - 1, math.floor(#route * 0.55))
		if i_hi < i_lo then
			i_lo, i_hi = 2, #route - 1
		end
		for _ = 1, 80 do
			local i0 = rng:int(i_lo, i_hi)
			local p0, p1 = route[math.max(1, i0 - 1)], route[math.min(#route, i0 + 1)]
			local rx, ry = route[i0][1] or route[i0].x, route[i0][2] or route[i0].y
			local ax = (p1[1] or p1.x) - (p0[1] or p0.x)
			local ay = (p1[2] or p1.y) - (p0[2] or p0.y)
			local al = math.sqrt(ax * ax + ay * ay)
			if al > 1e-6 then
				local nx, ny = -ay / al, ax / al
				local frac = rng:range(config.GEN3_WHIRL_FRAC_MIN or 0.65, config.GEN3_WHIRL_FRAC_MAX or 0.8)
				local off = R * frac * ((rng:next() < 0.5) and -1 or 1)
				local x, y = rx + nx * off, ry + ny * off
				local x_ok = x >= x_lo and x <= x_hi
				if x_ok and whirl_disk_clear(land, x, y, R) then
					local d = dist_to_route(x, y, route)
					local core_m = (config.WHIRL_CORE or 8) + (config.SHIP_RADIUS or 8) + 2
					-- Route through the field (d ≤ R), outside the core.
					if d >= core_m and d <= R then
						def.whirlpools[#def.whirlpools + 1] = {
							x = x,
							y = y,
							R = R,
							core = config.WHIRL_CORE,
							pull = pull0,
						}
						placed_w = true
						whirl_x = x
						break
					end
				end
			end
		end
	end
	-- Current band further along the route (past the whirl in x).
	local w = config.GEN3_CURRENT_WIDTH or 56
	local vy0 = config.GEN3_CURRENT_DEBUT_VY or 14
	local cur_lo = (whirl_x or 160) + R + 24
	local cur_hi = math.max(cur_lo + 1, math.min(land_x0 * TILE - w - 24, 360))
	local x1
	if cur_hi > cur_lo then
		x1 = rng:range(cur_lo, cur_hi)
	else
		x1 = math.min(cur_lo, land_x0 * TILE - w - 24)
	end
	def.currents[#def.currents + 1] = {
		x1 = x1,
		x2 = x1 + w,
		vy = (rng:next() < 0.5) and -vy0 or vy0,
	}
	return placed_w
end

--- Obstacles against the route: rocks on the shore, whirls to the side, a current across.
--- Rejecting one obstacle tries the next; it does not throw out the segment.
--- opts.tutorial = 1..3: lesson constraints (no storm; do not fork the generator).
local function place_obstacles(def, rng, n, entry_y, opts)
	opts = opts or {}
	local tut = opts.tutorial
	def.rocks = def.rocks or {}
	def.whirlpools = def.whirlpools or {}
	def.currents = def.currents or {}
	-- Clear (build_def leaves these empty; the fallback does too).
	while #def.rocks > 0 do
		def.rocks[#def.rocks] = nil
	end
	while #def.whirlpools > 0 do
		def.whirlpools[#def.whirlpools] = nil
	end
	while #def.currents > 0 do
		def.currents[#def.currents] = nil
	end

	route_from_reach(def, entry_y)
	local route = def.route

	if tut == 1 then
		def.storm = nil
		def._obst_bot_ok = bot_ok_fast(def, entry_y)
		def.obst_budget = 0
		def.obst_spent = 0
		return
	end
	if tut == 2 then
		def.storm = nil
		local want = config.TUTORIAL_LOOSE_ROCKS or 3
		local placed = tutorial_place_loose(def, rng, entry_y, want)
		-- Do not strip required rocks: if the bot fails, the candidate is dropped.
		def._obst_bot_ok = placed >= 2 and bot_ok_fast(def, entry_y)
		def.obst_budget = want
		def.obst_spent = placed
		return
	end
	if tut == 3 then
		def.storm = nil
		local ok_w = tutorial_place_whirl_current(def, rng, entry_y)
		def._obst_bot_ok = ok_w and #def.currents > 0 and bot_ok_fast(def, entry_y)
		def.obst_budget = 4
		def.obst_spent = (ok_w and 2 or 0) + (#def.currents > 0 and 2 or 0)
		return
	end

	local B = obst_budget(n)
	local spent = 0
	local cost_rock = config.GEN3_OBST_COST_ROCK or 1
	local cost_wh = config.GEN3_OBST_COST_WHIRL or 2
	local cost_cu = config.GEN3_OBST_COST_CURRENT or 2
	local rock_r = config.GEN3_ROCK_R or 9
	local rock_clear = config.GEN3_ROCK_CLEAR or 14
	local land_max = config.GEN3_ROCK_LAND_MAX or 14
	local land = def.land
	local land_x0 = def.land_x0 or (COLS - 3)

	-- Rock candidates: water beside land, in a narrowing or by a cape, clear of the route.
	local rock_sites = {}
	if B >= cost_rock - 1e-6 then
		-- Sample every 2 tiles; enough for shore reefs.
		for tx = 1, land_x0 - 2, 2 do
			local band = water_band_rows(land, tx)
			local narrow = band <= 7
			for ty = 2, ROWS - 3, 2 do
				if land_get(land, tx, ty) == 0 and land_adjacent(land, tx, ty) then
					local x = tx * TILE + TILE * 0.5
					local y = ty * TILE + TILE * 0.5
					if not in_gate_approach(x, y, def) then
						local d_route = dist_to_route(x, y, route)
						if d_route >= rock_clear then
							local cape = (land_get(land, tx, ty + 2) == 1 and land_get(land, tx, ty - 2) == 0)
								or (land_get(land, tx, ty - 2) == 1 and land_get(land, tx, ty + 2) == 0)
							local score = (narrow and 3 or 0) + (cape and 2 or 0) + rng:next()
							rock_sites[#rock_sites + 1] = { x = x, y = y, tx = tx, ty = ty, score = score, narrow = narrow }
						end
					end
				end
			end
		end
		table.sort(rock_sites, function(a, b)
			return a.score > b.score
		end)
		if #rock_sites > 28 then
			for i = 29, #rock_sites do
				rock_sites[i] = nil
			end
		end
	end

	local function try_add_rock_group()
		if spent + cost_rock > B + 1e-6 or #rock_sites == 0 then
			return false
		end
		local tries = config.GEN3_ROCK_TRIES or 28
		local gmin = config.GEN3_ROCK_GROUP_MIN or 1
		local gmax = config.GEN3_ROCK_GROUP_MAX or 3
		for _ = 1, tries do
			local si = rng:int(1, math.min(#rock_sites, 32))
			local site = rock_sites[si]
			-- Usually 1 rock; a group of 2–3 when the budget allows and the spot is narrow.
			local group_n = 1
			if site.narrow and spent + cost_rock * 2 <= B and rng:next() < 0.45 then
				group_n = rng:int(gmin, gmax)
			end
			local added = {}
			local ok_group = true
			for gi = 1, group_n do
				local ang = rng:range(0, math.pi * 2)
				local rad = (gi == 1) and 0 or rng:range(5, 10)
				local x = site.x + math.cos(ang) * rad
				local y = site.y + math.sin(ang) * rad
				local tx = math.floor(x / TILE)
				local ty = math.floor(y / TILE)
				if land_get(land, tx, ty) == 1 or in_gate_approach(x, y, def) then
					ok_group = false
					break
				end
				if dist_to_route(x, y, route) < rock_clear then
					ok_group = false
					break
				end
				if not land_adjacent(land, tx, ty) then
					ok_group = false
					break
				end
				added[#added + 1] = {
					x = x,
					y = y,
					r = rock_r,
					loose = false,
					reef = true,
					y_off = config.ROCK_Y_OFFSET or -2,
				}
			end
			if ok_group and #added > 0 then
				local cost = cost_rock -- 1 per group (see the cost table)
				if spent + cost > B + 1e-6 then
					return false
				end
				for i = 1, #added do
					def.rocks[#def.rocks + 1] = added[i]
				end
				spent = spent + cost
				return true
			end
		end
		return false
	end

	-- Reserve for 1 hazard (whirl or current) so rocks do not spend all of B_obst.
	local whirl_min = config.GEN3_WHIRL_MIN_N or 3
	local cur_min = config.GEN3_CURRENT_MIN_N or 5
	local reserve = 0
	if n >= whirl_min or n >= cur_min then
		reserve = math.max(cost_wh, cost_cu)
	end
	local rock_cap_B = math.max(0, B - reserve)

	-- Rocks up to rock_cap_B; comfort is checked once at the end.
	local rock_guard = 0
	local rock_fails = 0
	while spent + cost_rock <= rock_cap_B + 1e-6 and rock_guard < 4 and rock_fails < 2 and #def.rocks < 6 do
		rock_guard = rock_guard + 1
		if try_add_rock_group() then
			rock_fails = 0
		else
			rock_fails = rock_fails + 1
		end
	end
	while #def.rocks > 0 and not comfort_ok_with_rocks(def, entry_y, def.rocks) do
		def.rocks[#def.rocks] = nil
		spent = math.max(0, spent - cost_rock)
	end

	local debut_whirl = n == whirl_min
	if n >= whirl_min and (spent + cost_wh <= B + 1e-6 or debut_whirl) then
		local R = (config.WHIRL_R or 36) * (config.GEN3_WHIRL_R_SCALE or 0.85)
		local debut = debut_whirl or (is_breath(n) and n <= whirl_min + 2)
		local d_min = debut and (config.GEN3_WHIRL_DEBUT_DIST or 48) or (config.GEN3_WHIRL_NEAR_DIST or 22)
		local d_max = config.GEN3_WHIRL_MAX_DIST or 70
		local n_whirl = 0
		-- At most 1 whirl per segment (cost 2; a second spends the budget and the bot).
		local whirl_cap = 1
		local land_m = config.GEN3_WHIRL_LAND_MARGIN or 10
		local function water_open(x, y)
			local tx, ty = math.floor(x / TILE), math.floor(y / TILE)
			if land_get(land, tx, ty) == 1 then
				return false
			end
			-- Not on the shore itself: water around the center out to land_m.
			for dy = -1, 1 do
				for dx = -1, 1 do
					local wx = x + dx * land_m
					local wy = y + dy * land_m
					if land_get(land, math.floor(wx / TILE), math.floor(wy / TILE)) == 1 then
						return false
					end
				end
			end
			return true
		end
		for _ = 1, 48 do
			if n_whirl >= whirl_cap then
				break
			end
			if n_whirl > 0 and spent + cost_wh > B + 1e-6 then
				break
			end
			if n_whirl == 0 and not debut_whirl and spent + cost_wh > B + 1e-6 then
				break
			end
			-- Whirl beside the route: a route point plus a sideways offset so
			-- the route crosses the whirl field (a fraction of R) but not the core.
			local x, y = -1, -1
			if route and #route >= 3 then
				local i0 = rng:int(2, #route - 1)
				local p0, p1 = route[i0 - 1], route[i0 + 1]
				local rx, ry = route[i0][1] or route[i0].x, route[i0][2] or route[i0].y
				local ax, ay = (p1[1] or p1.x) - (p0[1] or p0.x), (p1[2] or p1.y) - (p0[2] or p0.y)
				local al = math.sqrt(ax * ax + ay * ay)
				if al > 1e-6 then
					local nx, ny = -ay / al, ax / al
					local frac = debut and (config.GEN3_WHIRL_DEBUT_FRAC or 0.9) or rng:range(config.GEN3_WHIRL_FRAC_MIN or 0.55, config.GEN3_WHIRL_FRAC_MAX or 0.8)
					local side = (rng:next() < 0.5) and -1 or 1
					-- Close to the route only with open water on the far side (room to escape the pull).
					if not debut then
						local esc = config.GEN3_WHIRL_ESCAPE or 40
						for k = 8, esc, 4 do
							local ex, ey = rx - nx * side * k, ry - ny * side * k
							if map.is_land(ex, ey, land) then
								frac = math.max(frac, config.GEN3_WHIRL_FAR_FRAC or 0.8)
								break
							end
						end
					end
					local off = R * frac * side
					x, y = rx + nx * off, ry + ny * off
				end
			end
			local x_ok = x >= (config.GEN3_LOOSE_ENTRY_COLS or 5) * TILE and x <= land_x0 * TILE - 36
			if x_ok and water_open(x, y) then
				local d = dist_to_route(x, y, route)
				local core_m = (config.WHIRL_CORE or 8) + (config.SHIP_RADIUS or 8) + 2
				if d >= core_m and d <= R then
					local ok_sep = true
					for i = 1, #def.whirlpools do
						local w0 = def.whirlpools[i]
						local need = R + (w0.R or R) + (config.GEN_WHIRL_SEP or 16)
						local dx, dy = w0.x - x, w0.y - y
						if dx * dx + dy * dy < need * need then
							ok_sep = false
							break
						end
					end
					if ok_sep then
						local pull0 = (config.WHIRL_PULL or 22) * (config.GEN3_WHIRL_PULL_SCALE or 0.75)
						def.whirlpools[#def.whirlpools + 1] = {
							x = x,
							y = y,
							R = R,
							core = config.WHIRL_CORE,
							pull = debut and n_whirl == 0 and (pull0 * 0.7) or pull0,
						}
						spent = spent + cost_wh
						n_whirl = n_whirl + 1
					end
				end
			end
		end
	end

	local debut_cur = n == cur_min
	if n >= cur_min and (spent + cost_cu <= B + 1e-6 or debut_cur) then
		local debut = debut_cur or (is_breath(n) and n <= cur_min + 2)
		local vy0 = debut and (config.GEN3_CURRENT_DEBUT_VY or 14) or (config.GEN3_CURRENT_VY or 26)
		local w = config.GEN3_CURRENT_WIDTH or 56
		local x1 = rng:range(120, math.max(121, math.min(280, land_x0 * TILE - w - 20)))
		local x2 = x1 + w
		local vy = (rng:next() < 0.5) and -vy0 or vy0
		-- No period: a steady current (a varying one was the old storm).
		def.currents[#def.currents + 1] = { x1 = x1, x2 = x2, vy = vy }
		spent = spent + cost_cu
	end

	-- Loose rocks on open water: outside the budget, count grows with n.
	-- Water all around (not touching land), outside the entrance zone and the gate approach, clear of the route.
	local n_loose = 0
	local loose_from = config.GEN3_LOOSE_FROM_N or 2
	if n >= loose_from then
		local boost_from = config.GEN3_LOOSE_BOOST_FROM or 1e9
		local base_n = math.min(n, boost_from)
		local k = (config.GEN3_LOOSE_START or 1) + math.floor((base_n - loose_from) / (config.GEN3_LOOSE_EVERY or 4))
		if n > boost_from then
			k = k + (n - boost_from)
		end
		n_loose = math.min(config.GEN3_LOOSE_MAX or 4, k)
		if is_breath(n) then
			n_loose = math.floor(n_loose / 2)
		end
	end
	local loose_clear = config.GEN3_LOOSE_CLEAR or 16
	local loose_x_min = (config.GEN3_LOOSE_ENTRY_COLS or 5) * TILE
	local placed_loose = 0
	for _ = 1, (config.GEN3_LOOSE_TRIES or 40) do
		if placed_loose >= n_loose then
			break
		end
		-- Loose rocks sit on the sailing line (rocks under the shore are not an obstacle).
		-- A route point at a random x, shifted vertically by NEAR_MIN..NEAR_MAX to a random side.
		local tx = rng:int(math.floor(loose_x_min / TILE), land_x0 - 3)
		local ry = route_y_at(route, tx * TILE + TILE * 0.5)
		local off = rng:int(config.GEN3_LOOSE_NEAR_MIN or 6, config.GEN3_LOOSE_NEAR_MAX or 34)
		if rng:next() < 0.5 then
			off = -off
		end
		local ty = math.floor((ry + off) / TILE)
		ty = math.max(2, math.min(ROWS - 3, ty))
		local x = tx * TILE + TILE * 0.5
		local y = ty * TILE + TILE * 0.5
		-- At the map start, a clear band around the entrance height (time to catch the beam).
		local start_block = x < (config.GEN3_LOOSE_START_ZONE_X or 160)
			and math.abs(y - entry_y) < (config.GEN3_LOOSE_START_ZONE_DY or 40)
		-- A longer gate approach with no loose rocks at gate height.
		local gate_block = x > land_x0 * TILE - (config.GEN3_LOOSE_GATE_LEN or 128)
			and math.abs(y - (def.gate_y or 135)) < (config.GEN3_LOOSE_GATE_DY or 28)
		local ok_site = land_get(land, tx, ty) == 0
			and not in_gate_approach(x, y, def) and not start_block and not gate_block
		-- The rock–land gap is either wide (the ship fits) or closed (the rock
		-- sits on the shore). A gap in between looks like a passage and is not one.
		if ok_site then
			local rr = config.GEN3_ROCK_R or 8
			local open_min = config.GEN3_LOOSE_GAP_OPEN or 26
			local closed_max = config.GEN3_LOOSE_GAP_CLOSED or 3
			local dmin = nil
			for d = rr, rr + open_min, 2 do
				for i = 0, 15 do
					local a = i * (math.pi / 8)
					if map.is_land(x + math.cos(a) * d, y + math.sin(a) * d, land) then
						dmin = d
						break
					end
				end
				if dmin then
					break
				end
			end
			if dmin then
				local gap = dmin - rr
				if gap > closed_max and gap < open_min then
					ok_site = false
				end
			end
		end
		if ok_site then
			-- Every rock is near the route (each one forces a course correction).
			local d = dist_to_route(x, y, route)
			ok_site = d <= (config.GEN3_LOOSE_NEAR_MAX or 34) + TILE
			-- Near-route rocks are spread in x (time to correct between them).
			if ok_site and d <= (config.GEN3_LOOSE_NEAR_D or 40) then
				local gap = config.GEN3_LOOSE_NEAR_GAP_X or 80
				for i = 1, #def.rocks do
					local o = def.rocks[i]
					if o.loose and math.abs(o.x - x) < gap and dist_to_route(o.x, o.y, route) <= (config.GEN3_LOOSE_NEAR_D or 40) then
						ok_site = false
						break
					end
				end
			end
		end
		if ok_site then
			for i = 1, #def.rocks do
				local o = def.rocks[i]
				local sp = (config.GEN3_LOOSE_SPACING or 3) * TILE
				if (o.x - x) * (o.x - x) + (o.y - y) * (o.y - y) < sp * sp then
					ok_site = false
					break
				end
			end
		end
		if ok_site then
			def.rocks[#def.rocks + 1] = {
				x = x,
				y = y,
				r = rock_r,
				loose = true,
				y_off = config.ROCK_Y_OFFSET or -2,
			}
			placed_loose = placed_loose + 1
		end
	end

	-- Storm: from GEN3_STORM_FROM_N, at most 1 per screen. The debut segment always has one.
	-- segment 8 (breath, open water); later at random outside breath segments.
	def.storm = nil
	local storm_min = config.GEN3_STORM_FROM_N or 8
	if n >= storm_min then
		local debut_storm = n == storm_min
		if debut_storm or (not is_breath(n) and rng:next() < (config.GEN3_STORM_CHANCE or 0.3)) then
			def.storm = storm_mod.make(rng, n, entry_y, def.gate_y)
		end
	end

	-- Bot with obstacles: strip layers instead of rejecting the segment.
	-- With none: the bare-terrain validation result is not cached here —
	-- one bot run is enough.
	local t_bot0 = os.clock()
	local has_obst = #def.rocks > 0 or #def.whirlpools > 0 or #def.currents > 0 or def.storm ~= nil
	local ok
	if not has_obst then
		ok = bot_ok_fast(def, entry_y)
	else
		ok = bot_ok_fast(def, entry_y)
		if not ok and def.storm then
			def.storm = nil
			ok = bot_ok_fast(def, entry_y)
		end
		-- Loose rocks are removed one at a time (from the last), not all at once.
		while not ok and placed_loose > 0 do
			for i = #def.rocks, 1, -1 do
				if def.rocks[i].loose then
					table.remove(def.rocks, i)
					break
				end
			end
			placed_loose = placed_loose - 1
			ok = bot_ok_fast(def, entry_y)
		end
		if not ok and (#def.currents > 0 or #def.whirlpools > 0) then
			spent = math.max(0, spent - cost_cu * #def.currents - cost_wh * #def.whirlpools)
			def.currents = {}
			def.whirlpools = {}
			ok = bot_ok_fast(def, entry_y)
		end
		if not ok and #def.rocks > 0 then
			spent = 0
			def.rocks = {}
			ok = bot_ok_fast(def, entry_y)
		end
	end
	M._prof.bot = M._prof.bot + (os.clock() - t_bot0) * 1000
	def._obst_bot_ok = ok

	def.obst_budget = B
	def.obst_spent = spent
end

local function decorate_def(def, rng, n, entry_y, opts)
	opts = opts or {}
	place_obstacles(def, rng, n, entry_y, opts)
	place_pickup(def, rng, n, entry_y, opts)
	-- Tutorial 2: heart required.
	if opts.tutorial == 2 and not def.pickup then
		def._obst_bot_ok = false
	end
end

local function validate(def, entry_y, opts)
	opts = opts or {}
	-- const was already filtered before decorate; only the bot remains (decorate's result).
	local ok = def._obst_bot_ok
	if ok == nil then
		local t_bot0 = os.clock()
		ok = bot_ok_fast(def, entry_y)
		M._prof.bot = M._prof.bot + (os.clock() - t_bot0) * 1000
	end
	if not ok then
		return false, "bot"
	end
	if opts.tutorial == 1 then
		local dy = math.abs((def.gate_y or entry_y) - entry_y)
		if dy < (config.TUTORIAL_GATE_DY or 40) then
			return false, "gate_dy"
		end
	end
	if opts.tutorial == 2 then
		local loose = 0
		for i = 1, #(def.rocks or {}) do
			if def.rocks[i].loose then
				loose = loose + 1
			end
		end
		if loose < 2 or not def.pickup then
			return false, "tutorial2"
		end
	end
	if opts.tutorial == 3 then
		if #(def.whirlpools or {}) < 1 or #(def.currents or {}) < 1 then
			return false, "tutorial3"
		end
		if #(def.rocks or {}) > 0 then
			return false, "tutorial3_rocks"
		end
		local wh = def.whirlpools[1]
		local R = wh.R or ((config.WHIRL_R or 36) * (config.GEN3_WHIRL_R_SCALE or 1))
		if not whirl_disk_clear(def.land, wh.x, wh.y, R) then
			return false, "tutorial3_land"
		end
		local d = dist_to_route(wh.x, wh.y, def.route or {})
		local core_m = (config.WHIRL_CORE or 8) + (config.SHIP_RADIUS or 8) + 2
		if d < core_m or d > R then
			return false, "tutorial3_route"
		end
		local cur = def.currents[1]
		if (cur.x1 or 0) < (wh.x or 0) then
			return false, "tutorial3_current"
		end
	end
	if not def.route or #def.route < 2 then
		route_from_reach(def, entry_y)
	end
	return true, "ok"
end

local function collect_candidates(rng, n, entry_row, tries, opts)
	local cands = {}
	local limit = config.GEN3_CAND_LIMIT or 40
	local seg_opts = {
		block_trap = opts and opts.block_trap,
		force_trap = opts and opts.force_trap,
		used = opts and opts.used,
	}
	for _ = 1, tries do
		local c = try_segment(rng, n, entry_row, seg_opts)
		maybe_yield()
		if c then
			cands[#cands + 1] = c
			if #cands >= limit then
				break
			end
		end
	end
	return cands
end

local function fill_water_from_parts(parts, gate)
	local x0 = 0
	local bounds = {}
	for i = 1, #parts do
		local v = parts[i]
		local gw = v.motif.w
		local g = v.grid
		for r = 0, ROWS - 1 do
			local row = g[r + 1]
			for c = 0, gw - 1 do
				WATER[x0 + c][r] = not is_land_ch(row:sub(c + 1, c + 1))
			end
		end
		x0 = x0 + gw
		bounds[i] = x0
	end
	for r = 0, ROWS - 1 do
		local open = (gate - 1 <= r and r <= gate + 1)
		for c = 0, 2 do
			WATER[x0 + c][r] = open
		end
	end
	return bounds
end

local function cand_from_parts(parts, gate, breath)
	local bounds = fill_water_from_parts(parts, gate)
	reach_scratch()
	local red = 0
	for xx = 0, COLS - 1 do
		for y = 0, ROWS - 1 do
			if FWD[xx][y] and not BWD[xx][y] then
				red = red + 1
			end
		end
	end
	local rows = {}
	for r = 0, ROWS - 1 do
		local chunks = {}
		for i = 1, #parts do
			chunks[i] = parts[i].grid[r + 1]
		end
		chunks[#parts + 1] = (gate - 1 <= r and r <= gate + 1) and "..." or "###"
		rows[r + 1] = table.concat(chunks)
	end
	local cost = 0
	for i = 1, #parts do
		cost = cost + (parts[i].motif.cost or 0)
	end
	return {
		rows = rows,
		gate = gate,
		cost = cost,
		red = red,
		parts = parts,
		bounds = bounds,
		fwd = copy_bool_grid(FWD),
		bwd = copy_bool_grid(BWD),
		trap_cols = {},
		breath = breath,
	}
end

--- Guaranteed fallback layout: cheapest open/channel, no budget and no repeat penalty.
local function build_guaranteed_fallback(seed, n, entry_y, attempt, used)
	local entry_row = entry_to_motif_row(entry_y)
	local gmin, gmax = gate_row_min(), gate_row_max()
	local min_ov = config.GEN3_PORT_OVERLAP or 3
	local hard_cap = config.GEN3_USE_HARD_CAP or 6
	local function open_pool(w)
		local list = {}
		for i = 1, #(BY_W[w] or {}) do
			local v = BY_W[w][i]
			local k = v.motif.kind
			if k == "open" or k == "channel" then
				list[#list + 1] = v
			end
		end
		table.sort(list, function(a, b)
			local ua = (used and used[a.motif.name]) or 0
			local ub = (used and used[b.motif.name]) or 0
			if ua ~= ub then
				return ua < ub
			end
			local ca, cb = a.motif.cost or 0, b.motif.cost or 0
			if ca ~= cb then
				return ca < cb
			end
			return a.motif.name < b.motif.name
		end)
		return list
	end
	local function take(list, n)
		local out = {}
		for i = 1, math.min(n, #list) do
			out[i] = list[i]
		end
		return out
	end
	local p9, p18 = take(open_pool(9), 4), take(open_pool(18), 3)
	local combos = {}
	local function add_combo(vars)
		local names = {}
		for i = 1, #vars do
			local nm = vars[i].motif.name
			if names[nm] then
				return
			end
			names[nm] = true
		end
		combos[#combos + 1] = vars
	end
	for i = 1, #p18 do
		for j = 1, #p9 do
			add_combo({ p18[i], p9[j] })
			add_combo({ p9[j], p18[i] })
		end
	end
	-- 9+9+9 only from the cheapest (fallback when 18+9 does not fit).
	local p9s = take(p9, 2)
	for i = 1, #p9s do
		for j = 1, #p9s do
			for k = 1, #p9s do
				add_combo({ p9s[i], p9s[j], p9s[k] })
			end
		end
	end
	table.sort(combos, function(a, b)
		local ca, cb = 0, 0
		for i = 1, #a do
			ca = ca + (a[i].motif.cost or 0)
		end
		for i = 1, #b do
			cb = cb + (b[i].motif.cost or 0)
		end
		if ca ~= cb then
			return ca < cb
		end
		return #a < #b
	end)

	local function combo_over_cap(vars)
		if not used then
			return false
		end
		for i = 1, #vars do
			if (used[vars[i].motif.name] or 0) >= hard_cap then
				return true
			end
		end
		return false
	end
	local function try_combos(allow_over_cap)
		for ci = 1, #combos do
			local vars = combos[ci]
			if (allow_over_cap or not combo_over_cap(vars)) and covers(vars[1].ports_L, entry_row - 1, entry_row + 1) then
				local ports_ok = true
				for i = 1, #vars - 1 do
					if overlap(vars[i].ports_R, vars[i + 1].ports_L) < min_ov then
						ports_ok = false
						break
					end
				end
				if ports_ok then
					local last_ports = vars[#vars].ports_R
					local parts = {}
					for i = 1, #vars do
						local v = vars[i]
						parts[i] = {
							motif = v.motif,
							flip = v.flip,
							grid = v.grid,
							ports_L = v.ports_L,
							ports_R = v.ports_R,
						}
					end
					local gate_order = {}
					for g = gmin, gmax do
						if covers(last_ports, g - 1, g + 1) then
							gate_order[#gate_order + 1] = g
						end
					end
					table.sort(gate_order, function(a, b)
						local da, db = math.abs(a - entry_row), math.abs(b - entry_row)
						local a2, b2 = da >= 2, db >= 2
						if a2 ~= b2 then
							return a2
						end
						return da > db
					end)
					for gi = 1, #gate_order do
						local gate = gate_order[gi]
						fill_water_from_parts(parts, gate)
						reach_scratch()
						if comfort_reaches_gate(entry_row, gate) then
							local cand = cand_from_parts(parts, gate, is_breath(n))
							if (cand.red or 0) <= (config.GEN3_RED_MAX or 10) + (allow_over_cap and 40 or 0) then
								local def = build_def_from_cand(cand, seed, n, entry_y, attempt)
								local t_bot0 = os.clock()
								local prepared = level.prepare_def(def)
								local bot_ok = select(1, bot.can_clear(prepared, entry_y, { fast = true }))
								M._prof.bot = M._prof.bot + (os.clock() - t_bot0) * 1000
								if bot_ok then
									route_from_reach(def, entry_y)
									return def
								end
							end
						end
					end
				end
			end
		end
		return nil
	end
	local def = try_combos(false)
	if def then
		return def
	end
	return try_combos(true)
end

function M.segment_raw(seed, n, entry_y, opts)
	opts = opts or {}
	local attempt = opts.attempt or 0
	entry_y = clamp(entry_y or 135, config.START_Y_MIN, config.START_Y_MAX)
	local rng = bot.rng_new(mix_seed(seed, n, entry_y, attempt))
	local entry_row = entry_to_motif_row(entry_y)
	local tries = config.GEN3_TRIES or 600
	-- Later attempts get more tries.
	if attempt > 0 then
		tries = tries + attempt * 100
	end
	local force_trap = force_trap_needed(opts)
	local block_trap = should_block_trap(opts) and not force_trap
	local collect_opts = { block_trap = block_trap, force_trap = force_trap, used = opts.used }
	local cands = collect_candidates(rng, n, entry_row, tries, collect_opts)
	if #cands == 0 then
		-- Fallback: a looser entrance (±2).
		for delta = 1, 2 do
			for _, er in ipairs({ entry_row - delta, entry_row + delta }) do
				if er >= 1 and er <= ROWS - 2 then
					local more = collect_candidates(rng, n, er, math.floor(tries / 2), collect_opts)
					for i = 1, #more do
						cands[#cands + 1] = more[i]
					end
				end
			end
			if #cands > 0 then
				break
			end
		end
	end

	local recent = opts.recent
	local used = opts.used
	local scored = {}
	for i = 1, #cands do
		scored[i] = { c = cands[i], s = score_candidate(cands[i], rng, recent, used) }
	end
	table.sort(scored, function(a, b)
		return a.s < b.s
	end)
	local top_k = math.min(config.GEN3_TOP_K or 5, #scored)
	local chosen = {}
	for i = 1, top_k do
		chosen[i] = scored[i].c
	end
	-- A little randomness: sometimes swap #1 with #2..K
	if top_k > 1 and rng:next() < 0.35 then
		local j = rng:int(2, top_k)
		chosen[1], chosen[j] = chosen[j], chosen[1]
	end
	if #chosen == 0 then
		-- Empty pool: a placeholder; step_job uses guaranteed_fallback.
		return {
			id = n,
			gate_y = entry_y,
			motifs = {},
			_candidates = {},
			gen_version = 3,
		}
	end
	local def = build_def_from_cand(chosen[1], seed, n, entry_y, attempt)
	def.route = {
		{ x = config.SHIP_SPAWN_X or 24, y = entry_y },
		{ x = config.GATE_X or 456, y = def.gate_y },
	}
	def._candidates = chosen
	return def
end

function M.begin_job(seed, n, entry_y, opts)
	opts = opts or {}
	return {
		seed = seed,
		n = n,
		entry_y = entry_y or 135,
		attempt = 0,
		cand_i = 1,
		max_attempts = opts.max_attempts or config.GEN3_MAX_ATTEMPTS or config.GEN_MAX_ATTEMPTS or 48,
		t0 = os.clock(),
		accepted_first = false,
		recent = opts.recent,
		used = opts.used,
		prev_trap = opts.prev_trap == true,
		since_trap = opts.since_trap or 0,
		force_trap = force_trap_needed(opts),
		tutorial = opts.tutorial,
		rerolls = 0,
		-- Spend GEN3_MAX_ATTEMPTS before the fallback (comfort + recent reject a lot).
		max_rerolls = opts.max_rerolls or config.GEN3_MAX_REROLLS or 16,
		_defs = nil,
	}
end

local function finish_ok(job, def, reason, extra)
	local prepared = level.prepare_def(def)
	local ms = (os.clock() - job.t0) * 1000
	prepared.route = def.route
	prepared.red = def.red
	prepared.motifs = def.motifs
	prepared.motif_flips = def.motif_flips
	prepared.motif_cost = def.motif_cost
	prepared.motif_budget = def.motif_budget
	prepared.pickup_slots = def.pickup_slots
	prepared.pickup = def.pickup
	prepared.breath = def.breath
	prepared.obst_budget = def.obst_budget
	prepared.obst_spent = def.obst_spent
	prepared._bounds = def._bounds
	prepared._fwd = def._fwd
	prepared._bwd = def._bwd
	prepared._trap_cols = def._trap_cols
	prepared._cand_gate = def._cand_gate
	local fallback = (extra and extra.fallback) or reason == "fallback"
	return true, prepared, {
		ok = true,
		attempts = job.attempt,
		accepted_first = (job.attempt == 1) and not fallback,
		gen_ms = ms,
		reason = reason,
		fallback = fallback,
	}
end

local function step_job_sync(job)
	if not job then
		return true, nil, { ok = false }
	end
	if not job._defs then
		-- Relax: drop recent/used. prev_trap / since_trap stay (TRAP_GAP / EVERY).
		local recent_opt, used_opt = job.recent, job.used
		if job.rerolls >= 1 then
			recent_opt, used_opt = nil, nil
		end
		local def = M.segment_raw(job.seed, job.n, job.entry_y, {
			attempt = job.rerolls,
			recent = recent_opt,
			used = used_opt,
			prev_trap = job.prev_trap,
			since_trap = job.since_trap,
			force_trap = job.force_trap,
		})
		job._defs = def._candidates or {}
		job._raw0 = def
		job.cand_i = 1
	end

	local max_att = job.max_attempts
	while job.cand_i <= #job._defs and job.attempt < max_att do
		local cand = job._defs[job.cand_i]
		job.cand_i = job.cand_i + 1
		job.attempt = job.attempt + 1
		maybe_yield()
		local def = build_def_from_cand(cand, job.seed, job.n, job.entry_y, job.attempt)
		if (def.red or 0) > (config.GEN3_RED_MAX or 10) then
			return false, nil, nil
		end
		-- Const + bot on bare terrain (obstacles come after acceptance, in finish_ok).
		route_from_reach(def, job.entry_y)
		local ok, reason = true, "ok"
		if const_phase0_clears(def, job.entry_y) then
			ok, reason = false, "const"
		else
			local t_bot0 = os.clock()
			ok = bot_ok_fast(def, job.entry_y)
			M._prof.bot = M._prof.bot + (os.clock() - t_bot0) * 1000
			if not ok then
				reason = "bot"
			else
				def._obst_bot_ok = true -- bare terrain is OK; decorate overwrites this
			end
		end
		if not ok and reason == "const" and cand.parts then
			-- A different gate row: ports from the last motif's cache, reach only for the alts.
			local last = cand.parts[#cand.parts]
			local last_ports = last.ports_R or ports(last.grid, #last.grid[1])
			local entry_row = entry_to_motif_row(job.entry_y)
			local alts = {}
			local gmin, gmax = gate_row_min(), gate_row_max()
			for g = gmin, gmax do
				if g ~= cand.gate and covers(last_ports, g - 1, g + 1) and math.abs(g - entry_row) >= 2 then
					alts[#alts + 1] = g
				end
			end
			table.sort(alts, function(a, b)
				return math.abs(a - entry_row) > math.abs(b - entry_row)
			end)
			for ai = 1, math.min(2, #alts) do
				local g = alts[ai]
				local alt = {
					parts = cand.parts,
					bounds = cand.bounds,
					trap_cols = cand.trap_cols,
					breath = cand.breath,
					cost = cand.cost,
					gate = g,
				}
				fill_water_from_parts(cand.parts, g)
				local t_r0 = os.clock()
				reach_scratch()
				M._prof.reach = M._prof.reach + (os.clock() - t_r0) * 1000
				local red, reaches = 0, false
				local trap = cand.trap_cols or {}
				for xx = 0, COLS - 1 do
					for y = 0, ROWS - 1 do
						if FWD[xx][y] and not BWD[xx][y] and not trap[xx] then
							red = red + 1
						end
					end
				end
				for y = 0, ROWS - 1 do
					if FWD[COLS - 1][y] then
						reaches = true
						break
					end
				end
				local comfort = comfort_reaches_gate(entry_row, g)
				if reaches and comfort and red <= (config.GEN3_RED_MAX or 10) then
					local rows = {}
					for r = 0, ROWS - 1 do
						local chunks = {}
						for i = 1, #cand.parts do
							chunks[i] = cand.parts[i].grid[r + 1]
						end
						chunks[#cand.parts + 1] = (g - 1 <= r and r <= g + 1) and "..." or "###"
						rows[r + 1] = table.concat(chunks)
					end
					alt.rows = rows
					alt.red = red
					alt.fwd = copy_bool_grid(FWD)
					alt.bwd = copy_bool_grid(BWD)
					def = build_def_from_cand(alt, job.seed, job.n, job.entry_y, job.attempt)
					route_from_reach(def, job.entry_y)
					if not const_phase0_clears(def, job.entry_y) then
						local t_b0 = os.clock()
						local bot_ok = bot_ok_fast(def, job.entry_y)
						M._prof.bot = M._prof.bot + (os.clock() - t_b0) * 1000
						if bot_ok then
							def._obst_bot_ok = true
							ok, reason = true, "ok"
							break
						end
					end
				end
			end
		end
		if ok then
			-- Lesson 1: the gate is at a different height from the entrance (min TUTORIAL_GATE_DY).
			if job.tutorial == 1 and cand.parts then
				local need = config.TUTORIAL_GATE_DY or 40
				if math.abs((def.gate_y or job.entry_y) - job.entry_y) < need then
					local last = cand.parts[#cand.parts]
					local last_ports = last.ports_R or ports(last.grid, #last.grid[1])
					local entry_row = entry_to_motif_row(job.entry_y)
					local gmin, gmax = gate_row_min(), gate_row_max()
					local alts = {}
					for g = gmin, gmax do
						local gy = motif_row_to_ty(g) * TILE + TILE * 0.5
						if math.abs(gy - job.entry_y) >= need and covers(last_ports, g - 1, g + 1) then
							alts[#alts + 1] = g
						end
					end
					table.sort(alts, function(a, b)
						local ya = motif_row_to_ty(a) * TILE + TILE * 0.5
						local yb = motif_row_to_ty(b) * TILE + TILE * 0.5
						return math.abs(ya - job.entry_y) > math.abs(yb - job.entry_y)
					end)
					for ai = 1, #alts do
						local g = alts[ai]
						local alt = {
							parts = cand.parts,
							bounds = cand.bounds,
							trap_cols = cand.trap_cols,
							breath = cand.breath,
							cost = cand.cost,
							gate = g,
						}
						fill_water_from_parts(cand.parts, g)
						reach_scratch()
						local red, reaches = 0, false
						local trap = cand.trap_cols or {}
						for xx = 0, COLS - 1 do
							for y = 0, ROWS - 1 do
								if FWD[xx][y] and not BWD[xx][y] and not trap[xx] then
									red = red + 1
								end
							end
						end
						for y = 0, ROWS - 1 do
							if FWD[COLS - 1][y] then
								reaches = true
								break
							end
						end
						if reaches and comfort_reaches_gate(entry_row, g) and red <= (config.GEN3_RED_MAX or 10) then
							local rows = {}
							for r = 0, ROWS - 1 do
								local chunks = {}
								for i = 1, #cand.parts do
									chunks[i] = cand.parts[i].grid[r + 1]
								end
								chunks[#cand.parts + 1] = (g - 1 <= r and r <= g + 1) and "..." or "###"
								rows[r + 1] = table.concat(chunks)
							end
							alt.rows = rows
							alt.red = red
							alt.fwd = copy_bool_grid(FWD)
							alt.bwd = copy_bool_grid(BWD)
							local ndef = build_def_from_cand(alt, job.seed, job.n, job.entry_y, job.attempt)
							route_from_reach(ndef, job.entry_y)
							if not const_phase0_clears(ndef, job.entry_y) and bot_ok_fast(ndef, job.entry_y) then
								ndef._obst_bot_ok = true
								def = ndef
								break
							end
						end
					end
				end
			end
			local tut_opts = { tutorial = job.tutorial }
			local rng = bot.rng_new(mix_seed(job.seed, job.n, job.entry_y, job.attempt + 5000))
			decorate_def(def, rng, job.n, job.entry_y, tut_opts)
			ok, reason = validate(def, job.entry_y, tut_opts)
			if ok then
				return finish_ok(job, def, reason)
			end
			-- Tutorial: no bare segment — the lesson requirements have to stay.
			if job.tutorial then
				return false, nil, nil
			end
			-- Decorate broke the bot: drop obstacles (bare terrain already cleared).
			def.rocks, def.whirlpools, def.currents = {}, {}, {}
			def.pickup = nil
			def.obst_spent = 0
			def._obst_bot_ok = true
			route_from_reach(def, job.entry_y)
			return finish_ok(job, def, "ok")
		end
		return false, nil, nil
	end

	-- Top-K pool exhausted: reroll (next top-5 from a new draw).
	if job.rerolls < (job.max_rerolls or 8) and job.attempt < max_att then
		job.rerolls = job.rerolls + 1
		job._defs = nil
		return false, nil, nil
	end

	-- Guaranteed fallback layout (open/channel); never an unchecked segment.
	job.attempt = job.attempt + 1
	local fb = build_guaranteed_fallback(job.seed, job.n, job.entry_y, job.attempt, job.used)
	if not fb then
		assert(
			false,
			string.format(
				"gen3 fallback failed: no open/channel layout clears bot (seed=%s n=%s entry=%.1f)",
				tostring(job.seed),
				tostring(job.n),
				job.entry_y or 0
			)
		)
	end
	do
		local tut_opts = { tutorial = job.tutorial }
		local rng_fb = bot.rng_new(mix_seed(job.seed, job.n, job.entry_y, job.attempt + 9000))
		decorate_def(fb, rng_fb, job.n, job.entry_y, tut_opts)
		if job.tutorial then
			local vok = select(1, validate(fb, job.entry_y, tut_opts))
			if not vok then
				-- Last resort: keep what came out; seeds still have to pass validate.
				fb._obst_bot_ok = bot_ok_fast(fb, job.entry_y)
			end
		elseif not fb._obst_bot_ok then
			fb.rocks, fb.whirlpools, fb.currents = {}, {}, {}
			fb.pickup = nil
			fb._obst_bot_ok = true
			route_from_reach(fb, job.entry_y)
		end
	end
	return finish_ok(job, fb, "fallback", { fallback = true })
end

--- One slice of work (up to GEN3_SLICE_MS) per call. → done, def, meta.
-- On coroutine error: log once, mark the job failed, return done with meta.ok = false.
-- A later step_job on the same job does not resume the dead coroutine.
function M.step_job(job)
	if not job then
		return true, nil, { ok = false }
	end
	if job.failed then
		return true, nil, { ok = false, error = job.fail_msg }
	end
	if not job.co then
		job.co = coroutine.create(function()
			-- Test hook: force a slice error without touching live generation.
			if job._test_error then
				error(job._test_error)
			end
			while true do
				local done, def, meta = step_job_sync(job)
				if done then
					return def, meta
				end
				maybe_yield()
			end
		end)
	end
	if coroutine.status(job.co) == "dead" then
		-- Finished earlier without a stored result (should not happen); treat as failure.
		job.failed = true
		job.fail_msg = job.fail_msg or "dead coroutine"
		return true, nil, { ok = false, error = job.fail_msg }
	end
	slice.active = true
	slice.t0 = os.clock()
	slice.ms = config.GEN3_SLICE_MS or 4
	local ok, def, meta = coroutine.resume(job.co)
	slice.active = false
	if not ok then
		local err = def
		local tb = debug.traceback(job.co, tostring(err))
		print("gen3.step_job error:\n" .. tb)
		job.failed = true
		job.fail_msg = tostring(err)
		job.co = nil
		return true, nil, { ok = false, error = job.fail_msg }
	end
	if coroutine.status(job.co) == "dead" then
		return true, def, meta
	end
	return false, nil, nil
end

function M.segment(seed, n, entry_y, opts)
	M._prof = { ports = 0, reach = 0, bot = 0 }
	local job = M.begin_job(seed, n, entry_y, opts)
	while true do
		local done, def, meta = step_job_sync(job)
		if done then
			if meta then
				meta.prof = {
					ports = M._prof.ports,
					reach = M._prof.reach,
					bot = M._prof.bot,
				}
			end
			return def, meta
		end
	end
end

M.mix_seed = mix_seed
M.is_breath = is_breath
M.budget = budget
M.obst_budget = obst_budget
M.force_trap_needed = force_trap_needed
M.entry_to_motif_row = entry_to_motif_row
M.motif_row_to_ty = motif_row_to_ty
M.ty_to_motif_row = ty_to_motif_row
M.COLS = COLS
M.ROWS = ROWS
M.MOTIF_COLS = MOTIF_COLS
M.reach = reach
M.ports = ports
M.is_land_ch = is_land_ch
M.KIND_BY_NAME = KIND_BY_NAME
M.recent_blocks_trap = recent_blocks_trap
M.should_block_trap = should_block_trap
M.def_has_trap = def_has_trap
M.comfort_reaches_gate = comfort_reaches_gate
M.comfort_cell_ok = comfort_cell_ok
M.gate_row_min = gate_row_min
M.gate_row_max = gate_row_max
M.dist_to_route = dist_to_route
M.WATER = WATER -- comfort tests fill this via M.reach

return M
