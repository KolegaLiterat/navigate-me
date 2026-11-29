local config = require("game.data.config")
local fog = require("game.logic.fog")
local ship_logic = require("game.logic.ship")
local level = require("game.logic.level")
local map = require("game.data.map")

local rects = { { x1 = 200, x2 = 350, y1 = 60, y2 = 200 } }

-- in_fog
assert(fog.in_fog(250, 130, rects), "inside fog")
assert(not fog.in_fog(50, 130, rects), "left of fog (start)")
assert(not fog.in_fog(400, 128, rects), "port side not in fog")
print("in_fog OK")

-- circle_in_fog / validate_variants
do
	local variants = {
		{
			{ x = 270, y = 130, r = 11 },
			{ x = 300, y = 100, r = 11 },
		},
	}
	local ok = fog.validate_variants(variants, rects)
	assert(ok, "valid variants under fog")
	local bad = { { { x = 50, y = 130, r = 11 } } }
	assert(not fog.validate_variants(bad, rects), "variant outside fog fails")
end
print("validate_variants OK")

-- choose_variants deterministic
do
	local variants = {
		{
			{ x = 1, y = 1, r = 5 },
			{ x = 2, y = 2, r = 5 },
			{ x = 3, y = 3, r = 5 },
		},
	}
	local a = fog.choose_variants(variants, 7)
	local b = fog.choose_variants(variants, 7)
	assert(a[1].x == b[1].x and a[1].y == b[1].y, "same seed → same pick")
	local seen = {}
	for s = 1, 9 do
		local c = fog.choose_variants(variants, s)
		seen[c[1].x] = true
	end
	assert(seen[1] and seen[2] and seen[3], "seeds cover all variants")
end
print("choose_variants OK")

-- all_combos
do
	local rocks = { { { x = 1 }, { x = 2 } } }
	local whirls = { { { x = 10 }, { x = 20 } } }
	local combos = fog.all_combos(rocks, whirls)
	assert(#combos == 4, "2×2 combos")
	local r, w = fog.apply_combo(rocks, whirls, { 2, 1 })
	assert(r[1].x == 2 and w[1].x == 10)
end
print("combos OK")

-- reveal trail
do
	local st = fog.new_state(rects)
	fog.add_reveal(st, 250, 130, 40)
	assert(fog.reveal_amount(250, 130, { trail = st.trail, fog_rects = rects }) > 0.9)
	assert(fog.reveal_amount(250 + 50, 130, { trail = st.trail, fog_rects = rects }) < 0.05)
	assert(not fog.is_covered(250, 130, rects, { trail = st.trail, fog_rects = rects }))
	assert(fog.is_covered(320, 130, rects, { trail = st.trail, fog_rects = rects }))
end
print("reveal OK")

-- Reveal before dziobem
do
	local cx, cy = fog.reveal_center(100, 130, 28, 0)
	assert(cx > 100 + 10, "ahead shifts forward, got " .. tostring(cx))
	assert(math.abs(cy - 130) < 1e-6)
	local cx2, cy2 = fog.reveal_center(100, 130, 0, 20)
	assert(math.abs(cx2 - 100) < 1e-6)
	assert(cy2 > 130 + 10, "ahead follows vy")
end
print("reveal ahead OK")

-- Wygasanie punktu trail w czasie
do
	local st = fog.new_state(rects)
	fog.add_reveal(st, 250, 130, 40)
	local r0 = fog.point_radius(st.trail[1], 1)
	assert(r0 > 35)
	fog.update_trail(st, (config.FOG_TRAIL_LIFE or 1.5) * 0.5)
	local r1 = fog.point_radius(st.trail[1], 1)
	assert(r1 < r0 * 0.6 and r1 > 5, "radius shrinks mid-life")
	fog.update_trail(st, (config.FOG_TRAIL_LIFE or 1.5))
	assert(#st.trail == 0, "point dies after life")
end
print("trail life OK")

-- Object partly in reveal: collision point on the shore circle is visible
do
	local st = fog.new_state(rects)
	fog.add_reveal(st, 250, 130, 40)
	-- Point near center — visible; far — not.
	assert(level.obstacle_visible({
		fog = st,
		def = { fog = rects },
	}, 250, 130), "center revealed")
	assert(not level.obstacle_visible({
		fog = st,
		def = { fog = rects },
	}, 320, 130), "far covered")
	-- Reveal edge (~ r*0.5): still above the covered threshold.
	assert(level.obstacle_visible({
		fog = st,
		def = { fog = rects },
	}, 250 + 20, 130), "partial reveal counts at collision point")
end
print("partial reveal visibility OK")

-- predict stops at covered fog edge (no red hit)
do
	local emitters = level.emitters_from_phase(0)
	local ship = ship_logic.new(180, 130, 28, {})
	local trail = {}
	local points = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = 2.0,
		spacing = 8,
		dt = 1 / 30,
		def = { rocks = { { x = 280, y = 130, r = 12 } } },
		fog_stop_fn = function(x, y)
			return fog.is_covered(x, y, rects, { trail = trail, fog_rects = rects })
		end,
		hit_fn = function(x, y)
			if fog.is_covered(x, y, rects, { trail = trail, fog_rects = rects }) then
				return false
			end
			local dx, dy = x - 280, y - 130
			return dx * dx + dy * dy <= (12 + config.SHIP_RADIUS) ^ 2
		end,
		core_fn = function()
			return false
		end,
	})
	assert(#points >= 1, "some path dots")
	local last = points[#points]
	assert(not last.hit, "fog edge must not be red hit")
	assert(last.x < 270, "stops before hidden rock, got x=" .. tostring(last.x))
end
print("predict fog stop OK")

-- level apply_fog_variants
do
	local def = {
		id = 99,
		goal = 1,
		speed = 28,
		starts = { 130 },
		walls = {},
		rocks = {},
		fog = rects,
		fog_rocks = {
			{
				{ x = 270, y = 130, r = 11 },
				{ x = 300, y = 100, r = 11 },
			},
		},
	}
	local state = level.new(def, map, { variant_seed = 0 })
	assert(state.fog, "fog state created")
	local n_rocks = #(state.def.rocks or {})
	assert(n_rocks >= 1, "fog rock applied on first spawn")
	for i = 1, #state.def.rocks do
		local r = state.def.rocks[i]
		if r.fog_variant then
			assert(fog.circle_in_fog(r.x, r.y, r.r, rects), "spawned fog rock in fog")
		end
	end
end
print("level fog variants OK")

print("fog_test OK")
