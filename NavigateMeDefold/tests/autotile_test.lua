local autotile = require("game.logic.autotile")

local function blank(cols, rows)
	local land = {}
	for y = 1, rows do
		land[y] = {}
		for x = 1, cols do
			land[y][x] = 0
		end
	end
	return land
end

-- Inner corners (REV_*): water with one land neighbor on the diagonal
-- land[ty+1][tx+1]; water probed at (3,3)
do
	local land = blank(8, 8)
	-- NW land relative to water: (2,4)
	land[5][3] = 1
	assert(autotile.shore_tile(land, 3, 3) == autotile.REV_NW, "diag NW → REV_NW")

	land = blank(8, 8)
	land[5][5] = 1 -- NE (4,4)
	assert(autotile.shore_tile(land, 3, 3) == autotile.REV_NE, "diag NE → REV_NE")

	land = blank(8, 8)
	land[3][5] = 1 -- SE (4,2)
	assert(autotile.shore_tile(land, 3, 3) == autotile.REV_SE, "diag SE → REV_SE")

	land = blank(8, 8)
	land[3][3] = 1 -- SW (2,2)
	assert(autotile.shore_tile(land, 3, 3) == autotile.REV_SW, "diag SW → REV_SW")
end
print("autotile reverse corners OK")

-- Edges proste i corners outer shore rim
do
	local land = blank(8, 8)
	for x = 0, 7 do
		land[1][x + 1] = 1 -- y=0 shore
	end
	-- Water above the shore (y=1): neighbor S = land → SH_S
	assert(autotile.shore_tile(land, 3, 1) == autotile.SH_S, "south rim")

	land = blank(8, 8)
	for y = 0, 7 do
		land[y + 1][8] = 1 -- x=7 prawa edge
	end
	assert(autotile.shore_tile(land, 6, 3) == autotile.SH_E, "east rim")

	-- Water (3,3): N=(3,4) and W=(2,3) = land → SH_NW
	land = blank(8, 8)
	land[5][4] = 1 -- N
	land[4][3] = 1 -- W
	assert(autotile.shore_tile(land, 3, 3) == autotile.SH_NW, "corner NW")
end
print("autotile edge/corners OK")

-- build_layers: land → grass, water → shore/water
do
	local land = blank(autotile.COLS, autotile.ROWS)
	for x = 1, autotile.COLS do
		land[1][x] = 1
		land[2][x] = 1
		land[autotile.ROWS - 1][x] = 1
		land[autotile.ROWS][x] = 1
	end
	local water, land_t, deco = autotile.build_layers(land, { mode = "watch" })
	assert(land_t[1][1] ~= false, "shore grass")
	assert(water[1][1] == false, "no water on land cell")
	assert(water[5][5] ~= false, "open water has tile")
	assert(deco[5][5] == false)
	assert(autotile.to_set_tile(false) == 0)
	assert(autotile.to_set_tile(0) == 1, "grass index 0 → set_tile 1")
	assert(autotile.to_set_tile(autotile.WATER) == autotile.WATER + 1)
end
print("autotile build_layers OK")

-- Roads: masks 1×1, 1×3 horizontal, 3×1 vertical, 2×2, 3×3
do
	assert(autotile.road_tile(false, false, false, false) == autotile.ROAD_SOLO, "1x1 solo")

	-- 1×3 horizontal: L mid R
	assert(autotile.road_tile(false, true, false, false) == autotile.ROAD_H_L, "H left")
	assert(autotile.road_tile(false, true, false, true) == autotile.ROAD_H_MID, "H mid")
	assert(autotile.road_tile(false, false, false, true) == autotile.ROAD_H_R, "H right")

	-- 3×1 vertical: top mid bot (N = top of screen)
	assert(autotile.road_tile(false, false, true, false) == autotile.ROAD_V_TOP, "V top")
	assert(autotile.road_tile(true, false, true, false) == autotile.ROAD_V_MID, "V mid")
	assert(autotile.road_tile(true, false, false, false) == autotile.ROAD_V_BOT, "V bot")

	-- 2×2 plaza: corners
	assert(autotile.road_tile(false, true, true, false) == autotile.ROAD_PLAZA_NW, "2x2 NW")
	assert(autotile.road_tile(false, false, true, true) == autotile.ROAD_PLAZA_NE, "2x2 NE")
	assert(autotile.road_tile(true, true, false, false) == autotile.ROAD_PLAZA_SW, "2x2 SW")
	assert(autotile.road_tile(true, false, false, true) == autotile.ROAD_PLAZA_SE, "2x2 SE")

	-- 3×3: center, edges, corners
	assert(autotile.road_tile(true, true, true, true) == autotile.ROAD_PLAZA_C, "3x3 C")
	assert(autotile.road_tile(false, true, true, true) == autotile.ROAD_PLAZA_N, "3x3 N")
	assert(autotile.road_tile(true, true, false, true) == autotile.ROAD_PLAZA_S, "3x3 S")
	assert(autotile.road_tile(true, true, true, false) == autotile.ROAD_PLAZA_W, "3x3 W")
	assert(autotile.road_tile(true, false, true, true) == autotile.ROAD_PLAZA_E, "3x3 E")
end
print("autotile roads OK")

-- build_layers: 1×3 road on deco, grass underneath; no pier on water
do
	local land = blank(autotile.COLS, autotile.ROWS)
	for x = 10, 14 do
		for y = 8, 10 do
			land[y + 1][x + 1] = 1
		end
	end
	local chars = {
		[9 * 100 + 11] = "=",
		[9 * 100 + 12] = "=",
		[9 * 100 + 13] = "=",
		[9 * 100 + 10] = "H",
		[9 * 100 + 14] = "B",
	}
	local water, land_t, deco, lights = autotile.build_layers(land, {
		mode = "watch",
		deco_chars = chars,
		light_off_chance = 0,
	})
	assert(deco[10][12] == autotile.ROAD_H_L, "road left end on deco")
	assert(deco[10][13] == autotile.ROAD_H_MID, "road mid on deco")
	assert(deco[10][14] == autotile.ROAD_H_R, "road right end on deco")
	assert(land_t[10][12] == autotile.grass_variant(11, 9), "grass under road")
	assert(deco[10][11] == autotile.HOUSE)
	assert(lights[10][11] == autotile.HOUSE, "emissive under house")
	assert(deco[12][15] == false, "no pier tile on water")
	assert(water[12][15] ~= false, "water cell stays water")
end
print("autotile road/lights layers OK")

print("autotile_test OK")
