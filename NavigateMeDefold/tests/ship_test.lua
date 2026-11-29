local config = require("game.data.config")
local wave = require("game.logic.wave")
local ship_logic = require("game.logic.ship")
local level = require("game.logic.level")

local emitters0 = level.emitters_from_phase(0)
local k = config.WAVE_K

-- Ship moves right (vx > 0).
local ship = ship_logic.new(40, 135, 28)
assert(ship.vx > 0)
local x0 = ship.x
ship_logic.update(ship, 0.5, emitters0, k, false)
assert(ship.x > x0, "ship should move right")
print("ship moves right OK")

-- Pull to toru w pionie: start poza grzbietem (y=135 at fazie 0),
-- after kilku sekundach closer jasnego pasma.
ship = ship_logic.new(80, 180, 20)
local dt = 1 / 30
local t = 0
while t < 4 do
	ship_logic.update(ship, dt, emitters0, k, false)
	t = t + dt
end
-- At denser beams the nearest need not be y=135; what matters is that the ship sits on a bright beam.
assert(math.abs(ship.y - 180) > 1, "ship should steer vertically")
local I = wave.intensity(ship.x, ship.y, emitters0, k)
assert(I > 0.55, string.format("ship should stay on bright lane I=%.3f y=%.1f", I, ship.y))
print("ship vertical lane seek OK")

assert(ship.state == "sail")

-- predict: does not mutate state; dots; hit ends the route.
ship = ship_logic.new(40, 135, 28)
local sx, sy, svx, svy = ship.x, ship.y, ship.vx, ship.vy
local hit_once = false
local pts = ship_logic.predict(ship, emitters0, k, {
	duration = config.PREDICT_DURATION,
	spacing = config.PREDICT_SPACING,
	dt = 1 / 30,
	in_channel_fn = function()
		return false
	end,
	hit_fn = function(x, y)
		if x > 55 and not hit_once then
			hit_once = true
			return true
		end
		return false
	end,
})
assert(ship.x == sx and ship.y == sy and ship.vx == svx and ship.vy == svy, "predict must not mutate ship")
assert(#pts >= 1, "predict should return points")
assert(pts[#pts].hit == true, "last point should be the hit")
for i = 1, #pts - 1 do
	assert(pts[i].hit == false, "points before hit must be clear")
end
print("ship predict OK")

-- Prediction horizon ~1 s (not ~2 s).
do
	assert(math.abs(config.PREDICT_DURATION - 1.0) < 1e-6, "PREDICT_DURATION should be 1s")
	ship = ship_logic.new(40, 135, 28)
	local clear = ship_logic.predict(ship, emitters0, k, {
		duration = config.PREDICT_DURATION,
		spacing = 4,
		dt = 1 / 30,
		hit_fn = function()
			return false
		end,
	})
	assert(#clear >= 1)
	local last = clear[#clear]
	-- At vx=28, 1 s → about +28 px; vertical steering does not change x much.
	local dx = last.x - ship.x
	assert(dx > 20 and dx < 40, string.format("1s predict should reach ~28px ahead, got dx=%.1f", dx))
	local long = ship_logic.predict(ship, emitters0, k, {
		duration = 2.0,
		spacing = 4,
		dt = 1 / 30,
		hit_fn = function()
			return false
		end,
	})
	assert(long[#long].x > last.x + 10, "2s horizon should reach farther than 1s")
end
print("ship predict horizon ~1s OK")

print("ship_test OK")
