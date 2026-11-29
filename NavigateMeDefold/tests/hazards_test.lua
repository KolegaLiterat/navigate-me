local config = require("game.data.config")
local hazards = require("game.logic.hazards")
local ship_logic = require("game.logic.ship")
local level = require("game.logic.level")
local map = require("game.data.map")

local pool = { x = 200, y = 135, R = 36, core = 8, pull = 30 }
local def_whirl = { whirlpools = { pool } }

-- Force 0 poza R
do
	local fx, fy = hazards.force(200 + 40, 135, 0, def_whirl)
	assert(math.abs(fx) < 1e-9 and math.abs(fy) < 1e-9, "force outside R must be 0")
	fx, fy = hazards.whirl_force_at(200, 135 + 40, pool)
	assert(math.abs(fx) < 1e-9 and math.abs(fy) < 1e-9)
end
print("force 0 outside R OK")

-- Force grows ku the center (radialnie w side centrum)
do
	local _, fy_edge = hazards.whirl_force_at(200, 135 + 30, pool)
	local _, fy_mid = hazards.whirl_force_at(200, 135 + 16, pool)
	local _, fy_core = hazards.whirl_force_at(200, 135 + 8, pool)
	-- Nad wirkiem: dy ujemne w sile (pulls w bottom ku y=135)
	assert(fy_edge < 0 and fy_mid < 0 and fy_core < 0, "should pull toward center")
	assert(math.abs(fy_mid) > math.abs(fy_edge), "stronger closer to center")
	assert(math.abs(fy_core) >= math.abs(fy_mid) - 1e-6, "at core >= mid")
	-- Component styczna (at punkcie on osi y: radial = (0,-1), styczna = (1,0))
	local fx, _ = hazards.whirl_force_at(200, 135 + 16, pool)
	assert(math.abs(fx) > 1, "tangential component should be present")
end
print("force grows toward core OK")

-- Core topi
do
	assert(hazards.in_core(200, 135, def_whirl), "center is in core")
	assert(hazards.in_core(200 + 7, 135, def_whirl), "near core edge")
	assert(not hazards.in_core(200 + 20, 135, def_whirl), "outside core")
end
print("core sink check OK")

-- Strefa current: zero poza pasem, constant vy w band (without y1/y2 = whole height)
do
	local def = { currents = { { x1 = 100, x2 = 170, vy = 30 } } }
	local dx, dy = hazards.force(50, 135, 0, def)
	assert(math.abs(dx) < 1e-9 and math.abs(dy) < 1e-9, "force outside zone = 0")
	dx, dy = hazards.force(200, 135, 0, def)
	assert(math.abs(dy) < 1e-9, "force past zone = 0")
	dx, dy = hazards.force(135, 100, 0, def)
	assert(math.abs(dx) < 1e-9 and math.abs(dy - 30) < 1e-9, "force inside zone = vy")
	dx, dy = hazards.force(100, 200, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "on x1 edge still in zone")
	dx, dy = hazards.force(170, 50, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "on x2 edge still in zone")
	-- Without y1/y2: force also high / low
	dx, dy = hazards.force(135, 40, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "no y1/y2 → force at low y")
	dx, dy = hazards.force(135, 230, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "no y1/y2 → force at high y")
end
print("current zone force OK")

-- Strefa z y1/y2: zero above i under a rectangle
do
	local def = { currents = { { x1 = 100, x2 = 170, y1 = 110, y2 = 160, vy = 30 } } }
	local _, dy = hazards.force(135, 135, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "inside y1/y2 = vy")
	_, dy = hazards.force(135, 100, 0, def)
	assert(math.abs(dy) < 1e-9, "below y1 = 0")
	_, dy = hazards.force(135, 170, 0, def)
	assert(math.abs(dy) < 1e-9, "above y2 = 0")
	_, dy = hazards.force(135, 110, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "on y1 edge in zone")
	_, dy = hazards.force(135, 160, 0, def)
	assert(math.abs(dy - 30) < 1e-9, "on y2 edge in zone")
	_, dy = hazards.force(50, 135, 0, def)
	assert(math.abs(dy) < 1e-9, "outside x still 0")
end
print("current zone y1/y2 bounds OK")

-- Period zignorowany (stary sztorm removed): vy constants w czasie
do
	local def = { currents = { { x1 = 100, x2 = 170, vy = 12, period = 8 } } }
	local _, v0 = hazards.force(135, 135, 0, def)
	local _, v2 = hazards.force(135, 135, 2, def)
	local _, v4 = hazards.force(135, 135, 4, def)
	assert(math.abs(v0 - 12) < 1e-9 and math.abs(v2 - 12) < 1e-9 and math.abs(v4 - 12) < 1e-9,
		"period no longer modulates current")
end
print("current zone no period OK")

-- predict includes whirls (dots turn toward the side whirl)
do
	local emitters = level.emitters_from_phase(0)
	local ship = ship_logic.new(160, 135, 28)
	local plain = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 1.0,
		spacing = 4,
		dt = 1 / 30,
		def = nil,
	})
	local pulled = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 1.0,
		spacing = 4,
		dt = 1 / 30,
		def = {
			whirlpools = { { x = 200, y = 200, R = 80, core = 8, pull = 40 } },
		},
		t0 = 0,
	})
	assert(#plain >= 2 and #pulled >= 2)
	local function mean_y(pts)
		local s = 0
		for i = 1, #pts do
			s = s + pts[i].y
		end
		return s / #pts
	end
	assert(mean_y(pulled) > mean_y(plain) + 1, "predict path should bend toward whirl")
end
print("predict uses whirl OK")

-- predict includes strefy current
do
	local emitters = level.emitters_from_phase(0)
	local ship = ship_logic.new(80, 135, 28)
	local plain = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 2.0,
		spacing = 4,
		dt = 1 / 30,
		def = nil,
	})
	local drifted = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 2.0,
		spacing = 4,
		dt = 1 / 30,
		def = {
			currents = { { x1 = 90, x2 = 160, vy = 40 } },
		},
		t0 = 0,
	})
	assert(#plain >= 2 and #drifted >= 2)
	local function last_y(pts)
		return pts[#pts].y
	end
	assert(last_y(drifted) > last_y(plain) + 5, "predict path should rise through upward current zone")
end
print("predict uses current zones OK")

-- Sinking w wirze: wrak w HUD, without przeszkody w wrecks
do
	local d = {
		id = 99,
		goal = 3,
		speed = 28,
		starts = { 135 },
		walls = {},
		rocks = {},
		whirlpools = { { x = 40, y = 135, R = 36, core = 8, pull = 30 } },
	}
	local s = level.new(d, map)
	assert(s.ship)
	s.ship.x = 40
	s.ship.y = 135
	level.update(s, 0.05, 0)
	assert(s.wreck_count == 1, "whirl sink counts as wreck")
	assert(#s.wrecks == 0, "whirl sink leaves no obstacle")
	assert(s.ship.state == "wreck")
	local saw = false
	for i = 1, #s.events do
		if s.events[i].type == "whirl_sink" then
			saw = true
		end
	end
	assert(saw, "whirl_sink event expected")
end
print("whirl sink no obstacle OK")

-- Trzy whirls → failed without wreck sprites
do
	local d = {
		id = 99,
		goal = 3,
		speed = 28,
		starts = { 135 },
		walls = {},
		rocks = {},
		whirlpools = { { x = 40, y = 135, R = 36, core = 8, pull = 30 } },
	}
	local s = level.new(d, map)
	for _ = 1, config.MAX_WRECKS do
		if s.status == "between" then
			s.pause = 0
			level.update(s, 0.05, 0)
		end
		s.ship.x = 40
		s.ship.y = 135
		level.update(s, 0.05, 0)
	end
	assert(s.status == "failed")
	assert(#s.wrecks == 0)
	assert(s.wreck_count >= config.MAX_WRECKS)
end
print("whirl wrecks hit limit OK")

print("hazards_test OK")
