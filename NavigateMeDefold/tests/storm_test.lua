local config = require("game.data.config")
local storm = require("game.logic.storm")
local hazards = require("game.logic.hazards")
local ship_logic = require("game.logic.ship")
local level = require("game.logic.level")
local bot = require("game.logic.bot")
local map = require("game.data.map")

local st = {
	x = 100,
	y = 135,
	vx = 20,
	vy = 0,
	r = 40,
	t0 = 0,
	wind = 30,
	rain = 0.4,
	flash_every = 4,
	flash_dur = 0.5,
}

-- Dryf: pozycja = start + v·t
do
	local x0, y0 = storm.pos(0, st)
	assert(math.abs(x0 - 100) < 1e-9 and math.abs(y0 - 135) < 1e-9)
	local x1, y1 = storm.pos(2, st)
	assert(math.abs(x1 - 140) < 1e-9 and math.abs(y1 - 135) < 1e-9, "drift x")
end
print("storm drift OK")

-- Force wiatru zero poza the cloud
do
	local fx, fy = storm.force(200, 135, 0, st)
	assert(math.abs(fx) < 1e-9 and math.abs(fy) < 1e-9, "outside cloud")
	fx, fy = storm.force(100, 135, 0, st)
	assert(fx > 20 and math.abs(fy) < 1e-6, "center wind along +vx")
	fx, fy = storm.force(100 + 39, 135, 0, st)
	assert(fx > 0 and fx < 30, "edge weaker than center")
end
print("storm wind force OK")

-- rain_factor
do
	assert(math.abs(storm.rain_factor(200, 135, 0, st) - 1) < 1e-9, "no rain outside")
	assert(math.abs(storm.rain_factor(100, 135, 0, st) - 0.4) < 1e-9, "rain under cloud")
end
print("storm rain_factor OK")

-- Flash w czasie
do
	assert(storm.lightning(0, st) < 0.01, "no flash at t=0")
	assert(storm.lightning(1, st) < 0.01, "no flash mid-period")
	local near = storm.lightning(3.8, st) -- every=4, dur=0.5 → window [3.5, 4)
	assert(near > 0.5, "flash near end of period")
	assert(storm.lightning(4.1, st) < 0.01, "flash ends")
	local idx = storm.flash_index(3.8, st)
	assert(idx == 1, "first flash index")
end
print("storm lightning OK")

-- Determinism
do
	local a1 = { storm.pos(1.25, st) }
	local a2 = { storm.force(110, 140, 1.25, st) }
	local a3 = storm.rain_factor(110, 140, 1.25, st)
	local a4 = storm.lightning(3.7, st)
	local b1 = { storm.pos(1.25, st) }
	local b2 = { storm.force(110, 140, 1.25, st) }
	assert(a1[1] == b1[1] and a1[2] == b1[2])
	assert(a2[1] == b2[1] and a2[2] == b2[2])
	assert(a3 == storm.rain_factor(110, 140, 1.25, st))
	assert(a4 == storm.lightning(3.7, st))
end
print("storm determinism OK")

-- hazards.force sees the storm wind
do
	local def = { storm = st }
	local fx, fy = hazards.force(100, 135, 0, def)
	assert(fx > 15, "hazards includes storm wind")
	fx, fy = hazards.force(300, 135, 0, def)
	assert(math.abs(fx) < 1e-9 and math.abs(fy) < 1e-9)
end
print("hazards storm wind OK")

-- predict wygina  z wiatrem
do
	local emitters = level.emitters_from_phase(0)
	local ship = ship_logic.new(60, 135, 28)
	local plain = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 2.0,
		spacing = 4,
		dt = 1 / 30,
		def = nil,
	})
	local blown = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 2.0,
		spacing = 4,
		dt = 1 / 30,
		def = {
			storm = { x = 80, y = 135, vx = 0, vy = 40, r = 80, wind = 40, t0 = 0 },
		},
		t0 = 0,
	})
	assert(#plain >= 2 and #blown >= 2)
	assert(blown[#blown].y > plain[#plain].y + 3, "predict bends with storm wind")
end
print("predict uses storm wind OK")

-- make() + make_test()
do
	local rng = bot.rng_new(42)
	local a = storm.make(rng, 8, 120, 150)
	assert(a.x and a.y and a.vx and a.r)
	local rng2 = bot.rng_new(42)
	local b = storm.make(rng2, 8, 120, 150)
	assert(a.x == b.x and a.y == b.y and a.vx == b.vx, "make determinism")
	local t = storm.make_test()
	assert(t.r and t.vx)
end
print("storm.make OK")

-- Kierunek 8 + histereza + klatka flash (wizual v4)
do
	assert(storm.dir8_nearest(0) == 0)
	assert(storm.dir8_nearest(44) == 1)
	assert(storm.dir8_nearest(46) == 1)
	assert(storm.dir8_nearest(180) == 4)
	assert(storm.dir8_nearest(315) == 7)
	local moving = { x = 0, y = 0, vx = 10, vy = 0, r = 40, t0 = 0 }
	assert(storm.dir8(0, moving, nil) == 0)
	-- Na granicy 22.5° z hysteresis zostaje at 0.
	moving.vy = 10 * math.tan(math.rad(28))
	assert(storm.dir8(0, moving, 0) == 0, "hysteresis holds dir 0 near boundary")
	moving.vy = 10 * math.tan(math.rad(40))
	assert(storm.dir8(0, moving, 0) == 1, "switches after leaving hysteresis band")
	local fl = {
		x = 0, y = 0, vx = 1, vy = 0, r = 40, t0 = 0,
		flash_every = 4, flash_dur = 0.5,
	}
	assert(storm.flash_frame(0, fl) == 0)
	assert(storm.flash_frame(3.8, fl) >= 1)
	assert(storm.flash_frame(3.9, fl) == 3 or storm.lightning(3.9, fl) > 0.9)
end
print("storm dir8/flash_frame OK")

-- Bot / human_trials go through ship.update → hazards.force (storm wind included).
do
	local prepared = {
		speed = 28,
		gate_y = 135,
		rocks = {},
		whirlpools = {},
		currents = {},
		storm = { x = 40, y = 135, vx = 0, vy = 1, r = 80, wind = 50, t0 = 0 },
	}
	local ship = ship_logic.new(16, 135, 28, {})
	local y0 = ship.y
	local t = 0
	local em = level.emitters_from_phase(0)
	while t < 1.5 do
		-- in_channel=false → hazards (like the bot outside the strait)
		ship_logic.update(ship, 1 / 30, em, config.WAVE_K, false, { def = prepared, t = t })
		t = t + 1 / 30
	end
	assert(ship.y > y0 + 8, "bot-path ship drifts with storm wind (can_clear/human_trials share this)")
end
print("bot path uses storm wind OK")

print("storm_test OK")
