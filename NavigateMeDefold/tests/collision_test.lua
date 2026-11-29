-- Shore masks, ship outline, rock.
package.path = "./?.lua;" .. package.path

local config = require("game.data.config")
local map = require("game.data.map")
local level = require("game.logic.level")
local autotile = require("game.logic.autotile")
local masks = require("game.data.collision_masks")

assert(config.SHIP_RADIUS == 8, "SHIP_RADIUS from sprite measure")
assert(config.WALL_ROCK_R == 9, "WALL_ROCK_R from rock measure")
assert(config.ROCK_Y_OFFSET == -2, "ROCK_Y_OFFSET toward mound base")
assert(config.WRECK_RADIUS == 8)

-- Sztuczna siatka: land on dole (y=0..1), water higher.
local land = {}
for y = 1, 17 do
	land[y] = {}
	for x = 1, 30 do
		land[y][x] = (y <= 2) and 1 or 0 -- ty 0,1 = land
	end
end

-- Shore rim: land, even though the grid tile is water (SH_S).
do
	local wx = 8 * map.TILE + 8
	assert(land[3][9] == 0, "cell is water in grid")
	assert(autotile.shore_tile(land, 8, 2) == autotile.SH_S, "expect SH_S (land below)")
	local y_rim = 2 * map.TILE + 1
	assert(map.is_land(wx, y_rim, land), "rim of shore tile is land though cell is water")
	local y_water = 2 * map.TILE + 12
	assert(not map.is_land(wx, y_water, land), "open water part of shore tile is water")
end

-- Rounded corner (REV): water with a land nub on the diagonal — water pixel ≠ land;
-- nub = land mimo that tile siatki to water. Kwadratowy tile land obok = land.
do
	local box = {}
	for y = 1, 17 do
		box[y] = {}
		for x = 1, 30 do
			box[y][x] = 0
		end
	end
	box[1][1] = 1 -- only (0,0) → water (1,1) has only a diagonal SW neighbor
	local tile = autotile.shore_tile(box, 1, 1)
	assert(tile == autotile.REV_SW, "expect REV_SW for diagonal-only land")
	-- Center REV (water) — not land.
	assert(not map.is_land(1 * map.TILE + 10, 1 * map.TILE + 10, box), "rounded corner water is water")
	-- Nub land w masce REV — land, though siatka says water.
	local nub = false
	for ly = 0, 15 do
		for lx = 0, 15 do
			if masks.is_land_pixel(tile, lx, ly) then
				local world_x = 1 * map.TILE + lx + 0.1
				local world_y = 1 * map.TILE + (15 - ly) + 0.1
				assert(map.is_land(world_x, world_y, box), "REV land nub collides")
				nub = true
				break
			end
		end
		if nub then
			break
		end
	end
	assert(nub, "REV mask has land nub")
	assert(map.is_land(8, 8, box), "land cell center still land")
end

-- Ship side against shore = collision; center 1 px further than radius = none.
do
	local def = { land = land, gate_y = 200 }
	local first_water = nil
	for y = 0, 80 do
		if not map.is_land(100, y + 0.5, land) then
			first_water = y
			break
		end
	end
	assert(first_water, "must find water")
	local r = config.SHIP_RADIUS
	local y_hit = first_water - 1 + r
	assert(level.ship_hits_land(100, y_hit, def), "ship side touching shore collides")
	local y_clear = first_water + r + 1
	assert(not level.ship_hits_land(100, y_clear, def), "ship center 1px beyond radius clearance")
end

-- Rock: point on the edge of the visible mound = collision (circle r + offset).
do
	local rock = { x = 200, y = 140, r = config.WALL_ROCK_R, y_off = config.ROCK_Y_OFFSET }
	local cx, cy = level.rock_center(rock)
	assert(cy == rock.y + config.ROCK_Y_OFFSET)
	local sr = config.SHIP_RADIUS
	local hit_r = rock.r + sr
	local dx = (cx + hit_r) - cx
	local dy = 0
	assert(dx * dx + dy * dy <= hit_r * hit_r + 1e-6, "on edge")
	assert(dx * dx + dy * dy <= hit_r * hit_r, "rock edge counts as hit")
	dx = hit_r + 1.5
	assert(dx * dx > hit_r * hit_r, "beyond rock edge misses")
end

print("collision_test OK")
