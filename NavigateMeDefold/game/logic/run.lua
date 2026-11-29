-- Watch-run state: segments, trails, discovery memory, one ship with HP.

local config = require("game.data.config")
local gen = require("game.logic.gen_active")
local level = require("game.logic.level")
local map = require("game.data.map")
local storm = require("game.logic.storm")
local hull = require("game.logic.hull")
local tutorial = require("game.data.tutorial")
local ui_flow = require("game.logic.ui_flow")

local M = {}
local TRAIL_SHIP = 1 -- one ship, one trail per segment

local function cell_key(cx, cy)
	return cy * 10000 + cx
end

local function memory_new()
	local cell = config.MEMORY_CELL or 4
	local cols = math.ceil(config.WORLD_WIDTH / cell)
	local rows = math.ceil(config.WORLD_HEIGHT / cell)
	return {
		cell = cell,
		cols = cols,
		rows = rows,
		-- set: [cell_key] = true
		seen = {},
	}
end

function M.mark_circle(mem, x, y, r)
	if not mem then
		return
	end
	local cell = mem.cell
	local r2 = (r or 0) * (r or 0)
	local c0 = math.floor(x / cell)
	local r0 = math.floor(y / cell)
	local cr = math.ceil((r or 0) / cell) + 1
	for cy = r0 - cr, r0 + cr do
		for cx = c0 - cr, c0 + cr do
			if cx >= 0 and cy >= 0 and cx < mem.cols and cy < mem.rows then
				local mx = (cx + 0.5) * cell
				local my = (cy + 0.5) * cell
				local dx, dy = mx - x, my - y
				if dx * dx + dy * dy <= r2 then
					mem.seen[cell_key(cx, cy)] = true
				end
			end
		end
	end
end

function M.memory_seen(mem, x, y)
	if not mem then
		return false
	end
	local cell = mem.cell
	local cx = math.floor(x / cell)
	local cy = math.floor(y / cell)
	return mem.seen[cell_key(cx, cy)] == true
end

local function note_motifs(run, def)
	if not def or not def.motifs then
		return
	end
	run.motif_recent = run.motif_recent or {}
	run.motif_used = run.motif_used or {}
	local set = {}
	for i = 1, #def.motifs do
		local name = def.motifs[i]
		set[name] = true
		run.motif_used[name] = (run.motif_used[name] or 0) + 1
	end
	-- GEN3: prev_trap / since_trap separate from recent (relax keeps TRAP_GAP / EVERY).
	if gen.def_has_trap and gen.def_has_trap(def) then
		run.prev_trap = true
		run.since_trap = 0
	else
		run.prev_trap = false
		run.since_trap = (run.since_trap or 0) + 1
	end
	run.motif_recent[#run.motif_recent + 1] = set
	if #run.motif_recent > 3 then
		table.remove(run.motif_recent, 1)
	end
end

local function gen_opts(run)
	return {
		recent = run.motif_recent,
		used = run.motif_used,
		prev_trap = run.prev_trap == true,
		since_trap = run.since_trap or 0,
	}
end

local function store_segment(run, n, entry_y, def, meta)
	run.segments[n] = {
		n = n,
		def = def,
		entry_y = entry_y,
		gate_y = def.gate_y,
		wrecks = {}, -- empty (no wrecks); mapdraw reads hits
		hits = {}, -- hit and tow positions on this segment
		trails = {},
		memory = memory_new(),
		gen_meta = meta,
	}
	note_motifs(run, def)
	run.gen_stats = run.gen_stats or { samples = 0, first_ok = 0, attempts_sum = 0, ms_sum = 0, ms_max = 0 }
	local gs = run.gen_stats
	gs.samples = gs.samples + 1
	if meta and meta.accepted_first then
		gs.first_ok = gs.first_ok + 1
	end
	gs.attempts_sum = gs.attempts_sum + ((meta and meta.attempts) or 0)
	gs.ms_sum = gs.ms_sum + ((meta and meta.gen_ms) or 0)
	if meta and (meta.gen_ms or 0) > gs.ms_max then
		gs.ms_max = meta.gen_ms
	end
	if meta and meta.fallback then
		gs.fallback = (gs.fallback or 0) + 1
	end
	return run.segments[n]
end

local function ensure_tutorial_segment(run, lesson_n)
	local seg = run.segments[lesson_n]
	if seg and seg.def then
		return seg
	end
	local L = tutorial.lesson(lesson_n)
	assert(L, "tutorial lesson " .. tostring(lesson_n))
	if run.gen_job and (run.gen_job.store_n or run.gen_job.n) == lesson_n then
		run.gen_job = nil
	end
	local def, meta = gen.segment(L.seed, L.gen_n or 1, L.entry_y, { tutorial = lesson_n })
	return store_segment(run, lesson_n, L.entry_y, def, meta)
end

-- Segments generated for one seed, keyed by "n:entry_y". The menu backdrop
-- run and the run started from it share a seed, so START reuses its segments
-- instead of regenerating them (a generator call costs ~200 ms in the browser).
local seg_cache = { seed = nil, items = {} }

local function deep_copy(v, seen)
	if type(v) ~= "table" then
		return v
	end
	seen = seen or {}
	if seen[v] then
		return seen[v]
	end
	local out = {}
	seen[v] = out
	for k, x in pairs(v) do
		out[deep_copy(k, seen)] = deep_copy(x, seen)
	end
	return setmetatable(out, getmetatable(v))
end

local function cache_get(seed, n, entry_y)
	if seg_cache.seed ~= seed then
		return nil
	end
	local hit = seg_cache.items[n .. ":" .. tostring(entry_y)]
	if hit then
		return deep_copy(hit.def), deep_copy(hit.meta)
	end
end

local function cache_put(seed, n, entry_y, def, meta)
	if seg_cache.seed ~= seed then
		seg_cache.seed = seed
		seg_cache.items = {}
	end
	seg_cache.items[n .. ":" .. tostring(entry_y)] = { def = deep_copy(def), meta = deep_copy(meta) }
end

local function ensure_segment(run, n, entry_y)
	if run.tutorial then
		return ensure_tutorial_segment(run, n)
	end
	local seg = run.segments[n]
	if seg and seg.def then
		return seg
	end
	-- Drop a job for a different segment if it would clash.
	if run.gen_job and run.gen_job.n == n then
		run.gen_job = nil
	end
	-- Only the first segments of a fresh run are cached: their generator
	-- options (recent/used motifs) are the same for every run with this seed.
	local cacheable = n <= 2
	local def, meta
	if cacheable then
		def, meta = cache_get(run.seed, n, entry_y)
	end
	if not def then
		local t0 = os.clock()
		def, meta = gen.segment(run.seed, n, entry_y, gen_opts(run))
		if M.perf_log then
			print(string.format("PERF_GEN sync n=%d %.0fms", n, (os.clock() - t0) * 1000))
		end
		if cacheable then
			cache_put(run.seed, n, entry_y, def, meta)
		end
	end
	return store_segment(run, n, entry_y, def, meta)
end

--- Queue generation of n+1 across later frames (1 step per tick).
local function queue_prefetch(run)
	local cur = run.segments[run.segment_n]
	if not cur then
		return
	end
	local next_n = run.segment_n + 1
	if run.segments[next_n] then
		return
	end
	if run.gen_job and (run.gen_job.store_n or run.gen_job.n) == next_n then
		return
	end
	if run.tutorial then
		-- Lessons are generated synchronously (ensure_tutorial_segment): the sliced job
		-- path does not apply the tutorial constraints (rocks, forced heart).
		return
	end
	local opts = gen_opts(run)
	run.gen_job = gen.begin_job(run.seed, next_n, cur.gate_y or cur.def.gate_y, opts)
end

--- Sync fallback when a sliced job dies with meta.ok = false.
local function recover_segment(run, job)
	local n = job.n
	local entry_y = job.entry_y
	local opts
	if job.tutorial then
		opts = { tutorial = job.tutorial }
	else
		opts = gen_opts(run)
	end
	local box = {}
	local ok = pcall(function()
		box.def, box.meta = gen.segment(job.seed, n, entry_y, opts)
	end)
	if ok and box.def then
		return box.def, box.meta
	end
	-- Last resort: generator fallback with no recent/used filters.
	local ok2 = pcall(function()
		box.def, box.meta = gen.segment(job.seed, n, entry_y, {
			tutorial = job.tutorial,
			prev_trap = opts.prev_trap,
			since_trap = opts.since_trap,
		})
	end)
	if ok2 and box.def then
		if box.meta then
			box.meta.fallback = true
		end
		return box.def, box.meta
	end
	print(string.format(
		"run.tick_gen: sync fallback failed for n=%s seed=%s",
		tostring(n), tostring(job.seed)
	))
	return nil, { ok = false }
end

--- 1–2 generator steps per frame (prefetch must not block a gate crossing).
function M.tick_gen(run, steps)
	steps = steps or 1
	if not run or not run.gen_job then
		return
	end
	for _ = 1, steps do
		local job = run.gen_job
		if not job then
			return
		end
		local t0 = os.clock()
		local done, def, meta = gen.step_job(job)
		if M.perf_log then
			job._perf_ms = (job._perf_ms or 0) + (os.clock() - t0) * 1000
			job._perf_steps = (job._perf_steps or 0) + 1
			local d = (os.clock() - t0) * 1000
			if d > (job._perf_max or 0) then
				job._perf_max = d
			end
			if done then
				print(string.format("PERF_GEN job n=%d total=%.0fms frames=%d max_step=%.0fms",
					job.store_n or job.n or -1, job._perf_ms, job._perf_steps, job._perf_max))
			end
		end
		if done then
			local n = job.store_n or job.n
			local entry_y = job.entry_y
			run.gen_job = nil
			if (not def) or (meta and meta.ok == false) then
				def, meta = recover_segment(run, job)
			end
			if def and not run.segments[n] then
				store_segment(run, n, entry_y, def, meta)
			end
			return
		end
	end
end

local function maybe_inject_storm_test(def)
	local ok, boot = pcall(require, "game.data.boot_level")
	if not ok or type(boot) ~= "table" or not boot.STORM_TEST then
		return
	end
	if def.storm then
		return
	end
	def.storm = storm.make_test()
end

--- Boot CURRENT_TEST: force a current band on the current segment (shots).
-- true → the default band; a table { x1, x2, vy [, y1, y2] }.
local function maybe_inject_current_test(def)
	local ok, boot = pcall(require, "game.data.boot_level")
	if not ok or type(boot) ~= "table" or not boot.CURRENT_TEST then
		return
	end
	local t = boot.CURRENT_TEST
	if type(t) == "table" and t.x1 and t.x2 and t.vy then
		def.currents = {
			{ x1 = t.x1, x2 = t.x2, vy = t.vy, y1 = t.y1, y2 = t.y2 },
		}
	else
		def.currents = { { x1 = 200, x2 = 260, vy = 22 } }
	end
end

--- Boot WHIRL_TEST: force a whirl (true → near the start; table { x, y [, R] }).
local function maybe_inject_whirl_test(def)
	local ok, boot = pcall(require, "game.data.boot_level")
	if not ok or type(boot) ~= "table" or not boot.WHIRL_TEST then
		return
	end
	local t = boot.WHIRL_TEST
	local w
	if type(t) == "table" and t.x and t.y then
		w = { x = t.x, y = t.y, R = t.R or config.WHIRL_R }
	else
		w = { x = 90, y = 135, R = config.WHIRL_R }
	end
	def.whirlpools = { w }
end

local function debug_log_currents(run, def)
	local ok, boot = pcall(require, "game.data.boot_level")
	if not ok or type(boot) ~= "table" then
		return
	end
	if not (boot.CURRENT_TEST or boot.DEBUG_CURRENTS) then
		return
	end
	local cs = def and def.currents
	if not cs or #cs == 0 then
		print(string.format("DEBUG currents: segment %d — none", run.segment_n or 0))
		return
	end
	for i = 1, #cs do
		local c = cs[i]
		print(string.format(
			"DEBUG currents: segment %d [%d] x1=%.0f x2=%.0f vy=%.1f",
			run.segment_n or 0, i, c.x1 or 0, c.x2 or 0, c.vy or 0
		))
	end
end

local function open_level(run, seg, start_y, _wrecks)
	local def = seg.def
	maybe_inject_storm_test(def)
	maybe_inject_current_test(def)
	maybe_inject_whirl_test(def)
	debug_log_currents(run, def)
	local opts = { force_start_y = start_y }
	local state = level.new(def, map, opts)
	-- No wreck obstacles (one ship, with HP).
	state.wrecks = {}
	if state.ship then
		state.ship.color = 1
		state.ship.invuln = 0
	end
	run.level = state
	run.voyage_t = 0
	run.trail_acc = 0
	seg.trails[TRAIL_SHIP] = seg.trails[TRAIL_SHIP] or {}
	return state
end

local function arm_lesson_brief(run, lesson_n)
	run.brief = ui_flow.lesson_brief(lesson_n)
	run.status = "brief"
	if run.hint then
		ui_flow.reset_hint(run.hint)
	end
end

local function arm_done_brief(run)
	run.brief = ui_flow.done_brief()
	run.status = "brief"
end

local function restart_lesson(run)
	local lesson = run.tutorial and run.tutorial.lesson or 1
	local L = tutorial.lesson(lesson)
	run.hull = hull.new()
	run.land_touches = {}
	run.rewind = nil
	run.voyage_t = 0
	run.trail_acc = 0
	run.message = nil
	local seg = ensure_tutorial_segment(run, lesson)
	seg.hits = {}
	seg.trails = {}
	seg.memory = memory_new()
	if seg.def and seg.def.pickup then
		seg.def.pickup.taken = false
	end
	open_level(run, seg, L.entry_y)
	run.events = run.events or {}
	run.events[#run.events + 1] = {
		type = "segment",
		n = lesson,
		entry_y = L.entry_y,
		tutorial_restart = true,
	}
	arm_lesson_brief(run, lesson)
end

function M.new(seed, opts)
	opts = opts or {}
	seed = seed or 1
	local start_n = opts.segment or 1
	local entry_y = opts.entry_y or 135
	local run = {
		mode = "watch",
		seed = seed,
		segment_n = start_n,
		ship_index = TRAIL_SHIP,
		best_segment = start_n,
		status = "playing", -- playing | map | run_over
		map_scroll = 0,
		phase = opts.phase or 0,
		segments = {},
		visited = {}, -- ordered list of segment numbers visited this run (defs exist)
		voyage_times = { [TRAIL_SHIP] = 0 },
		ship_reach = { [TRAIL_SHIP] = start_n },
		finds = opts.finds or 0,
		shift_used = opts.shift_used == true,
		hint = ui_flow.new_hint(),
		message = nil,
		level = nil,
		gen_job = nil,
		gen_stats = { samples = 0, first_ok = 0, attempts_sum = 0, ms_sum = 0, ms_max = 0, fallback = 0 },
		motif_recent = {},
		motif_used = {},
		prev_trap = false,
		since_trap = 0,
		hull = hull.new({ hp = opts.hp }),
	}
	if opts.hp then
		run.hull.hp = opts.hp
	end

	if opts.tutorial then
		local lesson = opts.tutorial_lesson or start_n or 1
		if lesson < 1 then
			lesson = 1
		end
		if lesson > tutorial.count() then
			lesson = tutorial.count()
		end
		run.tutorial = { lesson = lesson }
		run.segment_n = lesson
		run.best_segment = lesson
		run.ship_reach[TRAIL_SHIP] = lesson
		local seg = ensure_tutorial_segment(run, lesson)
		run.visited[1] = lesson
		open_level(run, seg, seg.entry_y)
		-- The next lesson is generated when the player reaches it (not here),
		-- so starting the tutorial costs one generator call.
		arm_lesson_brief(run, lesson)
		return run
	end

	-- Fill 1..start_n (same seed → same defs), entry chained through gate_y.
	local ey = entry_y
	for i = 1, start_n do
		local seg = ensure_segment(run, i, ey)
		ey = seg.gate_y
		run.visited[#run.visited + 1] = i
	end
	local seg = run.segments[start_n]
	open_level(run, seg, seg.entry_y)
	-- n+1 is generated in the background (sliced); the gate falls back to a
	-- synchronous call if the player gets there first.
	queue_prefetch(run)
	return run
end

local function record_trail(run, dt)
	local lv = run.level
	local ship = lv and lv.ship
	if not ship or ship.state ~= "sail" then
		return
	end
	run.voyage_t = (run.voyage_t or 0) + dt
	run.trail_acc = (run.trail_acc or 0) + dt
	local seg = run.segments[run.segment_n]
	if not seg then
		return
	end
	local trail = seg.trails[TRAIL_SHIP]
	if not trail then
		trail = {}
		seg.trails[TRAIL_SHIP] = trail
	end
	-- A dense trail (~every 3–4 px) becomes a continuous line on the map.
	local need = false
	if #trail == 0 then
		need = true
	else
		local last = trail[#trail]
		local dx, dy = ship.x - last.x, ship.y - last.y
		if dx * dx + dy * dy >= 12 then
			need = true
		elseif run.trail_acc >= 0.05 then
			need = true
		end
	end
	if need then
		run.trail_acc = 0
		trail[#trail + 1] = { x = ship.x, y = ship.y, t = run.voyage_t }
	end
end

local function end_run(run)
	run.status = "run_over"
	run.message = "RUN OVER"
	run.events = run.events or {}
	run.events[#run.events + 1] = {
		type = "run_over",
		distance = run.best_segment,
		seed = run.seed,
		hp = run.hull and run.hull.hp or 0,
	}
end

local function sink_ship(run, cause)
	-- Tutorial: no end screen — the lesson restarts from the beginning at full HP.
	if run.tutorial then
		run.events = run.events or {}
		restart_lesson(run)
		return
	end
	if run.explode then
		return
	end
	local lv = run.level
	local sx = lv and lv.ship and lv.ship.x or 0
	local sy = lv and lv.ship and lv.ship.y or 0
	if lv and lv.ship and lv.ship.state == "sail" then
		level.sink(lv, cause or "hull")
		-- Move the sink event onto run.events
		for i = 1, #(lv.events or {}) do
			local e = lv.events[i]
			if e.type == "sink" or e.type == "wreck" then
				run.events[#run.events + 1] = e
			end
		end
	end
	run.voyage_times[TRAIL_SHIP] = (run.voyage_times[TRAIL_SHIP] or 0) + (run.voyage_t or 0)
	-- Explosion first; the end screen waits for EXPLODE_DUR.
	local dur = config.EXPLODE_DUR or 1.5
	do
		local ok, boot = pcall(require, "game.data.boot_level")
		if ok and type(boot) == "table" and boot.EXPLODE_DUR then
			dur = tonumber(boot.EXPLODE_DUR) or dur
		end
	end
	run.explode = {
		t = 0,
		dur = dur,
		x = sx,
		y = sy,
		cause = cause or "hull",
	}
end

--- A trail point on the current segment from `back` seconds ago, on water (not land). nil = none.
local function rewind_point(run, back)
	local seg = run.segments[run.segment_n]
	local trail = seg and seg.trails and seg.trails[TRAIL_SHIP]
	if not trail or #trail == 0 or not run.level then
		return nil
	end
	local target_t = (run.voyage_t or 0) - back
	for i = #trail, 1, -1 do
		local p = trail[i]
		if (p.t or 0) <= target_t and not level.ship_hits_land(p.x, p.y, run.level.def) then
			return p
		end
	end
	return nil
end

--- A land hit rewinds quickly along the trail (the ship never sits on the shore).
local function start_rewind(run)
	local ship = run.level and run.level.ship
	if not ship then
		return
	end
	local p = rewind_point(run, config.LAND_REWIND_S or 1.0)
	local seg = run.segments[run.segment_n]
	local tx = p and p.x or (config.SHIP_SPAWN_X or 16)
	local ty = p and p.y or ((seg and seg.entry_y) or 135)
	run.rewind = { x0 = ship.x, y0 = ship.y, x1 = tx, y1 = ty, t = 0, dur = config.LAND_REWIND_ANIM or 0.25 }
end

--- Teleport to the start of the current segment after a hit streak (free).
--- In the tutorial, a teleport out of a bay restarts the lesson at full HP.
local function do_tow(run)
	if run.tutorial then
		run.events = run.events or {}
		restart_lesson(run)
		return
	end
	local h = run.hull
	local res = hull.apply_tow(h)
	local seg = run.segments[run.segment_n]
	local x = config.SHIP_SPAWN_X or 16
	local y = (seg and seg.entry_y) or 135
	run.events[#run.events + 1] = {
		type = "tow",
		x = x,
		y = y,
		from_segment = run.segment_n,
		to_segment = run.segment_n,
		hp = h.hp,
	}
	if seg then
		local ship = run.level and run.level.ship
		seg.hits = seg.hits or {}
		seg.hits[#seg.hits + 1] = { x = ship and ship.x or x, y = ship and ship.y or y, kind = "tow" }
	end
	if run.level then
		level.tow_to(run.level, x, y)
		if run.level.ship then
			run.level.ship.invuln = h.invuln
		end
	end
	if res.died then
		sink_ship(run, "tow")
	end
end

local function on_hit(run, e)
	local h = run.hull
	local x = e.x or (run.level and run.level.ship and run.level.ship.x) or 0
	local y = e.y or (run.level and run.level.ship and run.level.ship.y) or 0
	local res = hull.apply_hit(h, x, y, { segment = run.segment_n, cause = e.cause })
	if not res.damaged then
		return
	end
	local seg = run.segments[run.segment_n]
	if seg then
		seg.hits = seg.hits or {}
		seg.hits[#seg.hits + 1] = { x = x, y = y, kind = e.cause or "hit" }
	end
	-- Sync invulnerability onto the sprite.
	if run.level and run.level.ship then
		run.level.ship.invuln = h.invuln
	end
	run.events[#run.events + 1] = {
		type = "hit",
		cause = e.cause,
		x = x,
		y = y,
		hp = h.hp,
		segment = run.segment_n,
	}
	if res.died then
		sink_ship(run, e.cause or "hit")
		return
	end
	if res.tow then
		do_tow(run)
	elseif e.type == "land" then
		start_rewind(run)
	end
end

--- A bay with no exit: land touches with no progress in x → a free teleport.
local function land_stuck(run, x)
	local now = run.voyage_t or 0
	local window = config.LAND_STUCK_WINDOW or 6
	local kept = {}
	for _, c in ipairs(run.land_touches or {}) do
		if now - c.t <= window then
			kept[#kept + 1] = c
		end
	end
	kept[#kept + 1] = { t = now, x = x }
	run.land_touches = kept
	if #kept < (config.LAND_STUCK_TOUCHES or 3) then
		return false
	end
	local lo, hi = 1e9, -1e9
	for _, c in ipairs(kept) do
		lo = math.min(lo, c.x)
		hi = math.max(hi, c.x)
	end
	if hi - lo <= (config.LAND_STUCK_SPAN or 24) then
		run.land_touches = {}
		return true
	end
	return false
end

local function on_land(run, e)
	if run.rewind then
		return
	end
	if land_stuck(run, e.x or 0) then
		if hull.can_damage(run.hull) then
			hull.apply_hit(run.hull, e.x, e.y, { segment = run.segment_n, cause = "other" })
			if run.hull.hp <= 0 then
				sink_ship(run, "other")
				return
			end
		end
		do_tow(run)
		return
	end
	-- rock_hit on every land touch → rewind (even while invulnerable).
	if hull.can_damage(run.hull) then
		on_hit(run, { type = "land", cause = "land", x = e.x, y = e.y })
	else
		start_rewind(run)
	end
	if run.rewind then
		run.events[#run.events + 1] = { type = "land_rewind", x = e.x, y = e.y }
	end
end

local function mark_discovery(run)
	local lv = run.level
	local seg = run.segments[run.segment_n]
	if not lv or not seg or not seg.memory then
		return
	end
	-- Bow reveal only.
	local ship = lv.ship
	if ship and ship.state == "sail" and lv.fog and lv.fog.ship then
		M.mark_circle(seg.memory, lv.fog.ship.x, lv.fog.ship.y, lv.fog.ship.r or config.FOG_REVEAL_R)
	end
	-- Storm lightning uses the same memory reveal as the bow.
	if lv.fog and lv.fog.storm_flash then
		local f = lv.fog.storm_flash
		if (f.amount or 0) > 0.2 then
			M.mark_circle(seg.memory, f.x, f.y, f.r or config.STORM_R)
		end
	end
end

local function on_gate(run)
	run.events = run.events or {}
	run.voyage_times[TRAIL_SHIP] = (run.voyage_times[TRAIL_SHIP] or 0) + (run.voyage_t or 0)

	if run.tutorial then
		local next_l = (run.tutorial.lesson or 1) + 1
		if next_l > tutorial.count() then
			-- Stay on the last lesson. The done card returns the player to the menu.
			arm_done_brief(run)
			run.events[#run.events + 1] = { type = "tutorial_end" }
			return
		end
		run.tutorial.lesson = next_l
		run.segment_n = next_l
		if next_l > run.best_segment then
			run.best_segment = next_l
		end
		run.ship_reach[TRAIL_SHIP] = math.max(run.ship_reach[TRAIL_SHIP] or 1, next_l)
		local seen = false
		for i = 1, #run.visited do
			if run.visited[i] == next_l then
				seen = true
				break
			end
		end
		if not seen then
			run.visited[#run.visited + 1] = next_l
		end
		if run.hull then
			run.hull.recent_hits = {}
		end
		run.land_touches = {}
		local L = tutorial.lesson(next_l)
		local seg = ensure_tutorial_segment(run, next_l)
		open_level(run, seg, L.entry_y)
		queue_prefetch(run)
		run.events[#run.events + 1] = { type = "segment", n = next_l, entry_y = L.entry_y }
		arm_lesson_brief(run, next_l)
		return
	end

	local cur = run.segments[run.segment_n]
	local gate_y = cur and cur.gate_y or 135
	local next_n = run.segment_n + 1
	ensure_segment(run, next_n, gate_y)
	run.segment_n = next_n
	if next_n > run.best_segment then
		run.best_segment = next_n
	end
	run.ship_reach[TRAIL_SHIP] = math.max(run.ship_reach[TRAIL_SHIP] or 1, next_n)
	local seen = false
	for i = 1, #run.visited do
		if run.visited[i] == next_n then
			seen = true
			break
		end
	end
	if not seen then
		run.visited[#run.visited + 1] = next_n
	end
	-- A new segment resets the hit streak.
	if run.hull then
		run.hull.recent_hits = {}
	end
	run.land_touches = {}
	local seg = run.segments[next_n]
	open_level(run, seg, gate_y)
	-- Prefetch n+1 on later frames (not this one, so the gate crossing does not stall).
	queue_prefetch(run)
	if run.hint then
		ui_flow.reset_hint(run.hint)
	end
	run.events[#run.events + 1] = { type = "segment", n = next_n, entry_y = gate_y }
end

local function try_collect_pickup(run)
	local lv = run.level
	local ship = lv and lv.ship
	local def = lv and lv.def
	if not ship or ship.state ~= "sail" or not def or not def.pickup or def.pickup.taken then
		return
	end
	local p = def.pickup
	local r = config.GEN3_PICKUP_R or 12
	local dx, dy = ship.x - p.x, ship.y - p.y
	if dx * dx + dy * dy > r * r then
		return
	end
	p.taken = true
	run.finds = (run.finds or 0) + 1
	local healed = hull.heal(run.hull, config.PICKUP_HEAL or 1)
	run.events[#run.events + 1] = {
		type = "pickup",
		finds = run.finds,
		hp = run.hull.hp,
		healed = healed,
		x = p.x,
		y = p.y,
	}
end

function M.note_phase_input(run)
	if run and run.status == "playing" then
		ui_flow.note_steer(run.hint)
	end
end

function M.update(run, dt, phase)
	run.events = {}
	run.phase = phase or run.phase or 0
	-- Keep prefetching in the background on the map and after the run ends.
	M.tick_gen(run, 2)
	if run.status == "brief" then
		ui_flow.tick_brief(run.brief, dt)
		return run.events
	end
	if run.status == "pause" or run.status == "map" or run.status == "run_over"
		or run.status == "menu" or run.status == "tutorial_done" then
		return run.events
	end
	if not run.level then
		return run.events
	end

	-- Explosion at 0 HP: wait EXPLODE_DUR, then run_over.
	if run.explode then
		run.explode.t = (run.explode.t or 0) + dt
		if run.explode.t >= (run.explode.dur or config.EXPLODE_DUR or 1.5) then
			run.explode = nil
			end_run(run)
		end
		return run.events
	end

	if run.hint then
		ui_flow.tick_hint(run.hint, dt)
	end

	hull.tick(run.hull, dt)
	if run.level and run.level.ship then
		run.level.ship.invuln = run.hull.invuln or 0
	end
	run.ship_reach[TRAIL_SHIP] = math.max(run.ship_reach[TRAIL_SHIP] or 1, run.segment_n)
	-- Rewind along the trail after a land hit: the ship is held, everything else pauses ~0.25 s.
	if run.rewind then
		local rw = run.rewind
		rw.t = rw.t + dt
		local k = math.min(1, rw.t / rw.dur)
		local ship = run.level.ship
		if ship then
			ship.x = rw.x0 + (rw.x1 - rw.x0) * k
			ship.y = rw.y0 + (rw.y1 - rw.y0) * k
		end
		if k >= 1 then
			run.rewind = nil
		end
		return run.events
	end
	local events = level.update(run.level, dt, run.phase)
	-- Passing through rocks: invulnerability lasts while the ship overlaps a rock (a reef).
	if run.hull and (run.hull.invuln or 0) > 0 and (run.hull.invuln or 0) < 0.1 and level.ship_in_rock(run.level) then
		run.hull.invuln = 0.1
	end
	record_trail(run, dt)
	mark_discovery(run)
	try_collect_pickup(run)

	for i = 1, #events do
		local e = events[i]
		if e.type == "gate" then
			on_gate(run)
		elseif e.type == "hit" then
			on_hit(run, e)
		elseif e.type == "land" then
			on_land(run, e)
		elseif e.type == "spawn" or e.type == "hazards_changed" or e.type == "storm_flash" then
			run.events[#run.events + 1] = e
		end
		-- wreck/whirl_sink from level should not reach the watch (HP); ignore them.
	end
	return run.events
end

--- Tests / debug: collect a pickup without simulating movement.
function M.collect_pickup_at(run, x, y)
	local lv = run.level
	local def = lv and lv.def
	if not def then
		return false
	end
	def.pickup = def.pickup or { x = x, y = y }
	def.pickup.x, def.pickup.y = x, y
	def.pickup.taken = false
	if lv.ship then
		lv.ship.x, lv.ship.y = x, y
		lv.ship.state = "sail"
	end
	run.events = run.events or {}
	try_collect_pickup(run)
	return def.pickup.taken == true
end

--- Tests: force a hit at the current position.
function M.debug_hit(run, cause)
	local ship = run.level and run.level.ship
	if not ship then
		return nil
	end
	run.events = run.events or {}
	on_hit(run, { x = ship.x, y = ship.y, cause = cause or "rock" })
	return run.events
end

function M.toggle_map(run)
	if run.status == "map" then
		run.status = "playing"
	elseif run.status == "playing" then
		run.status = "map"
	end
end

function M.open_pause(run)
	if not run or run.status ~= "playing" then
		return false
	end
	run.status = "pause"
	return true
end

function M.resume(run)
	if not run or run.status ~= "pause" then
		return false
	end
	run.status = "playing"
	return true
end

function M.dismiss_brief(run)
	if not run or run.status ~= "brief" then
		return "wait"
	end
	local res = ui_flow.dismiss_brief(run.brief)
	if res == "next" then
		return "next"
	elseif res == "play" then
		run.brief = nil
		run.status = "playing"
		if run.hint then
			ui_flow.reset_hint(run.hint)
		end
		return "play"
	elseif res == "exit" then
		run.brief = nil
		run.status = "tutorial_done"
		return "exit"
	end
	return "wait"
end

function M.hud(run)
	local cfg = require("game.data.config")
	local hint_text, hint_alpha = nil, 1
	if run.status == "playing" and run.hint then
		hint_text = ui_flow.RUN_HINT
		hint_alpha = run.hint.alpha or 1
	end
	local h = run.hull
	local seg_label, seg_num = "SEG", tostring(run.segment_n or 1)
	if run.tutorial then
		local n = run.tutorial.lesson or 1
		local total = tutorial.count()
		seg_label = "LESSON"
		seg_num = string.format("%d/%d", n, total)
	end
	return {
		mode = "watch",
		segment = run.segment_n,
		seg_label = seg_label,
		seg_num = seg_num,
		hp = h and h.hp or 0,
		hp_max = h and h.max_hp or (cfg.SHIP_HP or 10),
		hp_flash = h and (h.hud_flash or 0) > 0,
		best = run.best_segment,
		seed = run.seed,
		status = run.status,
		message = run.message,
		voyage_times = run.voyage_times,
		ship_reach = run.ship_reach,
		finds = run.finds or 0,
		hint_text = hint_text,
		hint_alpha = hint_alpha,
		brief = (run.status == "brief") and ui_flow.brief_view(run.brief) or nil,
		tutorial = run.tutorial ~= nil,
	}
end

--- Visited segments (ascending) with their defs.
function M.visited_segments(run)
	local out = {}
	local max_n = 0
	for n, _ in pairs(run.segments) do
		if type(n) == "number" and n > max_n then
			max_n = n
		end
	end
	-- Show segments 1..best (visited this run), not prefetch-only segments that were never sailed.
	local lim = run.best_segment or 1
	-- best can be past the current segment; show everything in visited.
	local set = {}
	for i = 1, #run.visited do
		set[run.visited[i]] = true
	end
	-- Make sure the current segment is included too.
	set[run.segment_n] = true
	for n = 1, math.max(lim, run.segment_n or 1) do
		if set[n] and run.segments[n] then
			out[#out + 1] = run.segments[n]
		end
	end
	return out
end

M.memory_new = memory_new
M.ensure_segment = ensure_segment
M.open_level = open_level
M.pass_gate = on_gate -- same as sailing through the gate (debug AUTO_SEGMENTS)

return M
