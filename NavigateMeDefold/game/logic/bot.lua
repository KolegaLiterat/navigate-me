-- Phase bot: a decision every 0.25 s with slew-limited speed. Shared by sim and gen.

local config = require("game.data.config")
local map = require("game.data.map")
local level = require("game.logic.level")
local ship_logic = require("game.logic.ship")
local wave = require("game.logic.wave")
local hazards = require("game.logic.hazards")

local M = {}

local DT = 1 / 30
local TWO_PI = math.pi * 2
local DECIDE_EVERY = 0.25
local PHASE_SAMPLES = 24
local SCORE_HORIZON = 14.0

function M.wrap(p)
	p = p % TWO_PI
	if p < 0 then
		p = p + TWO_PI
	end
	return p
end

function M.slew(phase, target, rate, dt)
	local d = target - phase
	while d > math.pi do
		d = d - TWO_PI
	end
	while d < -math.pi do
		d = d + TWO_PI
	end
	local maxd = rate * dt
	if math.abs(d) <= maxd then
		return M.wrap(target)
	end
	if d > 0 then
		return M.wrap(phase + maxd)
	end
	return M.wrap(phase - maxd)
end

function M.rng_new(seed)
	local s = seed % 2147483647
	if s <= 0 then
		s = s + 2147483646
	end
	return {
		s = s,
		next = function(self)
			self.s = (self.s * 48271) % 2147483647
			return self.s / 2147483647
		end,
		range = function(self, a, b)
			return a + (b - a) * self:next()
		end,
		int = function(self, a, b)
			-- inclusive integers
			if b < a then
				a, b = b, a
			end
			return math.floor(self:range(a, b + 1 - 1e-9))
		end,
	}
end

local function hit_at(x, y, rocks, wrecks, def)
	local sr = config.SHIP_RADIUS
	local function circles(list, kind)
		local default_r = (kind == "rock") and (config.WALL_ROCK_R or 9) or config.WRECK_RADIUS
		for i = 1, #list do
			local o = list[i]
			local ox, oy = o.x, o.y
			if kind == "rock" then
				ox, oy = level.rock_center(o)
			end
			local dx = x - ox
			local dy = y - oy
			local rr = (o.r or default_r) + sr
			if kind == "rock" then
				rr = rr - (config.ROCK_HIT_SHRINK or 0)
			end
			if dx * dx + dy * dy <= rr * rr then
				return true
			end
		end
		return false
	end
	if circles(rocks, "rock") or circles(wrecks, "wreck") then
		return true
	end
	if level.ship_hits_land(x, y, def) then
		return true
	end
	return false
end

local function died(x, y, rocks, wrecks, def)
	if def and hazards.in_core(x, y, def) then
		return true, "whirl"
	end
	if hit_at(x, y, rocks, wrecks, def) then
		return true, "rock"
	end
	if x > config.WORLD_WIDTH + 16 or y < -8 or y > config.WORLD_HEIGHT + 8 then
		return true, "other"
	end
	return false
end

local function cleared(ship, def)
	if def and def.gate_y then
		return level.through_gate(ship.x, ship.y, def)
	end
	local inch = map.in_channel(ship.x, ship.y)
	return inch and ship.x >= config.PORT_SAVE_X
end

local function score_phase(ship, current_phase, target, rocks, wrecks, horizon, def, t0)
	local ghost = {
		x = ship.x,
		y = ship.y,
		vx = ship.vx,
		vy = ship.vy,
		state = "sail",
	}
	local k = config.WAVE_K
	local t = 0
	local phase = current_phase
	t0 = t0 or 0
	local port_y = (def and def.gate_y) or config.PORT.y
	while t < horizon do
		local d = target - phase
		while d > math.pi do
			d = d - TWO_PI
		end
		while d < -math.pi do
			d = d + TWO_PI
		end
		local r = config.PHASE_SPEED_FAST
		if d <= 0 then
			r = config.PHASE_SPEED
		end
		phase = M.slew(phase, target, r, DT)
		local em = level.emitters_from_phase(phase, def)
		local inch = level.in_passage(ghost.x, ghost.y, def)
		ship_logic.update(ghost, DT, em, k, inch, { def = def, t = t0 + t })
		t = t + DT
		if died(ghost.x, ghost.y, rocks, wrecks, def) then
			return ghost.x - 120
		end
		if cleared(ghost, def) then
			return 2000 + ghost.x - t * 2
		end
	end
	local em = level.emitters_from_phase(phase, def)
	local I = wave.intensity(ghost.x, ghost.y, em, k)
	return ghost.x + I * 25 - math.abs(ghost.y - port_y) * 0.2
end

local function choose_target(ship, phase, rocks, wrecks, def, t0)
	local best_p, best_s = phase, -1e9
	for i = 0, PHASE_SAMPLES - 1 do
		local p = i * (TWO_PI / PHASE_SAMPLES)
		local s = score_phase(ship, phase, p, rocks, wrecks, SCORE_HORIZON, def, t0)
		if s > best_s then
			best_s = s
			best_p = p
		end
	end
	return best_p
end

--- Returns function (state, phase) → new_phase [, flips, holds].
-- state: { ship, def, wrecks, time }
function M.make(opts)
	opts = opts or {}
	local rng = opts.rng
	local delay = opts.delay or 0.3
	local rate_up = config.PHASE_SPEED_FAST
	local rate_both = config.PHASE_SPEED
	if opts.noisy and rng then
		local mul = rng:range(0.8, 1.2)
		rate_up = rate_up * mul
		rate_both = rate_both * mul
		delay = rng:range(0.2, 0.5)
	end
	local applied_target = 0
	local next_decide = 0
	local pending_t = nil
	local pending_target = nil
	local t = 0
	local flips = 0
	local last_dir = 0
	local hold_time = 0
	local holds = 0
	return function(state, phase)
		local ship = state.ship
		if not ship or ship.state ~= "sail" then
			return phase, flips, holds
		end
		local rocks = state.def.rocks or {}
		local wrecks = state.wrecks or {}
		local t0 = state.time or t
		if t + 1e-9 >= next_decide then
			pending_target = choose_target(ship, phase, rocks, wrecks, state.def, t0)
			if not pending_t then
				pending_t = t + delay
			end
			next_decide = t + DECIDE_EVERY
		end
		if pending_t and t + 1e-9 >= pending_t then
			applied_target = pending_target
			pending_t = nil
		end
		local d = applied_target - phase
		while d > math.pi do
			d = d - TWO_PI
		end
		while d < -math.pi do
			d = d + TWO_PI
		end
		local rate = rate_both
		if d > 0 then
			rate = rate_up
		end
		local new_phase = M.slew(phase, applied_target, rate, DT)
		local dd = new_phase - phase
		while dd > math.pi do
			dd = dd - TWO_PI
		end
		while dd < -math.pi do
			dd = dd + TWO_PI
		end
		local dir = 0
		if dd > 1e-6 then
			dir = 1
		elseif dd < -1e-6 then
			dir = -1
		end
		if dir == 0 then
			hold_time = hold_time + DT
		else
			if hold_time >= 0.5 then
				holds = holds + 1
			end
			hold_time = 0
			if last_dir ~= 0 and dir ~= last_dir then
				flips = flips + 1
			end
			last_dir = dir
		end
		t = t + DT
		return new_phase, flips, holds
	end
end

--- Whether a bot that knows the map sails from start_y to the gate or port.
-- opts.fast: fewer phase samples / shorter horizon (generator validation <30 ms).
function M.can_clear(def, start_y, opts)
	opts = opts or {}
	local prepared = def
	if not prepared.rocks or prepared._base_rocks == nil then
		prepared = level.prepare_def(def)
	end
	local rocks = prepared.rocks
	local speed = prepared.speed or config.SHIP_SPEED
	-- opts.start = {x, y, vy, phase, t}: start from mid-route state (heart tests).
	local st0 = opts.start
	local ship = ship_logic.new(st0 and st0.x or config.SHIP_SPAWN_X, st0 and st0.y or start_y, speed, {})
	if st0 then
		ship.vy = st0.vy or 0
	end
	local phase = (st0 and st0.phase) or opts.phase or 0
	local delay = opts.delay or (opts.fast and 0.12 or 0.3)
	local samples = opts.samples or (opts.fast and 6 or PHASE_SAMPLES)
	local horizon = opts.horizon or (opts.fast and 5.0 or SCORE_HORIZON)
	local decide_every = opts.decide_every or (opts.fast and 0.5 or DECIDE_EVERY)
	local bot_fn
	do
		-- Local bot with fast params (without changing make globals).
		local applied_target = phase
		local next_decide = 0
		local pending_t = nil
		local pending_target = nil
		local t_bot = 0
		bot_fn = function(state, ph)
			local sh = state.ship
			if not sh or sh.state ~= "sail" then
				return ph
			end
			local t0 = state.time or t_bot
			if t_bot + 1e-9 >= next_decide then
				local best_p, best_s = ph, -1e9
				for i = 0, samples - 1 do
					local p = i * (TWO_PI / samples)
					local s = score_phase(sh, ph, p, state.def.rocks or {}, state.wrecks or {}, horizon, state.def, t0)
					if s > best_s then
						best_s = s
						best_p = p
					end
				end
				pending_target = best_p
				if not pending_t then
					pending_t = t_bot + delay
				end
				next_decide = t_bot + decide_every
				if M.yield_hook then
					M.yield_hook() -- gen3: slice work across frames
				end
			end
			if pending_t and t_bot + 1e-9 >= pending_t then
				applied_target = pending_target
				pending_t = nil
			end
			local d = applied_target - ph
			while d > math.pi do
				d = d - TWO_PI
			end
			while d < -math.pi do
				d = d + TWO_PI
			end
			local rate = config.PHASE_SPEED
			if d > 0 then
				rate = config.PHASE_SPEED_FAST
			end
			local new_phase = M.slew(ph, applied_target, rate, DT)
			t_bot = t_bot + DT
			return new_phase
		end
	end
	local state = {
		def = prepared,
		ship = ship,
		wrecks = opts.wrecks or {},
		time = st0 and st0.t or 0,
	}
	local t = st0 and st0.t or 0
	local limit = (opts.limit or (opts.fast and 16 or 45)) + t
	-- opts.snapshot_x + opts.snap: save state the first time the ship passes snapshot_x.
	local snap = opts.snap
	while t < limit do
		phase = bot_fn(state, phase)
		local em = level.emitters_from_phase(phase, prepared)
		local inch = level.in_passage(ship.x, ship.y, prepared)
		ship_logic.update(ship, DT, em, config.WAVE_K, inch, { def = prepared, t = t })
		t = t + DT
		state.time = t
		if opts.trace then
			local tr = opts.trace
			tr[#tr + 1] = { x = ship.x, y = ship.y, vy = ship.vy, phase = phase, t = t }
		end
		if snap and not snap.x and opts.snapshot_x and ship.x >= opts.snapshot_x then
			snap.x, snap.y, snap.vy, snap.phase, snap.t = ship.x, ship.y, ship.vy, phase, t
		end
		if died(ship.x, ship.y, rocks, state.wrecks, prepared) then
			return false, t
		end
		if cleared(ship, prepared) then
			return true, t
		end
	end
	return false, t
end

--- Route fan: from successive bot-route states (every opts.step px) the ship sails toward each
--- of the target `phases` for `dur` seconds. Returns points the ship actually cleared
--- (no collision), about every opts.every px in x: {x, y, vy, phase, t}.
function M.fan_points(prepared, trace, opts)
	opts = opts or {}
	local out = {}
	local step = opts.step or 40
	local every = opts.every or 8
	local n = opts.phases or 12
	local dur = opts.dur or 4.0
	local speed = prepared.speed or config.SHIP_SPEED
	local k = config.WAVE_K
	local next_x = opts.x_from or 120
	local x_to = opts.x_to or 400
	for _, s in ipairs(trace) do
		if s.x >= next_x and s.x <= x_to then
			next_x = s.x + step
			if M.yield_hook then
				M.yield_hook()
			end
			for i = 0, n - 1 do
				local target = i * (TWO_PI / n)
				local g = ship_logic.new(s.x, s.y, speed, {})
				g.vy = s.vy
				local phase, t = s.phase, s.t
				local last_x = g.x
				while t < s.t + dur do
					local d = target - phase
					while d > math.pi do
						d = d - TWO_PI
					end
					while d < -math.pi do
						d = d + TWO_PI
					end
					phase = M.slew(phase, target, (d > 0) and config.PHASE_SPEED_FAST or config.PHASE_SPEED, DT)
					local em = level.emitters_from_phase(phase, prepared)
					local inch = level.in_passage(g.x, g.y, prepared)
					ship_logic.update(g, DT, em, k, inch, { def = prepared, t = t })
					t = t + DT
					if died(g.x, g.y, prepared.rocks, {}, prepared) then
						break
					end
					if g.x - last_x >= every then
						last_x = g.x
						out[#out + 1] = { x = g.x, y = g.y, vy = g.vy, phase = phase, t = t }
					end
				end
			end
		end
	end
	return out
end

--- Sail back to the gate from a given state (rocks ignored: in game the ship sails through for −1 HP).
function M.can_return(prepared, start_y, p)
	local no_rocks = {}
	for kk, vv in pairs(prepared) do
		no_rocks[kk] = vv
	end
	no_rocks.rocks = {}
	return (M.can_clear(no_rocks, start_y, {
		fast = true,
		start = { x = p.x, y = p.y, vy = p.vy, phase = p.phase, t = p.t },
	}))
end


--- A human-like bot (M.make noisy: 0.2-0.5 s reaction, phase rate ±20%) over n trials.
-- Returns the count of successful clearances. The bot still knows the whole map (fog is not modeled).
function M.human_trials(def, start_y, n, seed)
	local prepared = def
	if not prepared.rocks or prepared._base_rocks == nil then
		prepared = level.prepare_def(def)
	end
	local speed = prepared.speed or config.SHIP_SPEED
	local wins = 0
	for i = 1, n do
		local pilot = M.make({ noisy = true, rng = M.rng_new((seed or 1) * 7919 + i) })
		local ship = ship_logic.new(config.SHIP_SPAWN_X, start_y, speed, {})
		local state = { def = prepared, ship = ship, wrecks = {}, time = 0 }
		local phase, t = 0, 0
		while t < 45 do
			phase = pilot(state, phase)
			local em = level.emitters_from_phase(phase, prepared)
			local inch = level.in_passage(ship.x, ship.y, prepared)
			ship_logic.update(ship, DT, em, config.WAVE_K, inch, { def = prepared, t = t })
			t = t + DT
			state.time = t
			if died(ship.x, ship.y, prepared.rocks, state.wrecks, prepared) then
				break
			end
			if cleared(ship, prepared) then
				wins = wins + 1
				break
			end
		end
	end
	return wins
end

M.DT = DT
M.PHASE_SAMPLES = PHASE_SAMPLES
M.died = died
M.cleared = cleared
M.hit_at = hit_at

return M
