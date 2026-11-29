-- Ship motion. No Defold API. Movement is to the right.

local wave = require("game.logic.wave")
local config = require("game.data.config")
local hazards = require("game.logic.hazards")

local M = {}

local function clamp(v, lo, hi)
	if v < lo then
		return lo
	end
	if v > hi then
		return hi
	end
	return v
end

--- A new ship. vx > 0 (sails to the right).
function M.new(x, y, vx, opts)
	opts = opts or {}
	return {
		x = x,
		y = y,
		vx = vx,
		vy = 0,
		state = "sail", -- "sail" | "saved" | "wreck"
		color = opts.color or 1,
		timer = 0,
	}
end

--- Step the motion. emitters = list of {x,y,phase}, k = WAVE_K.
-- in_channel: in the port channel the ship goes straight (no vertical steering).
-- opts: { def = level_def, t = time } — current/whirls z hazards.force.
function M.update(ship, dt, emitters, k, in_channel, opts)
	if ship.state ~= "sail" then
		return
	end
	opts = opts or {}

	if in_channel then
		ship.vy = 0
	else
		local s = config.STEER_SAMPLE
		local i_u = wave.intensity(ship.x, ship.y + s, emitters, k)
		local i_d = wave.intensity(ship.x, ship.y - s, emitters, k)
		local dI = i_u - i_d
		local target = clamp(dI * config.STEER_GAIN, -config.STEER_MAX, config.STEER_MAX)
		local a = 1 - math.exp(-config.STEER_SMOOTH * dt)
		ship.vy = ship.vy + (target - ship.vy) * a
	end

	local dvx, dvy = 0, 0
	if not in_channel and opts.def then
		dvx, dvy = hazards.force(ship.x, ship.y, opts.t or 0, opts.def)
	end

	ship.x = ship.x + (ship.vx + dvx) * dt
	ship.y = ship.y + (ship.vy + dvy) * dt
end

--- Simulate the route forward (does not mutate the original).
-- in_channel_fn(x,y) → bool; hit_fn(x,y) → bool (collision).
-- opts.def + opts.t0: przeszkadzajki (te same co w rejsie).
-- opts.fog_stop_fn(x,y) → true on the edge of covered fog (ends without a hit).
-- opts.core_fn(x,y) → bool (by default hazards.in_core z opts.def); nil = off.
-- Returns the list {x, y, hit}; ends after hit=true.
function M.predict(ship, emitters, k, opts)
	opts = opts or {}
	local duration = opts.duration or config.PREDICT_DURATION or 1.0
	local spacing = opts.spacing or config.PREDICT_SPACING or 8
	local dt = opts.dt or (1 / 30)
	local in_channel_fn = opts.in_channel_fn or function()
		return false
	end
	local hit_fn = opts.hit_fn or function()
		return false
	end
	local fog_stop_fn = opts.fog_stop_fn
	local def = opts.def
	local t = opts.t0 or 0
	local core_fn = opts.core_fn
	if core_fn == nil and def then
		core_fn = function(x, y)
			return hazards.in_core(x, y, def)
		end
	end

	local ghost = {
		x = ship.x,
		y = ship.y,
		vx = ship.vx,
		vy = ship.vy,
		state = "sail",
		color = ship.color,
		timer = 0,
	}
	local points = {}
	local acc = 0
	local lx, ly = ghost.x, ghost.y
	local elapsed = 0
	local was_in_fog = fog_stop_fn and fog_stop_fn(ghost.x, ghost.y)
	while elapsed < duration do
		local inch = in_channel_fn(ghost.x, ghost.y)
		M.update(ghost, dt, emitters, k, inch, { def = def, t = t + elapsed })
		elapsed = elapsed + dt
		local dx = ghost.x - lx
		local dy = ghost.y - ly
		acc = acc + math.sqrt(dx * dx + dy * dy)
		if acc >= spacing then
			acc = acc - spacing
			lx, ly = ghost.x, ghost.y
			-- Edge of covered fog: dots end, no red collision.
			if fog_stop_fn then
				local in_fog = fog_stop_fn(ghost.x, ghost.y)
				if in_fog and not was_in_fog then
					points[#points + 1] = { x = ghost.x, y = ghost.y, hit = false, fog = true }
					break
				end
				was_in_fog = in_fog
				-- Under covered fog do not draw further dots (and do not reveal collisions).
				if in_fog then
					break
				end
			end
			local hit = hit_fn(ghost.x, ghost.y) and true or false
			if not hit and core_fn and core_fn(ghost.x, ghost.y) then
				hit = true
			end
			points[#points + 1] = { x = ghost.x, y = ghost.y, hit = hit }
			if hit then
				break
			end
		end
	end
	return points
end

function M.mark_wreck(ship)
	if ship.state == "sail" then
		ship.state = "wreck"
		ship.vx = 0
		ship.vy = 0
		ship.timer = 0
	end
end

function M.mark_saved(ship)
	if ship.state == "sail" then
		ship.state = "saved"
		ship.vx = 0
		ship.vy = 0
		ship.timer = 0
	end
end

return M
