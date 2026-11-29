-- Storm cloud drifting across a segment. Pure logic, no Defold API.
-- def.storm = { x, y, vx, vy, r, t0? } — (x,y) pozycja w chwili t0 (by default 0).

local config = require("game.data.config")

local M = {}

local function storm_r(storm)
	return (storm and storm.r) or config.STORM_R or 48
end

--- Cloud center at time t: drift plus two waves (turns and speed changes).
-- Waves are described by storm.wob = { ax, ay, fx, fy, px, py, ax2, ay2, fx2, fy2, px2, py2 } (from the seed).
local function wob_terms(dt, w)
	if not w then
		return 0, 0, 0, 0
	end
	local ox = (w.ax or 0) * math.sin((w.fx or 0) * dt + (w.px or 0)) + (w.ax2 or 0) * math.sin((w.fx2 or 0) * dt + (w.px2 or 0))
	local oy = (w.ay or 0) * math.sin((w.fy or 0) * dt + (w.py or 0)) + (w.ay2 or 0) * math.sin((w.fy2 or 0) * dt + (w.py2 or 0))
	local dvx = (w.ax or 0) * (w.fx or 0) * math.cos((w.fx or 0) * dt + (w.px or 0)) + (w.ax2 or 0) * (w.fx2 or 0) * math.cos((w.fx2 or 0) * dt + (w.px2 or 0))
	local dvy = (w.ay or 0) * (w.fy or 0) * math.cos((w.fy or 0) * dt + (w.py or 0)) + (w.ay2 or 0) * (w.fy2 or 0) * math.cos((w.fy2 or 0) * dt + (w.py2 or 0))
	return ox, oy, dvx, dvy
end

--- Drift across a segment: every few seconds a new random target and speed. Deterministic.
local function seg_at(storm, dt)
	local segs = storm.segs
	if not segs or #segs == 0 then
		return nil
	end
	local s = segs[1]
	for i = 2, #segs do
		if segs[i].t0 <= dt then
			s = segs[i]
		else
			break
		end
	end
	return s
end

function M.pos(t, storm)
	if not storm then
		return 0, 0
	end
	local dt = (t or 0) - (storm.t0 or 0)
	local ox, oy = wob_terms(dt, storm.wob)
	local s = seg_at(storm, dt)
	if s then
		return s.x0 + s.vx * (dt - s.t0) + ox, s.y0 + s.vy * (dt - s.t0) + oy
	end
	return (storm.x or 0) + (storm.vx or 0) * dt + ox, (storm.y or 0) + (storm.vy or 0) * dt + oy
end

--- Instant cloud velocity (this is the wind direction).
function M.vel(t, storm)
	if not storm then
		return 0, 0
	end
	local dt = (t or 0) - (storm.t0 or 0)
	local _, _, dvx, dvy = wob_terms(dt, storm.wob)
	local s = seg_at(storm, dt)
	if s then
		return s.vx + dvx, s.vy + dvy
	end
	return (storm.vx or 0) + dvx, (storm.vy or 0) + dvy
end

--- Whether a point is under the cloud (circle of radius r).
function M.under(x, y, t, storm)
	if not storm then
		return false
	end
	local cx, cy = M.pos(t, storm)
	local r = storm_r(storm)
	local dx, dy = x - cx, y - cy
	return dx * dx + dy * dy <= r * r
end

local function wind_dir(t, storm)
	local vx, vy = M.vel(t, storm)
	local len = math.sqrt(vx * vx + vy * vy)
	if len < 1e-6 then
		return 1, 0
	end
	return vx / len, vy / len
end

--- Wind force (px/s) at a point. 0 outside the cloud; full STORM_WIND at the center, falling off to the rim.
function M.force(x, y, t, storm)
	if not storm then
		return 0, 0
	end
	local cx, cy = M.pos(t, storm)
	local r = storm_r(storm)
	local dx, dy = x - cx, y - cy
	local dist2 = dx * dx + dy * dy
	if dist2 >= r * r then
		return 0, 0
	end
	local dist = math.sqrt(dist2)
	local fall = 1 - dist / r
	-- Porywy: force faluje between (1-G) a (1+G) around STORM_WIND.
	local g = config.STORM_GUST or 0.5
	-- Two waves at incommensurate frequencies; the rhythm does not repeat.
	local f = config.STORM_GUST_FREQ or 1.7
	local tt = t or 0
	local gp = storm.gust_phase or 0
	local gust = 1 + g * (0.6 * math.sin(f * tt + gp) + 0.4 * math.sin(f * 2.37 * tt + gp * 1.7))
	local wind = (storm.wind or config.STORM_WIND or 18) * fall * gust
	local nx, ny = wind_dir(t, storm)
	return nx * wind, ny * wind
end

--- Fog-reveal multiplier (1 = normal, below 1 = rain shortens the bow reveal).
function M.rain_factor(x, y, t, storm)
	if not storm then
		return 1
	end
	if not M.under(x, y, t, storm) then
		return 1
	end
	return storm.rain or config.STORM_RAIN_FACTOR or 0.45
end

--- Flash intensity 0..1 at time t (a window every STORM_FLASH_EVERY, length STORM_FLASH_DUR).
function M.lightning(t, storm)
	if not storm then
		return 0
	end
	local every = storm.flash_every or config.STORM_FLASH_EVERY or 4
	local dur = storm.flash_dur or config.STORM_FLASH_DUR or 0.25
	if every <= 0 or dur <= 0 then
		return 0
	end
	local t0 = storm.t0 or 0
	local elapsed = (t or 0) - t0
	if elapsed < 0 then
		return 0
	end
	-- Pierwszy flash after `every` (not w t=0), potem co every.
	local cycle = elapsed % every
	-- Align: flash near end of each period so first is at t≈every.
	local start = every - dur
	if cycle < start then
		return 0
	end
	local u = (cycle - start) / dur
	if u > 1 then
		return 0
	end
	-- Short plateau in the center.
	if u < 0.2 then
		return u / 0.2
	end
	if u > 0.8 then
		return (1 - u) / 0.2
	end
	return 1
end

--- Flash number (1-based) during an active flash, otherwise nil — so memory records it once.
function M.flash_index(t, storm)
	if M.lightning(t, storm) <= 0 then
		return nil
	end
	local every = storm.flash_every or config.STORM_FLASH_EVERY or 4
	local t0 = storm.t0 or 0
	local elapsed = (t or 0) - t0
	if elapsed < 0 then
		return nil
	end
	return math.floor(elapsed / every) + 1
end

local DEG = 180 / math.pi

--- Velocity angle in degrees [0, 360): 0 = +X (right), counter-clockwise (same as Defold).
function M.vel_deg(t, storm)
	local vx, vy = M.vel(t, storm)
	if math.abs(vx) < 1e-9 and math.abs(vy) < 1e-9 then
		return 0
	end
	local deg = math.atan2(vy, vx) * DEG
	if deg < 0 then
		deg = deg + 360
	end
	return deg
end

--- Nearest of 8 directions (0..7 → 0°, 45°, ...) with no hysteresis.
function M.dir8_nearest(deg)
	deg = deg % 360
	if deg < 0 then
		deg = deg + 360
	end
	return math.floor((deg + 22.5) / 45) % 8
end

--- Direction row 0..7 with hysteresis (~STORM_DIR_HYST degrees), so it does not flicker on a boundary.
-- prev = previous index or nil.
function M.dir8(t, storm, prev)
	local deg = M.vel_deg(t, storm)
	local nearest = M.dir8_nearest(deg)
	if prev == nil then
		return nearest
	end
	prev = prev % 8
	if nearest == prev then
		return prev
	end
	local hyst = config.STORM_DIR_HYST or 10
	local center = prev * 45
	local delta = deg - center
	while delta > 180 do
		delta = delta - 360
	end
	while delta < -180 do
		delta = delta + 360
	end
	-- Stay at prev until you leave ±(22.5 + hyst) from the sector center.
	if math.abs(delta) <= 22.5 + hyst then
		return prev
	end
	return nearest
end

--- Flash column 0..3: 0 outside the window, 1→3 rising with storm.lightning.
function M.flash_frame(t, storm)
	local flash = M.lightning(t, storm)
	if flash <= 0 then
		return 0
	end
	local col = math.ceil(flash * 3)
	if col < 1 then
		col = 1
	elseif col > 3 then
		col = 3
	end
	return col
end

--- Storm definition for the generator (rng from bot.rng_new, or a table with next/range).
function M.make(rng, n, entry_y, gate_y)
	n = n or 1
	entry_y = entry_y or 135
	gate_y = gate_y or entry_y
	local function rnd(a, b)
		if rng and rng.range then
			return rng:range(a, b)
		end
		if rng and rng.next then
			return a + (b - a) * rng:next()
		end
		return (a + b) * 0.5
	end
	local mid_y = (entry_y + gate_y) * 0.5
	local x = rnd(70, 160)
	local y = mid_y + rnd(-50, 50)
	if y < 60 then
		y = 60
	elseif y > 220 then
		y = 220
	end
	local speed = (config.STORM_DRIFT_MIN or 8) + rnd(0, (config.STORM_DRIFT_MAX or 16) - (config.STORM_DRIFT_MIN or 8))
	local ang = rnd(-0.45, 0.45)
	local A = config.STORM_WOB_AMP or 30
	local wob = {
		ax = rnd(0.4, 1.0) * A, fx = rnd(0.25, 0.45), px = rnd(0, 6.283),
		ay = rnd(0.6, 1.2) * A, fy = rnd(0.3, 0.55), py = rnd(0, 6.283),
		ax2 = rnd(0.2, 0.5) * A, fx2 = rnd(0.8, 1.3), px2 = rnd(0, 6.283),
		ay2 = rnd(0.2, 0.5) * A, fy2 = rnd(0.9, 1.4), py2 = rnd(0, 6.283),
	}
	-- Dryf after odcinkach: co SEG_MIN–SEG_MAX s nowy cel w range mapy i nowa speed.
	local segs = {}
	local st, px, py = 0, x, y
	local vmax = (config.STORM_DRIFT_MAX or 16) * (config.STORM_SEG_SPEED_MUL or 1.6)
	for i = 1, (config.STORM_SEGS or 16) do
		local dur = rnd(config.STORM_SEG_MIN or 1.2, config.STORM_SEG_MAX or 3.5)
		local tx, ty = rnd(60, 420), rnd(50, 220)
		local sp = rnd(config.STORM_DRIFT_MIN or 8, vmax)
		local dx, dy = tx - px, ty - py
		local d = math.sqrt(dx * dx + dy * dy)
		if d < 1 then
			d = 1
		end
		local svx, svy = dx / d * sp, dy / d * sp
		if i == 1 then
			svx, svy = speed * math.cos(ang), speed * math.sin(ang)
		end
		segs[i] = { t0 = st, x0 = px, y0 = py, vx = svx, vy = svy }
		px, py = px + svx * dur, py + svy * dur
		st = st + dur
	end
	return {
		wob = wob,
		segs = segs,
		gust_phase = rnd(0, 6.283),
		x = x,
		y = y,
		vx = speed * math.cos(ang),
		vy = speed * math.sin(ang),
		r = config.STORM_R or 48,
		t0 = 0,
		n = n,
	}
end

--- A fixed storm for boot STORM_TEST (readable on screenshots; wobble becomes direction changes).
function M.make_test()
	local A = (config.STORM_WOB_AMP or 30) * 1.35
	return {
		x = 200,
		y = 155,
		vx = 11,
		vy = 2.5,
		r = config.STORM_R or 48,
		t0 = 0,
		-- Pierwszy flash w [2.2, 3.0).
		flash_every = 3.0,
		flash_dur = 0.8,
		-- Stronger waves: on screenshots a visible change across the 8 directions.
		wob = {
			ax = 0.9 * A, fx = 0.55, px = 0.4,
			ay = 1.1 * A, fy = 0.75, py = 1.2,
			ax2 = 0.45 * A, fx2 = 1.4, px2 = 2.1,
			ay2 = 0.55 * A, fy2 = 1.6, py2 = 0.7,
		},
	}
end

return M
