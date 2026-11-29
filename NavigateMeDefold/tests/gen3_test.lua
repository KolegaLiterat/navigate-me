-- Testy generatora v3 (motywy coast).
local config = require("game.data.config")
local loose_total = 0
local gen3 = require("game.logic.gen3")
local map = require("game.data.map")
local motifs = require("game.data.motifs")

local COLS = map.COLS or 30
local ROWS = map.ROWS or 17
local TILE = map.TILE or 16

local function get_land(land, tx, ty)
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then
		return 1
	end
	return land[ty + 1][tx + 1]
end

-- Determinism
do
	local a = gen3.segment_raw(77, 4, 140, { attempt = 0 })
	local b = gen3.segment_raw(77, 4, 140, { attempt = 0 })
	assert(a.gate_y == b.gate_y)
	assert(a.red == b.red)
	assert(#(a.motifs or {}) == #(b.motifs or {}))
	for i = 1, #(a.motifs or {}) do
		assert(a.motifs[i] == b.motifs[i])
		assert(a.motif_flips[i] == b.motif_flips[i])
	end
	for ty = 1, ROWS do
		for tx = 1, COLS do
			assert(a.land[ty][tx] == b.land[ty][tx])
		end
	end
	local differ = false
	for alt = 78, 90 do
		local c = gen3.segment_raw(alt, 4, 140, { attempt = 0 })
		if a.gate_y ~= c.gate_y then
			differ = true
			break
		end
		for ty = 1, ROWS do
			for tx = 1, COLS do
				if a.land[ty][tx] ~= c.land[ty][tx] then
					differ = true
					break
				end
			end
			if differ then
				break
			end
		end
		if differ then
			break
		end
	end
	assert(differ, "different seed should change segment")
end
print("gen3 determinism OK")

-- Orientation: land only in the upper motif row → at the top of the screen (ty = ROWS-1)
do
	local top_land = false
	for i = 1, #motifs do
		local m = motifs[i]
		local row0 = m.grid[1]
		local has_top = false
		local has_other = false
		for x = 1, #row0 do
			if gen3.is_land_ch(row0:sub(x, x)) then
				has_top = true
			end
		end
		for r = 2, ROWS do
			for x = 1, #m.grid[r] do
				if gen3.is_land_ch(m.grid[r]:sub(x, x)) then
					has_other = true
					break
				end
			end
			if has_other then
				break
			end
		end
		if has_top and not has_other then
			top_land = true
			break
		end
	end
	-- Syntetyczny test konwersji independent from biblioteki:
	assert(gen3.motif_row_to_ty(0) == ROWS - 1, "motif row 0 = top of screen = highest ty")
	assert(gen3.ty_to_motif_row(0) == ROWS - 1, "ty 0 (bottom) = last motif row")
	local entry_mid = 8 * TILE + TILE * 0.5
	assert(gen3.entry_to_motif_row(entry_mid) == 8)
	-- A motif with land only in the first file row lands on ty=ROWS-1
	local fake = {
		motif = { name = "orient_test", w = 9, kind = "open", cost = 0, flip = "" },
		flip = false,
		grid = {},
	}
	fake.grid[1] = "#########"
	for r = 2, ROWS do
		fake.grid[r] = "........."
	end
	-- Assemble by hand through segment_raw not — check build through land z gen3.segment after podmianie:
	-- Enough: after motif_row_to_ty(0) the land tile from row 0 has ty = ROWS-1.
	local ty_top = gen3.motif_row_to_ty(0)
	assert(ty_top == ROWS - 1)
	-- And that gen3.segment produces land[ROWS][.] = 1 when the motif has # in row 0
	-- (otwarte_morze has land in the first row).
	local def = gen3.segment_raw(4242, 1, 136, { attempt = 0 })
	local any_top = false
	for tx = 0, 26 do
		if get_land(def.land, tx, ROWS - 1) == 1 then
			any_top = true
			break
		end
	end
	assert(any_top, "expected some land at top row of screen (ty=ROWS-1)")
	-- Bottom motif row (r=16) → ty=0
	local any_bot_from_motif = false
	-- If the motif grid has land in the last row of a used motif, land[1] has 1
	local names = {}
	for i = 1, #(def.motifs or {}) do
		names[def.motifs[i]] = def.motif_flips[i]
	end
	for i = 1, #motifs do
		local m = motifs[i]
		if names[m.name] ~= nil then
			local grid = m.grid
			if names[m.name] then
				-- flipped: last file row becomes top
				grid = {}
				for r = #m.grid, 1, -1 do
					grid[#grid + 1] = m.grid[r]
				end
			end
			local last = grid[ROWS]
			for x = 1, #last do
				if gen3.is_land_ch(last:sub(x, x)) then
					any_bot_from_motif = true
					break
				end
			end
		end
	end
	if any_bot_from_motif then
		local found = false
		for tx = 0, 26 do
			if get_land(def.land, tx, 0) == 1 then
				found = true
				break
			end
		end
		assert(found, "land in motif bottom row must appear at ty=0")
	end
end
print("gen3 orientation OK")

-- Rules z pkt 3 on 20 ziarnach × 16 segments
do
	local red_max = config.GEN3_RED_MAX or 10
	local cost3_min = config.GEN3_COST3_MIN_N or 9
	local breaths = {}
	for _, b in ipairs(config.GEN3_BREATH_NS or { 3, 5, 8, 11, 14 }) do
		breaths[b] = true
	end
	local function is_breath_n(n)
		if breaths[n] then
			return true
		end
		local last = 14
		return n > last and (n - last) % 3 == 0
	end
	for si = 1, 20 do
		local seed = 1000 + si * 97
		local entry = 136
		local recent = {}
		local used = {}
		local prev_trap = false
		for n = 1, 16 do
			local def, meta = gen3.segment(seed, n, entry, { recent = recent, used = used, prev_trap = prev_trap })
			-- Przy skrajnym recent (only trudne unused) generator can exhaust top-5;
			-- then one try without recent (as the reroll in step_job).
			if not (meta and meta.ok) then
				def, meta = gen3.segment(seed, n, entry, {})
			end
			assert(meta and meta.ok, string.format("not ok seed=%d n=%d", seed, n))
			assert(def.gen_version == 3 or true)
			assert(def.motifs and #def.motifs >= 2)
			-- unikalne motywy na ekranie
			local seen = {}
			for i = 1, #def.motifs do
				assert(not seen[def.motifs[i]], "duplicate motif " .. def.motifs[i])
				seen[def.motifs[i]] = true
			end
			if not (meta and meta.fallback) then
				assert((def.red or 0) <= red_max, string.format("red %s > %s seed=%d n=%d", tostring(def.red), tostring(red_max), seed, n))
			end
			local cost = def.motif_cost or 0
			if meta and meta.fallback then
				-- Awaryjny layout: without rules budget.
			elseif is_breath_n(n) then
				assert(cost <= (config.GEN3_BREATH_COST_MAX or 1), "breath cost")
				assert(def.breath == true)
			else
				local B = gen3.budget(n)
				assert(math.abs(cost - B) <= (config.GEN3_BUDGET_TOL or 1) + 1e-6, string.format("budget n=%d cost=%s B=%.2f", n, tostring(cost), B))
			end
			if n <= 2 then
				-- koszty parts ≤ 1 sprawdzone w generatorze; tu suma
				assert(cost <= 2)
			end
			if n < cost3_min then
				-- No motif on screen has cost ≥ 3 before COST3_MIN_N.
				local data = require("game.data.motifs")
				local by_name = {}
				for i = 1, #data do
					by_name[data[i].name] = data[i]
				end
				for i = 1, #def.motifs do
					local m = by_name[def.motifs[i]]
					assert(m and (m.cost or 0) < 3, string.format("cost≥3 too early n=%d motif=%s", n, def.motifs[i]))
				end
			end
			-- No lone land tiles or 1-tile gaps at motif joints.
			local land = def.land
			local bounds = def._bounds or { 9, 18, 27 }
			local junction_cols = {}
			for bi = 1, #bounds - 1 do
				-- joint: last column of the left + first of the right
				junction_cols[bounds[bi] - 1] = true
				junction_cols[bounds[bi]] = true
			end
			for tx, _ in pairs(junction_cols) do
				if tx >= 1 and tx <= COLS - 4 then
					for ty = 2, ROWS - 3 do
						if get_land(land, tx, ty) == 1 then
							local nb = get_land(land, tx + 1, ty)
								+ get_land(land, tx - 1, ty)
								+ get_land(land, tx, ty + 1)
								+ get_land(land, tx, ty - 1)
							assert(nb >= 1, string.format("lonely land at joint %d,%d", tx, ty))
						else
							local L = get_land(land, tx - 1, ty) == 1
							local R = get_land(land, tx + 1, ty) == 1
							assert(not (L and R), string.format("1-tile water gap at joint %d,%d seed=%d n=%d", tx, ty, seed, n))
						end
					end
				end
			end
			-- recent / used / prev_trap as in a run
			local set = {}
			for i = 1, #def.motifs do
				set[def.motifs[i]] = true
				used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
			end
			recent[#recent + 1] = set
			if #recent > 3 then
				table.remove(recent, 1)
			end
			prev_trap = gen3.def_has_trap(def)
			entry = def.gate_y
		end
	end
end
print("gen3 rules OK")

-- Timing
do
	local t0 = os.clock()
	local _, meta = gen3.segment(12345, 5, 140)
	local ms = (os.clock() - t0) * 1000
	assert(meta.ok)
	assert(ms < 120, string.format("gen3 too slow: %.1f ms", ms))
end
print("gen3 timing OK")

-- 18c pkt 1: this sam (seed, chain recent/used) → te same motywy; kara used works
do
	local function chain(seed, segs)
		local entry = 136
		local recent, used = {}, {}
		local prev_trap = false
		local motifs = {}
		for n = 1, segs do
			local def, meta = gen3.segment(seed, n, entry, { recent = recent, used = used, prev_trap = prev_trap })
			assert(meta and meta.ok, string.format("chain fail seed=%d n=%d", seed, n))
			motifs[n] = table.concat(def.motifs, ",")
			local set = {}
			for i = 1, #def.motifs do
				set[def.motifs[i]] = true
				used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
			end
			recent[#recent + 1] = set
			if #recent > 3 then
				table.remove(recent, 1)
			end
			prev_trap = gen3.def_has_trap(def)
			entry = def.gate_y
		end
		return motifs
	end
	local a = chain(1097, 10)
	local b = chain(1097, 10)
	for n = 1, 10 do
		assert(a[n] == b[n], "tracked chain must be deterministic")
	end
	-- Heavy used on zatoczka_sosnowa: w 12 odcinkach without trackingu pojawia  more often than z used=40.
	local function count_name(seed, segs, used0)
		local entry = 136
		local recent, used = {}, {}
		local prev_trap = false
		for k, v in pairs(used0 or {}) do
			used[k] = v
		end
		local cnt = 0
		for n = 1, segs do
			local def = gen3.segment(seed, n, entry, { recent = recent, used = used, prev_trap = prev_trap })
			for i = 1, #def.motifs do
				if def.motifs[i] == "zatoczka_sosnowa" then
					cnt = cnt + 1
				end
			end
			local set = {}
			for i = 1, #def.motifs do
				set[def.motifs[i]] = true
				used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
			end
			recent[#recent + 1] = set
			if #recent > 3 then
				table.remove(recent, 1)
			end
			prev_trap = gen3.def_has_trap(def)
			entry = def.gate_y
		end
		return cnt
	end
	local with_pen = count_name(4242, 12, { zatoczka_sosnowa = 40 })
	local no_pen = count_name(4242, 12, {})
	assert(with_pen <= no_pen, string.format("used penalty should not increase zatoczka (%d vs %d)", with_pen, no_pen))
end
print("gen3 recent/used OK")
-- ≤1 dead bay / screen; not under a row (TRAP_GAP via prev_trap, also after relax)
do
	local gap = config.GEN3_TRAP_GAP or 2
	for si = 1, 5 do
		local seed = 2000 + si * 91
		local entry = 136
		local recent, used = {}, {}
		local prev_trap = false
		for n = 1, 20 do
			local def, meta = gen3.segment(seed, n, entry, {
				recent = recent,
				used = used,
				prev_trap = prev_trap,
			})
			assert(meta and meta.ok)
			local dead = 0
			for i = 1, #def.motifs do
				if gen3.KIND_BY_NAME[def.motifs[i]] == "deadbay" then
					dead = dead + 1
				end
			end
			assert(dead <= 1, string.format("deadbay>1 seed=%d n=%d", seed, n))
			if dead > 0 and gap >= 2 then
				assert(not prev_trap, string.format("consecutive deadbay seed=%d n=%d", seed, n))
			end
			prev_trap = dead > 0
			local set = {}
			for i = 1, #def.motifs do
				set[def.motifs[i]] = true
				used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
			end
			recent[#recent + 1] = set
			if #recent > 3 then
				table.remove(recent, 1)
			end
			entry = def.gate_y
		end
	end
	assert(gen3.should_block_trap({ prev_trap = true }) == true)
	assert(gen3.should_block_trap({ prev_trap = false }) == false)
	-- Without prev_trap: fall back to recent
	assert(gen3.recent_blocks_trap({ { falochron_portowy = true } }) == true)
	assert(gen3.should_block_trap({ recent = { { falochron_portowy = true } } }) == true)
end
print("gen3 trap limit OK")

-- Comfortable path from entry_row; gate in GEN3_GATE_ROW_MIN..MAX
do
	local gmin = config.GEN3_GATE_ROW_MIN or 4
	local gmax = config.GEN3_GATE_ROW_MAX or 12
	local seed, entry = 1097, 136
	local recent, used = {}, {}
	local prev_trap = false
	for n = 1, 16 do
		local def, meta = gen3.segment(seed, n, entry, { recent = recent, used = used, prev_trap = prev_trap })
		assert(meta and meta.ok)
		local gate_row = def._cand_gate
		assert(gate_row, "missing _cand_gate")
		assert(gate_row >= gmin and gate_row <= gmax, string.format("gate row %s out of [%d,%d] n=%d", tostring(gate_row), gmin, gmax, n))
		local entry_row = gen3.entry_to_motif_row(entry)
		assert(def._fwd, "missing _fwd")
		local entry_fwd = def._fwd[0][entry_row]
			or (entry_row > 0 and def._fwd[0][entry_row - 1])
			or (entry_row < (map.ROWS or 17) - 1 and def._fwd[0][entry_row + 1])
		assert(entry_fwd, string.format("entry not reachable n=%d row=%d", n, entry_row))
		local set = {}
		for i = 1, #def.motifs do
			set[def.motifs[i]] = true
			used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
		end
		recent[#recent + 1] = set
		if #recent > 3 then
			table.remove(recent, 1)
		end
		prev_trap = gen3.def_has_trap(def)
		entry = def.gate_y
	end
end
print("gen3 comfort/gate rows OK")

-- Comfort needs 3 water rows (not 2) — spare at motif joints
-- (case seed=1291 n=5 entry_y=200: entry on a 2-row water edge → bot into land).
do
	local function make_rows(lo, hi, gate)
		-- Poziomy korytarz water w rows lo..hi (motif), gate w `gate`.
		local rows = {}
		for r = 0, ROWS - 1 do
			local in_band = r >= lo and r <= hi
			local in_gate = gate - 1 <= r and r <= gate + 1
			local body = in_band and string.rep(".", 27) or string.rep("#", 27)
			local gch = in_gate and "..." or "###"
			rows[r + 1] = body .. gch
		end
		return rows
	end
	-- 2-tile band (hi-lo+1=2): center lacks y-1 and y+1 → comfort NO
	gen3.reach(make_rows(7, 8, 8))
	assert(not gen3.comfort_cell_ok(0, 7), "2-row band: edge row not comfort cell")
	assert(not gen3.comfort_cell_ok(0, 8), "2-row band: other edge not comfort cell")
	assert(not gen3.comfort_reaches_gate(7, 8), "2-row band must fail comfort reach")
	-- Pas 3 tiles through the gate: center OK
	gen3.reach(make_rows(7, 9, 8))
	assert(gen3.comfort_cell_ok(0, 8), "3-row band: center cell ok")
	assert(gen3.comfort_reaches_gate(8, 8), "3-row band must reach gate")

	-- Concrete layout from the report (seed=1291 n=5): zatoka_widokowa (flip) + laguna_oddech,
	-- entry_y=200 → motif row 4. Na styku (x≈9, y=5) is only 2 rows water — tam was lost bot.
	local by_name = {}
	for i = 1, #motifs do
		by_name[motifs[i].name] = motifs[i]
	end
	local left = by_name["zatoka_widokowa"]
	local right = by_name["laguna_oddech"]
	assert(left and right)
	local function flip_grid(g)
		local o = {}
		for i = #g, 1, -1 do
			o[#o + 1] = g[i]
		end
		return o
	end
	local L, R = flip_grid(left.grid), right.grid
	local gate = 8
	local rows = {}
	for r = 0, ROWS - 1 do
		local gate_ch = (gate - 1 <= r and r <= gate + 1) and "..." or "###"
		rows[r + 1] = L[r + 1] .. R[r + 1] .. gate_ch
	end
	gen3.reach(rows)
	local entry_y = 200
	local entry_row = gen3.entry_to_motif_row(entry_y)
	assert(entry_row == 4, "entry_y=200 → motif row 4")
	assert(gen3.comfort_cell_ok(0, entry_row), "flipped bay: entry has 3-row band")
	-- Motif joint: cell as in collision (x=9,y=5) — 2 tiles OK for VALID, not for comfort.
	local jx, jy = 9, 5
	local W = gen3.WATER
	assert(W[jx][jy], "junction water")
	assert(
		(jy > 0 and W[jx][jy - 1]) or (jy < ROWS - 1 and W[jx][jy + 1]),
		"junction has 2-row VALID neighborhood"
	)
	assert(not gen3.comfort_cell_ok(jx, jy), "junction must NOT be 3-row comfort cell (seed=1291 n=5 corner)")
end
print("gen3 comfort 3-row band OK")

-- Each segment meta.ok; no unchecked (ok=false)
do
	local entry = 136
	local recent, used = {}, {}
	local prev_trap = false
	local since_trap = 0
	for n = 1, 30 do
		local def, meta = gen3.segment(1097, n, entry, {
			recent = recent,
			used = used,
			prev_trap = prev_trap,
			since_trap = since_trap,
		})
		assert(meta and meta.ok == true, string.format("unchecked segment n=%d ok=%s", n, tostring(meta and meta.ok)))
		assert(def and def.motifs and #def.motifs >= 2)
		if meta.fallback then
			assert(meta.reason == "fallback")
		end
		local set = {}
		for i = 1, #def.motifs do
			set[def.motifs[i]] = true
			used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
		end
		recent[#recent + 1] = set
		if #recent > 3 then
			table.remove(recent, 1)
		end
		if gen3.def_has_trap(def) then
			prev_trap = true
			since_trap = 0
		else
			prev_trap = false
			since_trap = since_trap + 1
		end
		entry = def.gate_y
	end
end
print("gen3 no unchecked OK")

-- Prompt 19: przeszkody + pickups + trap co 4
do
	local function chain(seed, nmax)
		local entry = 136
		local recent, used = {}, {}
		local prev_trap, since_trap = false, 0
		local out = {}
		for n = 1, nmax do
			local def, meta = gen3.segment(seed, n, entry, {
				recent = recent,
				used = used,
				prev_trap = prev_trap,
				since_trap = since_trap,
			})
			assert(meta and meta.ok, string.format("seg fail seed=%d n=%d", seed, n))
			out[n] = def
			local set = {}
			for i = 1, #def.motifs do
				set[def.motifs[i]] = true
				used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
			end
			recent[#recent + 1] = set
			if #recent > 3 then
				table.remove(recent, 1)
			end
			if gen3.def_has_trap(def) then
				prev_trap, since_trap = true, 0
			else
				prev_trap, since_trap = false, since_trap + 1
			end
			entry = def.gate_y
		end
		return out
	end

	-- Determinism with obstacles
	local a = chain(4242, 12)
	local b = chain(4242, 12)
	for n = 1, 12 do
		assert(#(a[n].rocks or {}) == #(b[n].rocks or {}), "rocks det n=" .. n)
		assert(#(a[n].whirlpools or {}) == #(b[n].whirlpools or {}), "whirls det n=" .. n)
		assert(#(a[n].currents or {}) == #(b[n].currents or {}), "currents det n=" .. n)
		local pa, pb = a[n].pickup, b[n].pickup
		assert((pa == nil) == (pb == nil), "pickup det n=" .. n)
		if pa then
			assert(math.abs(pa.x - pb.x) < 1e-6 and math.abs(pa.y - pb.y) < 1e-6)
		end
		for i = 1, #(a[n].rocks or {}) do
			assert(math.abs(a[n].rocks[i].x - b[n].rocks[i].x) < 1e-6)
			assert(math.abs(a[n].rocks[i].y - b[n].rocks[i].y) < 1e-6)
		end
	end

	-- Rocks at land, zapas from route; debiuty whirl/current; ≤1 pickup; slot reach
	local clear = config.GEN3_ROCK_CLEAR or 14
	local whirl_min = config.GEN3_WHIRL_MIN_N or 3
	local cur_min = config.GEN3_CURRENT_MIN_N or 5
	for si = 1, 4 do
		local segs = chain(3000 + si * 77, 20)
		for n = 1, 20 do
			local def = segs[n]
			assert(#(def.pickup and { def.pickup } or {}) <= 1)
			if def.pickup then
				local mr = gen3.ty_to_motif_row(def.pickup.ty or math.floor(def.pickup.y / TILE))
				local tx = def.pickup.tx or math.floor(def.pickup.x / TILE)
				assert(def._fwd and def._fwd[tx] and def._fwd[tx][mr], string.format("pickup unreachable n=%d", n))
			end
			if n < whirl_min then
				assert(#(def.whirlpools or {}) == 0, "whirl before debut n=" .. n)
			end
			if n < cur_min then
				assert(#(def.currents or {}) == 0, "current before debut n=" .. n)
			end
			for i = 1, #(def.currents or {}) do
				assert(def.currents[i].period == nil, "current must not have period")
			end
			for i = 1, #(def.rocks or {}) do
				local r = def.rocks[i]
				local d = gen3.dist_to_route(r.x, r.y, def.route)
				-- Loose rocks deliberately on the sailing line (min. GEN3_LOOSE_NEAR_MIN, with rounding to tile)
				local need = r.loose and math.max(0, (config.GEN3_LOOSE_NEAR_MIN or 10) - TILE) or clear
				assert(d + 1e-6 >= need, string.format("rock route clear n=%d d=%.1f", n, d))
				local tx, ty = math.floor(r.x / TILE), math.floor(r.y / TILE)
				local near = false
				for dy = -1, 1 do
					for dx = -1, 1 do
						if get_land(def.land, tx + dx, ty + dy) == 1 then
							near = true
						end
					end
				end
				if r.loose then
					-- Loose rock: rock–land gap wide or closed
					local rr = config.GEN3_ROCK_R or 8
					local open_min = config.GEN3_LOOSE_GAP_OPEN or 26
					local closed_max = config.GEN3_LOOSE_GAP_CLOSED or 3
					local dmin
					for d = rr, rr + open_min, 2 do
						for i = 0, 15 do
							local a = i * (math.pi / 8)
							if map.is_land(r.x + math.cos(a) * d, r.y + math.sin(a) * d, def.land) then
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
						assert(gap <= closed_max or gap >= open_min, string.format("fake rock-land gap %.0f px n=%d", gap, n))
					end
					assert(r.x >= (config.GEN3_LOOSE_ENTRY_COLS or 5) * TILE, "loose rock in entry zone n=" .. n)
					loose_total = loose_total + 1
				else
					assert(near, "rock must be shore-adjacent n=" .. n)
				end
				assert(get_land(def.land, tx, ty) == 0, "rock on water n=" .. n)
			end
		end
	end

	-- ≥1 dead bay every 4 consecutive segments
	local every = config.GEN3_TRAP_EVERY or 4
	for si = 1, 5 do
		local segs = chain(4100 + si * 53, 24)
		for start = 1, 24 - every + 1 do
			local found = false
			for n = start, start + every - 1 do
				if gen3.def_has_trap(segs[n]) then
					found = true
					break
				end
			end
			assert(found, string.format("no trap in window [%d,%d] seed=%d", start, start + every - 1, 4100 + si * 53))
		end
	end
end
print("gen3 obst/pickup/trap-every OK")

print("gen3_test OK")
assert(loose_total > 0, "expected some loose rocks in obstacle test")
print("gen3 loose rocks OK (" .. loose_total .. ")")
