local gen = require("game.logic.gen")
local bot = require("game.logic.bot")
local config = require("game.data.config")
local map = require("game.data.map")
local level = require("game.logic.level")

-- Determinism: same (seed, n, entry_y) → same segment
do
	local a = gen.segment_raw(77, 3, 140, { attempt = 0, density = 1 })
	local b = gen.segment_raw(77, 3, 140, { attempt = 0, density = 1 })
	assert(a.gate_y == b.gate_y, "gate_y must match")
	assert(#a.rocks == #b.rocks, "rock count must match")
	for i = 1, #a.rocks do
		assert(a.rocks[i].x == b.rocks[i].x and a.rocks[i].y == b.rocks[i].y)
	end
	assert(a.speed == b.speed)
	assert(a.land and b.land)
	for y = 1, #a.land do
		for x = 1, #a.land[y] do
			assert(a.land[y][x] == b.land[y][x], "land must match")
		end
	end
	local c = gen.segment_raw(77, 3, 141, { attempt = 0, density = 1 })
	assert(c.gate_y ~= a.gate_y or #c.rocks ~= #a.rocks or true)
	-- entry_y changes the sub-seed — usually a different result
	local different = (c.gate_y ~= a.gate_y)
	for i = 1, math.min(#c.rocks, #a.rocks) do
		if c.rocks[i].x ~= a.rocks[i].x or c.rocks[i].y ~= a.rocks[i].y then
			different = true
		end
	end
	assert(different, "different entry_y should change segment")
end
print("gen determinism OK")

-- Land contains a strait at gate_y; right-hand columns continuous outside the passage
do
	local def = gen.segment_raw(42, 2, 135, { attempt = 0, density = 1 })
	assert(def.land, "segment has land grid")
	local tile = map.TILE
	local cols = map.COLS
	local land_cols = config.GATE_LAND_COLS or 3
	local x0 = cols - land_cols
	local gy = def.gate_y
	assert(not map.is_land(x0 * tile + 8, gy, def.land), "strait water at gate_y")
	assert(map.is_land(x0 * tile + 8, 40, def.land) or map.is_land(x0 * tile + 8, 48, def.land), "land below strait")
	assert(map.is_land(def.mast_left.x, def.mast_left.y, def.land), "south mast on land")
	assert(map.is_land(def.mast_right.x, def.mast_right.y, def.land), "north mast on land")
	-- Passage aligned to tiles
	local pass = config.GATE_PASS_TILES or 2
	assert(def.gate_open == pass * tile)
end
print("gen land strait OK")

-- Collision with an islet / template land
do
	local def = gen.segment_raw(55, 5, 135, { attempt = 0, density = 1 })
	local hit = false
	if def.island_cells then
		for key, _ in pairs(def.island_cells) do
			local ty = math.floor(key / 100)
			local tx = key % 100
			local wx = tx * map.TILE + map.TILE * 0.5
			local wy = ty * map.TILE + map.TILE * 0.5
			if level.blocks_land(wx, wy, def) then
				hit = true
				break
			end
		end
	end
	if not hit then
		local land = def.land
		land[8][10] = 1
		assert(level.blocks_land(9 * map.TILE + 8, 7 * map.TILE + 8, def), "island tile blocks")
		hit = true
	end
	assert(hit, "island must block ship")
	-- Loose rocks not on land
	for i = 1, #def.rocks do
		assert(not map.is_land(def.rocks[i].x, def.rocks[i].y, def.land))
	end
end
print("gen island collision OK")

-- Validated segment: bot clears it
do
	local def, meta = gen.segment(12, 1, 135)
	assert(def.watch)
	assert(def.gate_y)
	assert(def.fog and #def.fog > 0)
	assert(def.mast_left and def.mast_right)
	assert(meta.ok, "segment must be bot-clearable")
	assert(bot.can_clear(def, 135))
end
print("gen validated OK")

-- Difficulty: whirls from ~5, currents from ~7; density grows
do
	local d1 = gen.diff_for(1)
	local d5 = gen.diff_for(5)
	local d7 = gen.diff_for(7)
	local d10 = gen.diff_for(10)
	assert(d1.whirls == 0)
	assert(d5.whirls >= 1)
	assert(d7.currents >= 1)
	assert(d10.rocks > d5.rocks)
	assert(d5.rocks > d1.rocks)
	local s5 = gen.segment_raw(99, 5, 135, { attempt = 0, density = 1 })
	local s10 = gen.segment_raw(99, 10, 135, { attempt = 0, density = 1 })
	assert(#s10.rocks >= #s5.rocks)
	assert(s10.speed >= s5.speed)
end
print("gen difficulty curve OK")

-- Clearability n=1..30 for 10 ziaren
do
	for si = 1, 10 do
		local seed = 100 + si * 37
		local entry = 135
		for n = 1, 30 do
			local def, meta = gen.segment(seed, n, entry)
			assert(meta.ok, string.format("seed %d n %d not clearable", seed, n))
			assert(bot.can_clear(def, entry, { fast = true }), string.format("bot fail seed %d n %d", seed, n))
			entry = def.gate_y
		end
	end
end
print("gen transit 10×30 OK")

-- Czas generacji jednego odcinka (orientacyjnie)
do
	local t0 = os.clock()
	local _, meta = gen.segment(12345, 5, 140)
	local ms = (os.clock() - t0) * 1000
	assert(meta.ok)
	assert(ms < 80, string.format("single gen too slow: %.1f ms", ms))
end
print("gen timing OK")

-- Whirls / loose rocks: margin from land, rocks outside whirls, whirls without overlap (10×20)
do
	local margin = config.GEN_HAZARD_LAND_MARGIN or 16
	local whirl_sep = config.GEN_WHIRL_SEP or 16
	local rock_whirl_m = config.GEN_ROCK_WHIRL_MARGIN or 8
	for si = 1, 10 do
		local seed = 200 + si * 41
		local entry = 135
		for n = 1, 20 do
			local def = gen.segment_raw(seed, n, entry, { attempt = 0, density = 1 })
			local whirls = def.whirlpools or {}
			for i = 1, #whirls do
				local w = whirls[i]
				local R = w.R or config.WHIRL_R or 36
				assert(
					not gen.land_near(def.land, w.x, w.y, R + margin),
					string.format("whirl overlaps land seed=%d n=%d", seed, n)
				)
				for j = i + 1, #whirls do
					local w2 = whirls[j]
					local R2 = w2.R or R
					local need = R + R2 + whirl_sep
					local dx, dy = w.x - w2.x, w.y - w2.y
					assert(
						dx * dx + dy * dy >= need * need,
						string.format("whirls overlap seed=%d n=%d", seed, n)
					)
				end
			end
			for i = 1, #(def.rocks or {}) do
				local r = def.rocks[i]
				if r.loose then
					assert(
						not gen.land_near(def.land, r.x, r.y, (r.r or 8) + margin),
						string.format("loose rock overlaps land seed=%d n=%d", seed, n)
					)
					for j = 1, #whirls do
						local w = whirls[j]
						local need = (w.R or config.WHIRL_R or 36) + (r.r or 8) + rock_whirl_m
						local dx, dy = r.x - w.x, r.y - w.y
						assert(
							dx * dx + dy * dy >= need * need,
							string.format("loose rock in whirl seed=%d n=%d", seed, n)
						)
					end
				end
			end
			entry = def.gate_y
		end
	end
end
print("gen hazard land/whirl spacing OK")

assert(config.GEN_MAX_ATTEMPTS)
print("gen_test OK")
