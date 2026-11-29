local mapdraw = require("game.logic.mapdraw")
local config = require("game.data.config")
local run_logic = require("game.logic.run")

local function approx_color(p, c, tol)
	tol = tol or 25
	assert(p, "missing pixel")
	assert(math.abs(p[1] - c[1]) <= tol, string.format("R %d vs %d", p[1], c[1]))
	assert(math.abs(p[2] - c[2]) <= tol, string.format("G %d vs %d", p[2], c[2]))
	assert(math.abs(p[3] - c[3]) <= tol, string.format("B %d vs %d", p[3], c[3]))
end

-- Rock odkryta → kolor rocks; nieodkryta → fog; trail → kolor ship
do
	local mem = run_logic.memory_new()
	local rock_seen = { x = 120, y = 140, r = 10 }
	local rock_hidden = { x = 200, y = 140, r = 10 }
	run_logic.mark_circle(mem, rock_seen.x, rock_seen.y, 16)

	local trail = {}
	for i = 0, 20 do
		trail[#trail + 1] = { x = 40 + i * 3, y = 150 }
	end
	-- Odkryj also the zone trail (poza fog punch — trail rysowany after mgle)
	for i = 1, #trail do
		run_logic.mark_circle(mem, trail[i].x, trail[i].y, 8)
	end

	local seg = {
		n = 1,
		def = {
			rocks = {
				rock_seen,
				rock_hidden,
				{ x = config.GATE_X, y = 100, r = 10, gate_buoy = true },
				{ x = config.GATE_X, y = 180, r = 10, gate_buoy = true },
			},
			whirlpools = {},
			currents = {},
			mast_left = { x = config.GATE_X, y = 100 },
			mast_right = { x = config.GATE_X, y = 180 },
		},
		memory = mem,
		trails = { [1] = trail },
		wrecks = {},
	}

	local img = mapdraw.draw_segment(seg, 240, 135)
	assert(img.w == 240 and img.h == 135)

	local header = config.MAP_NUM_HEADER or 0
	local function wx(x)
		return x / config.WORLD_WIDTH * img.w
	end
	local function wy(y)
		local map_h = img.h - header
		return header + (config.WORLD_HEIGHT - y) / config.WORLD_HEIGHT * map_h
	end

	local function sample(xw, yw)
		return mapdraw.get_pixel(img, math.floor(wx(xw) + 0.5), math.floor(wy(yw) + 0.5))
	end

	approx_color(sample(rock_seen.x, rock_seen.y), mapdraw.COLOR.rock, 40)
	approx_color(sample(rock_hidden.x, rock_hidden.y), mapdraw.COLOR.fog, 40)

	local mid = trail[11]
	approx_color(sample(mid.x, mid.y), mapdraw.COLOR.trail[1], 50)
end
print("mapdraw rock/fog/trail OK")

-- Layout: min. ~60% height; clamp scrolla; short route centered
do
	local L1 = mapdraw.layout(1, 0, false)
	assert(L1.max_scroll == 0)
	assert(L1.strip_h >= config.WORLD_HEIGHT * 0.59, "min height ~60%")
	assert(math.abs(L1.root_x - (config.WORLD_WIDTH - L1.total_w) * 0.5) < 1e-6)
	local L6 = mapdraw.layout(6, 9999, false)
	assert(L6.scroll == L6.max_scroll)
	assert(L6.max_scroll > 0)
	local L6b = mapdraw.layout(6, -10, false)
	assert(L6b.scroll == 0)
	local La = mapdraw.layout(6, 0, false)
	local Lb = mapdraw.layout(6, (config.MAP_SCROLL_STEP or 40), false)
	assert(La.max_scroll > 0)
	assert(Lb.scroll > La.scroll)
	assert(Lb.root_x ~= La.root_x, "scroll must change root_x")
end
print("mapdraw layout OK")

-- PPM niepusty
do
	local img = mapdraw.new_image(4, 2, { 10, 20, 30, 255 })
	local ppm = mapdraw.encode_ppm(img)
	assert(ppm:sub(1, 2) == "P6")
	assert(#ppm > 20)
end
print("mapdraw ppm OK")

print("mapdraw_test OK")
