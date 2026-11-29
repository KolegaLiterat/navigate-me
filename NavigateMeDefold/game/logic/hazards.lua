-- Whirls, current zones and storm wind. Pure logic, no Defold API.
-- force(x, y, t, def) → dodatkowa speed (dvx, dvy) used w ship/predict/sim.

local config = require("game.data.config")
local storm = require("game.logic.storm")

local M = {}

local function whirl_defaults(w)
	return w.R or config.WHIRL_R, w.core or config.WHIRL_CORE, w.pull or config.WHIRL_PULL
end

--- Force from one whirl at a point (px/s). 0 outside R; grows linearly to the pull at the core.
-- Component radialna + weak styczna (turn around whirl).
function M.whirl_force_at(x, y, w)
	if not w then
		return 0, 0
	end
	local R, core, pull = whirl_defaults(w)
	local dx = w.x - x
	local dy = w.y - y
	local dist2 = dx * dx + dy * dy
	if dist2 >= R * R or dist2 < 1e-12 then
		return 0, 0
	end
	local dist = math.sqrt(dist2)
	local strength
	if dist <= core then
		strength = pull
	else
		strength = pull * (R - dist) / (R - core)
	end
	local nx = dx / dist
	local ny = dy / dist
	-- Styczna (CCW): (-ny, nx)
	local tang = strength * (config.WHIRL_TANGENTIAL or 0.35)
	local dvx = nx * strength + (-ny) * tang
	local dvy = ny * strength + nx * tang
	return dvx, dvy
end

--- Instant vy of one current zone (constant; the old period/sine is gone — the storm replaced it).
function M.zone_vy(t, zone)
	if not zone then
		return 0
	end
	return zone.vy or 0
end

--- Zone rectangle bounds. Without y1/y2 there is no vertical limit (nil, nil).
function M.zone_xy(zone)
	if not zone or zone.x1 == nil or zone.x2 == nil then
		return nil
	end
	local x1, x2 = zone.x1, zone.x2
	if x1 > x2 then
		x1, x2 = x2, x1
	end
	local y1, y2 = zone.y1, zone.y2
	if y1 ~= nil or y2 ~= nil then
		y1 = y1 or y2
		y2 = y2 or y1
		if y1 > y2 then
			y1, y2 = y2, y1
		end
	else
		y1, y2 = nil, nil
	end
	return x1, x2, y1, y2
end

--- Whether point (x, y) is inside the zone rectangle [x1,x2]×[y1,y2] (y is optional).
function M.in_zone(x, y, zone)
	local x1, x2, y1, y2 = M.zone_xy(zone)
	if not x1 then
		return false
	end
	if x < x1 or x > x2 then
		return false
	end
	if y1 ~= nil and (y < y1 or y > y2) then
		return false
	end
	return true
end

--- Current speed at a point: sum of the active zones.
function M.current_velocity(x, y, t, def)
	if not def then
		return 0, 0
	end
	local zones = def.currents
	if not zones then
		return 0, 0
	end
	local dvy = 0
	for i = 1, #zones do
		local z = zones[i]
		if M.in_zone(x, y, z) then
			dvy = dvy + M.zone_vy(t, z)
		end
	end
	return 0, dvy
end

--- Sum of whirls and current zones at a point.
function M.force(x, y, t, def)
	local dvx, dvy = 0, 0
	if not def then
		return dvx, dvy
	end
	local pools = def.whirlpools
	if pools then
		for i = 1, #pools do
			local fx, fy = M.whirl_force_at(x, y, pools[i])
			dvx = dvx + fx
			dvy = dvy + fy
		end
	end
	local cx, cy = M.current_velocity(x, y, t, def)
	dvx, dvy = dvx + cx, dvy + cy
	if def.storm then
		local sx, sy = storm.force(x, y, t, def.storm)
		dvx, dvy = dvx + sx, dvy + sy
	end
	return dvx, dvy
end

--- Whether a point is in the core of any whirl (sinking).
function M.in_core(x, y, def)
	if not def then
		return false
	end
	local pools = def.whirlpools
	if not pools then
		return false
	end
	for i = 1, #pools do
		local w = pools[i]
		local core = w.core or config.WHIRL_CORE
		local dx = x - w.x
		local dy = y - w.y
		if dx * dx + dy * dy <= core * core then
			return true, w
		end
	end
	return false
end

return M
