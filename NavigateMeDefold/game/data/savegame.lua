-- Best-run save (Defold sys.save): segments and routes for the map.

local M = {}

local SAVE_NAME = "best_run"

local function save_path()
	return sys.get_save_file("navigate-me", SAVE_NAME)
end

--- Serializes visited segments (route, hits, land, memory) into a sys.save table.
function M.pack_run(run)
	if not run then
		return nil
	end
	local segs = {}
	local lim = math.max(run.best_segment or 1, run.segment_n or 1)
	for n = 1, lim do
		local seg = run.segments[n]
		if seg and seg.def then
			local trails = {}
			for ship_i, trail in pairs(seg.trails or {}) do
				local pts = {}
				for ti = 1, #trail do
					pts[ti] = { x = trail[ti].x, y = trail[ti].y, t = trail[ti].t }
				end
				trails[tostring(ship_i)] = pts
			end
			local hits = {}
			for hi = 1, #(seg.hits or {}) do
				local h = seg.hits[hi]
				hits[hi] = { x = h.x, y = h.y, kind = h.kind }
			end
			-- Legacy wrecks → hits
			for wi = 1, #(seg.wrecks or {}) do
				local w = seg.wrecks[wi]
				hits[#hits + 1] = { x = w.x, y = w.y, kind = "wreck" }
			end
			local mem_keys = {}
			if seg.memory and seg.memory.seen then
				for k, v in pairs(seg.memory.seen) do
					if v then
						mem_keys[#mem_keys + 1] = k
					end
				end
			end
			segs[n] = {
				n = n,
				entry_y = seg.entry_y,
				gate_y = seg.gate_y,
				land = seg.def.land,
				rocks = seg.def.rocks,
				whirlpools = seg.def.whirlpools,
				currents = seg.def.currents,
				deco_chars = seg.def.deco_chars,
				trails = trails,
				hits = hits,
				mem_keys = mem_keys,
				mem_cell = seg.memory and seg.memory.cell or 4,
				mem_cols = seg.memory and seg.memory.cols or 0,
				mem_rows = seg.memory and seg.memory.rows or 0,
			}
		end
	end
	return {
		best_segments = run.best_segment or 1,
		seed = run.seed or 0,
		ship_reach = {
			run.ship_reach[1] or run.best_segment or 1,
		},
		hp = run.hull and run.hull.hp or 0,
		segments = segs,
	}
end

function M.save_best(run)
	local data = M.pack_run(run)
	if not data then
		return false
	end
	local ok = sys.save(save_path(), data)
	return ok == true or ok == nil -- older Defold may return nil on success
end

function M.load_best()
	local path = save_path()
	local data = sys.load(path)
	if not data or not data.best_segments then
		return nil
	end
	return data
end

function M.has_best()
	return M.load_best() ~= nil
end

--- Rebuilds a minimal run for the map and the BEST RUN screen (status run_over).
function M.inflate_run(data)
	if not data or not data.segments then
		return nil
	end
	local hull = require("game.logic.hull")
	local run = {
		mode = "watch",
		seed = data.seed or 0,
		segment_n = data.best_segments or 1,
		ship_index = 1,
		best_segment = data.best_segments or 1,
		status = "run_over",
		map_scroll = 1e9,
		phase = 0,
		segments = {},
		visited = {},
		voyage_times = {},
		ship_reach = {
			(data.ship_reach and data.ship_reach[1]) or data.best_segments or 1,
		},
		message = "BEST RUN",
		level = nil,
		gen_job = nil,
		hull = hull.new({ hp = data.hp or 0 }),
		_from_best = true,
	}
	run.hull.hp = data.hp or 0
	local max_n = 0
	for n, s in pairs(data.segments) do
		local ni = tonumber(n) or n
		if type(ni) == "number" and s then
			if ni > max_n then
				max_n = ni
			end
			local trails = {}
			for k, pts in pairs(s.trails or {}) do
				local ship_i = tonumber(k) or k
				trails[ship_i] = pts
			end
			local seen = {}
			for i = 1, #(s.mem_keys or {}) do
				seen[s.mem_keys[i]] = true
			end
			local hits = s.hits or {}
			-- Legacy: wrecks as hits
			if #(hits) == 0 and s.wrecks then
				for wi = 1, #s.wrecks do
					local w = s.wrecks[wi]
					hits[#hits + 1] = { x = w.x, y = w.y, kind = "wreck" }
				end
			end
			run.segments[ni] = {
				n = ni,
				entry_y = s.entry_y or 135,
				gate_y = s.gate_y or 135,
				def = {
					land = s.land,
					rocks = s.rocks or {},
					whirlpools = s.whirlpools or {},
					currents = s.currents or {},
					deco_chars = s.deco_chars,
					gate_y = s.gate_y or 135,
					seed = data.seed,
					segment_n = ni,
				},
				wrecks = {},
				hits = hits,
				trails = trails,
				memory = {
					cell = s.mem_cell or 4,
					cols = s.mem_cols or 0,
					rows = s.mem_rows or 0,
					seen = seen,
				},
			}
			run.visited[#run.visited + 1] = ni
		end
	end
	table.sort(run.visited)
	if max_n > 0 then
		run.best_segment = math.max(run.best_segment or 1, max_n)
		run.segment_n = max_n
	end
	return run
end

return M
