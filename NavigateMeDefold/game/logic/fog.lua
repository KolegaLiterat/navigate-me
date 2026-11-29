-- Fog rectangles, trail reveal, and spots that stay under the fog.
-- Pure logic (no Defold API). One source of truth with the shader:
-- sample_trail + reveal_amount (circles and segments, the same coverage threshold).

local config = require("game.data.config")

local M = {}

local MAX_SHADER_TRAIL = 6
local REVEAL_COVERED_THRESH = 0.35

local function rect_xy(r)
	if not r or r.x1 == nil or r.x2 == nil then
		return nil
	end
	local x1, x2 = r.x1, r.x2
	if x1 > x2 then
		x1, x2 = x2, x1
	end
	local y1, y2 = r.y1, r.y2
	if y1 == nil then
		y1 = 0
	end
	if y2 == nil then
		y2 = config.WORLD_HEIGHT
	end
	if y1 > y2 then
		y1, y2 = y2, y1
	end
	return x1, x2, y1, y2
end

--- Whether a point lies in any fog rectangle.
function M.in_fog(x, y, fog_rects)
	if not fog_rects then
		return false
	end
	for i = 1, #fog_rects do
		local x1, x2, y1, y2 = rect_xy(fog_rects[i])
		if x1 and x >= x1 and x <= x2 and y >= y1 and y <= y2 then
			return true
		end
	end
	return false
end

--- Whether the whole circle (x,y,r) lies in fog (used to validate variants).
function M.circle_in_fog(x, y, r, fog_rects)
	r = r or 0
	if not M.in_fog(x, y, fog_rects) then
		return false
	end
	if r <= 0 then
		return true
	end
	return M.in_fog(x + r, y, fog_rects)
		and M.in_fog(x - r, y, fog_rects)
		and M.in_fog(x, y + r, fog_rects)
		and M.in_fog(x, y - r, fog_rects)
end

--- Reveal center: offset FOG_REVEAL_AHEAD ahead of the bow.
function M.reveal_center(x, y, vx, vy)
	local ahead = config.FOG_REVEAL_AHEAD or 16
	vx = vx or 0
	vy = vy or 0
	local spd = math.sqrt(vx * vx + vy * vy)
	if spd < 0.5 then
		-- By default the bow points right (v2 sail direction).
		return x + ahead, y
	end
	return x + ahead * vx / spd, y + ahead * vy / spd
end

--- Current radius of a trail point (shrinks with age and reveal_fade).
function M.point_radius(p, reveal_fade)
	if not p then
		return 0
	end
	reveal_fade = reveal_fade or 1
	if reveal_fade <= 0 then
		return 0
	end
	local life = config.FOG_TRAIL_LIFE or 1.5
	local age = p.age or 0
	local life_f = 1 - age / life
	if life_f <= 0 then
		return 0
	end
	local base = p.r or config.FOG_REVEAL_R or 40
	return base * life_f * reveal_fade
end

local function dist_seg(px, py, ax, ay, bx, by)
	local bax, bay = bx - ax, by - ay
	local denom = bax * bax + bay * bay
	if denom < 1e-8 then
		local dx, dy = px - ax, py - ay
		return math.sqrt(dx * dx + dy * dy)
	end
	local t = ((px - ax) * bax + (py - ay) * bay) / denom
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end
	local qx, qy = ax + bax * t, ay + bay * t
	local dx, dy = px - qx, py - qy
	return math.sqrt(dx * dx + dy * dy)
end

-- Soft edge matching the shader (no jag or grain — the coverage threshold is still 0.35).
local function soft_edge(d, radius)
	if radius < 0.5 then
		return 0
	end
	local edge = 4
	local raw = (radius - d) / edge
	if raw <= 0 then
		return 0
	end
	if raw >= 1 then
		return 1
	end
	return raw
end

-- Scratch buffers for sample_trail (callers must not keep returned tables across calls).
local _sample_pool = {}
local _sample_out = {}
local _ship_pt = { x = 0, y = 0, r = 0 }

local function pool_pt(i, x, y, r)
	local p = _sample_pool[i]
	if not p then
		p = { x = x, y = y, r = r }
		_sample_pool[i] = p
	else
		p.x, p.y, p.r = x, y, r
	end
	return p
end

--- Trail points the shader and the logic can see (max 6), only while they are in fog.
-- Returns a list of {x,y,r} with the current radius (scratch — do not retain).
function M.sample_trail(trail, fog_rects, reveal_fade, max_n)
	max_n = max_n or MAX_SHADER_TRAIL
	reveal_fade = reveal_fade or 1
	for i = #_sample_out, 1, -1 do
		_sample_out[i] = nil
	end
	if not trail or #trail == 0 then
		return _sample_out
	end
	local margin = (config.FOG_REVEAL_R or 40) + 4
	local n_in = 0
	for i = 1, #trail do
		local p = trail[i]
		local rr = M.point_radius(p, reveal_fade)
		if rr > 0.5 then
			local hit = true
			if fog_rects and #fog_rects > 0 then
				hit = M.in_fog(p.x, p.y, fog_rects)
				if not hit then
					hit = M.in_fog(p.x + margin, p.y, fog_rects)
						or M.in_fog(p.x - margin, p.y, fog_rects)
						or M.in_fog(p.x, p.y + margin, fog_rects)
						or M.in_fog(p.x, p.y - margin, fog_rects)
				end
			end
			if hit then
				n_in = n_in + 1
				pool_pt(n_in, p.x, p.y, rr)
			end
		end
	end
	if n_in == 0 then
		return _sample_out
	end
	local count = math.min(n_in, max_n)
	for ti = 1, count do
		local idx
		if n_in == 1 then
			idx = 1
		else
			idx = math.floor((ti - 1) * (n_in - 1) / math.max(1, count - 1)) + 1
		end
		_sample_out[ti] = _sample_pool[idx]
	end
	return _sample_out
end

local function score_reveal(best, x, y, p, prev)
	local dx, dy = x - p.x, y - p.y
	local a = soft_edge(math.sqrt(dx * dx + dy * dy), p.r)
	if a > best then
		best = a
	end
	if prev then
		local sr = math.min(prev.r, p.r)
		local as = soft_edge(dist_seg(x, y, prev.x, prev.y, p.x, p.y), sr)
		if as > best then
			best = as
		end
	end
	return best
end

--- Reveal amount at a point (0 = full fog, 1 = revealed).
-- Uses the same points as the shader (sample_trail), plus an optional ship.
-- opts: { trail, reveal_fade, fog_rects, ship = {x,y,r}, samples = precomputed sample_trail }
function M.reveal_amount(x, y, trail_or_opts, reveal_fade)
	local opts
	if type(trail_or_opts) == "table" and (trail_or_opts.trail ~= nil or trail_or_opts.samples ~= nil) then
		opts = trail_or_opts
	else
		opts = { trail = trail_or_opts, reveal_fade = reveal_fade }
	end
	local fade = opts.reveal_fade or 1
	if fade <= 0 then
		return 0
	end
	local samples = opts.samples
	if not samples then
		samples = M.sample_trail(opts.trail, opts.fog_rects, fade, MAX_SHADER_TRAIL)
	end
	local best = 0
	local prev = nil
	for i = 1, #samples do
		local p = samples[i]
		best = score_reveal(best, x, y, p, prev)
		prev = p
	end
	-- Ship as an extra circle/segment without mutating samples (safe with cached tables).
	local ship = opts.ship
	if ship and ship.r and ship.r > 0.5 then
		_ship_pt.x, _ship_pt.y, _ship_pt.r = ship.x, ship.y, ship.r * fade
		best = score_reveal(best, x, y, _ship_pt, prev)
	end
	return best
end

--- Whether a point is still covered by fog (inside a rect, not revealed).
-- opts: { trail, reveal_fade, fog_rects, ship, samples, storm_flash = {x,y,r,amount} }
function M.is_covered(x, y, fog_rects, opts)
	opts = opts or {}
	if not fog_rects or #fog_rects == 0 then
		return false
	end
	if not M.in_fog(x, y, fog_rects) then
		return false
	end
	local flash = opts.storm_flash
	if flash and (flash.amount or 0) > 0.15 and flash.r and flash.r > 0 then
		local dx, dy = x - flash.x, y - flash.y
		if dx * dx + dy * dy <= flash.r * flash.r then
			return false
		end
	end
	-- Reuse opts table fields; avoid allocating a fresh wrapper every call.
	if opts.fog_rects == nil then
		opts.fog_rects = fog_rects
	end
	local amount = M.reveal_amount(x, y, opts)
	if amount > REVEAL_COVERED_THRESH then
		return false
	end
	return true
end

function M.new_state(fog_rects)
	return {
		rects = fog_rects or {},
		trail = {},
		fog_alpha = 1,
		reveal_fade = 1,
		returning = false,
		return_t = 0,
		last_x = nil,
		last_y = nil,
		ship = nil, -- {x,y,r} current reveal dziobu
		storm_flash = nil, -- {x,y,r,amount} storm lightning
	}
end

function M.clear_trail(state)
	if not state then
		return
	end
	state.trail = {}
	state.last_x = nil
	state.last_y = nil
	state.returning = false
	state.return_t = 0
	state.fog_alpha = 1
	state.reveal_fade = 1
	state.ship = nil
end

--- Age the trail during the sail: points live for FOG_TRAIL_LIFE, then r → 0.
function M.update_trail(state, dt)
	if not state or not state.trail then
		return
	end
	local life = config.FOG_TRAIL_LIFE or 1.5
	local trail = state.trail
	local n = 0
	for i = 1, #trail do
		local p = trail[i]
		p.age = (p.age or 0) + dt
		if p.age < life then
			n = n + 1
			trail[n] = p
		end
	end
	for i = n + 1, #trail do
		trail[i] = nil
	end
	if n == 0 then
		state.last_x, state.last_y = nil, nil
	else
		local last = trail[n]
		state.last_x, state.last_y = last.x, last.y
	end
end

--- Add a trail point at the reveal center (already ahead of the bow). Spacing is limited.
function M.add_reveal(state, x, y, r)
	if not state then
		return
	end
	r = r or config.FOG_REVEAL_R
	local spacing = config.FOG_TRAIL_SPACING or 5
	local ship = state.ship
	if not ship then
		ship = { x = x, y = y, r = r }
		state.ship = ship
	else
		ship.x, ship.y, ship.r = x, y, r
	end
	if state.last_x then
		local dx = x - state.last_x
		local dy = y - state.last_y
		if dx * dx + dy * dy < spacing * spacing then
			local last = state.trail[#state.trail]
			if last then
				last.x, last.y, last.r = x, y, r
				last.age = 0
			end
			return
		end
	end
	state.trail[#state.trail + 1] = { x = x, y = y, r = r, age = 0 }
	state.last_x, state.last_y = x, y
end

--- Start the fog return (after a rescue or a wreck).
function M.begin_return(state)
	if not state or not state.rects or #state.rects == 0 then
		return
	end
	state.returning = true
	state.return_t = 0
	state.fog_alpha = 1
	state.ship = nil
end

--- Step the return: the trail fades (reveal_fade→0) over FOG_RETURN_TIME.
function M.update_return(state, dt)
	if not state or not state.returning then
		return true
	end
	local dur = config.FOG_RETURN_TIME or 0.5
	state.return_t = state.return_t + dt
	local u = state.return_t / dur
	if u >= 1 then
		M.clear_trail(state)
		state.returning = false
		return true
	end
	state.reveal_fade = 1 - u
	state.fog_alpha = 1
	return false
end

--- Deterministic variant pick from a list of positions (1-based index).
function M.choose_variants(variants, seed)
	local chosen = {}
	if not variants then
		return chosen
	end
	seed = seed or 1
	for i = 1, #variants do
		local opts = variants[i]
		if opts and #opts > 0 then
			local idx = ((seed + i * 17 - 1) % #opts) + 1
			local src = opts[idx]
			local copy = {}
			for k, v in pairs(src) do
				copy[k] = v
			end
			copy._variant_i = idx
			chosen[#chosen + 1] = copy
		end
	end
	return chosen
end

--- Validation: every position of every variant is fully under fog.
function M.validate_variants(variants, fog_rects)
	if not variants then
		return true
	end
	for i = 1, #variants do
		local opts = variants[i]
		for j = 1, #opts do
			local o = opts[j]
			local r = o.r or o.R or o.core or 10
			if not M.circle_in_fog(o.x, o.y, r, fog_rects) then
				return false, i, j
			end
		end
	end
	return true
end

function M.combo_count(fog_rocks, fog_whirlpools)
	local n = 1
	local function mul(variants)
		if not variants then
			return
		end
		for i = 1, #variants do
			local c = #(variants[i] or {})
			if c < 1 then
				c = 1
			end
			n = n * c
		end
	end
	mul(fog_rocks)
	mul(fog_whirlpools)
	return n
end

function M.apply_combo(fog_rocks, fog_whirlpools, indices)
	indices = indices or {}
	local rocks, whirls = {}, {}
	local k = 1
	if fog_rocks then
		for i = 1, #fog_rocks do
			local opts = fog_rocks[i]
			local idx = indices[k] or 1
			k = k + 1
			if opts and opts[idx] then
				local src = opts[idx]
				local copy = {}
				for key, v in pairs(src) do
					copy[key] = v
				end
				copy._variant_i = idx
				rocks[#rocks + 1] = copy
			end
		end
	end
	if fog_whirlpools then
		for i = 1, #fog_whirlpools do
			local opts = fog_whirlpools[i]
			local idx = indices[k] or 1
			k = k + 1
			if opts and opts[idx] then
				local src = opts[idx]
				local copy = {}
				for key, v in pairs(src) do
					copy[key] = v
				end
				copy._variant_i = idx
				whirls[#whirls + 1] = copy
			end
		end
	end
	return rocks, whirls
end

function M.all_combos(fog_rocks, fog_whirlpools)
	local lengths = {}
	if fog_rocks then
		for i = 1, #fog_rocks do
			lengths[#lengths + 1] = math.max(1, #(fog_rocks[i] or {}))
		end
	end
	if fog_whirlpools then
		for i = 1, #fog_whirlpools do
			lengths[#lengths + 1] = math.max(1, #(fog_whirlpools[i] or {}))
		end
	end
	if #lengths == 0 then
		return { {} }
	end
	local combos = { {} }
	for li = 1, #lengths do
		local next_c = {}
		for ci = 1, #combos do
			for v = 1, lengths[li] do
				local row = {}
				for j = 1, #combos[ci] do
					row[j] = combos[ci][j]
				end
				row[#row + 1] = v
				next_c[#next_c + 1] = row
			end
		end
		combos = next_c
	end
	return combos
end

M.rect_xy = rect_xy
M.MAX_SHADER_TRAIL = MAX_SHADER_TRAIL
M.REVEAL_COVERED_THRESH = REVEAL_COVERED_THRESH

return M
