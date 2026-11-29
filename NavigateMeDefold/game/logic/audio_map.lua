-- Wave and distance mapped to sound parameters. Pure logic, no Defold API.
-- I = wave.intensity ∈ [0, 1]: 1 = center of the bright beams, 0 = dark band.

local M = {}

local function clamp01(v)
	if v < 0 then
		return 0
	end
	if v > 1 then
		return 1
	end
	return v
end

--- Beat frequency in Hz at a given intensity.
function M.beat_hz(intensity, beat_max_hz)
	local I = clamp01(intensity or 0)
	local mx = beat_max_hz or 6
	return mx * (1 - I)
end

--- beacon_b playback speed: 1 on the bright beams, about 1 + beat_max/base_hz in a dark band.
function M.beacon_speed(intensity, opts)
	opts = opts or {}
	local beat = M.beat_hz(intensity, opts.beat_max_hz)
	local base = opts.base_hz or 220
	return 1 + beat / base
end

--- Exponential smoothing: current moves toward target at rate.
function M.smooth(current, target, dt, rate)
	rate = rate or 8
	dt = dt or 0
	local alpha = 1 - math.exp(-rate * dt)
	return current + (target - current) * alpha
end

--- Gain is 1 at dist ≤ full_r, 0 at dist ≥ zero_r, linear in between.
function M.proximity_gain(dist, full_r, zero_r)
	dist = dist or 0
	full_r = full_r or 0
	zero_r = zero_r or full_r
	if zero_r < full_r then
		zero_r = full_r
	end
	if dist <= full_r then
		return 1
	end
	if dist >= zero_r or zero_r <= full_r then
		return 0
	end
	return clamp01(1 - (dist - full_r) / (zero_r - full_r))
end

--- Whirl gain: full inside R, 0 from far_mult × R outward (default 2.5).
function M.whirl_gain(dist, whirl_r, opts)
	opts = opts or {}
	local R = whirl_r or 48
	local far = (opts.far_mult or 2.5) * R
	return M.proximity_gain(dist, R, far)
end

--- Distance in x from a current band; math.huge when y is outside the band (if y1/y2 are set).
-- Inside [x1,x2] → 0.
function M.current_band_dist(x, y, zone)
	if not zone or zone.x1 == nil or zone.x2 == nil then
		return math.huge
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
		if y < y1 or y > y2 then
			return math.huge
		end
	end
	if x < x1 then
		return x1 - x
	end
	if x > x2 then
		return x - x2
	end
	return 0
end

--- Current gain from the distance to the band edge; full at 0, 0 from far_mult × half_w.
function M.current_gain(dist, half_w, opts)
	opts = opts or {}
	local hw = half_w or 35
	if hw < 1 then
		hw = 1
	end
	local far = (opts.far_mult or 2.5) * hw
	return M.proximity_gain(dist, 0, far)
end

--- Nearest whirl → gain (one voice, independent of how many whirls there are).
function M.nearest_whirl_gain(x, y, whirlpools, opts)
	opts = opts or {}
	local pools = whirlpools or {}
	if #pools == 0 then
		return 0
	end
	local best = 0
	for i = 1, #pools do
		local w = pools[i]
		local R = (w and (w.R or opts.whirl_r)) or 48
		local dx = (w.x or 0) - x
		local dy = (w.y or 0) - y
		local dist = math.sqrt(dx * dx + dy * dy)
		local g = M.whirl_gain(dist, R, opts)
		if g > best then
			best = g
		end
	end
	return best
end

--- Nearest current band → gain.
function M.nearest_current_gain(x, y, currents, opts)
	opts = opts or {}
	local zones = currents or {}
	if #zones == 0 then
		return 0
	end
	local best = 0
	for i = 1, #zones do
		local z = zones[i]
		local dist = M.current_band_dist(x, y, z)
		local x1, x2 = z.x1 or 0, z.x2 or 0
		local half = math.abs(x2 - x1) * 0.5
		if half < 1 then
			half = opts.half_w or 35
		end
		local g = M.current_gain(dist, half, opts)
		if g > best then
			best = g
		end
	end
	return best
end

--- Thunder gain: 1 at the storm center, min_gain far away (default 0.3).
function M.thunder_gain(dist, storm_r, opts)
	opts = opts or {}
	local R = storm_r or 56
	local min_g = opts.min_gain or 0.3
	local far = (opts.far_mult or 2.5) * R
	dist = dist or 0
	if dist <= 0 then
		return 1
	end
	if dist >= far then
		return min_g
	end
	return min_g + (1 - min_g) * (1 - dist / far)
end

return M
