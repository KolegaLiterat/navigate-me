-- Shore, land and deco tile choice from the land mask. No Defold API.
-- Rules as tools/build_topdown_map.py: water tiles with a shore rim, grass, optional trees.

local M = {}

local COLS = 30
local ROWS = 17

local function T(c, r)
	return r * 18 + c
end

M.COLS = COLS
M.ROWS = ROWS
M.GRASS = T(0, 0)
M.GRASS2 = T(1, 0)
M.GRASS3 = T(2, 0)
M.WATER = T(1, 2)
M.SH_NW = T(0, 1)
M.SH_N = T(1, 1)
M.SH_NE = T(2, 1)
M.SH_W = T(0, 2)
M.SH_E = T(2, 2)
M.SH_SW = T(0, 3)
M.SH_S = T(1, 3)
M.SH_SE = T(2, 3)
M.REV_NW = T(0, 5)
M.REV_NE = T(1, 5)
M.REV_SE = T(2, 5)
M.REV_SW = T(3, 5)
M.TREE1 = T(4, 5)
M.TREE2 = T(4, 6)
-- Roads: solo / horizontal / vertical / 3×3 plaza
M.ROAD_SOLO = T(0, 6)
M.ROAD_H_L = T(1, 6)
M.ROAD_H = T(2, 6) -- horizontal center (alias)
M.ROAD_H_MID = T(2, 6)
M.ROAD_H_R = T(3, 6)
M.ROAD_V_TOP = T(0, 7)
M.ROAD_V_MID = T(0, 8)
M.ROAD_V_BOT = T(0, 9)
M.ROAD_PLAZA_NW = T(1, 7)
M.ROAD_PLAZA_N = T(2, 7)
M.ROAD_PLAZA_NE = T(3, 7)
M.ROAD_PLAZA_W = T(1, 8)
M.ROAD_PLAZA_C = T(2, 8)
M.ROAD_PLAZA_E = T(3, 8)
M.ROAD_PLAZA_SW = T(1, 9)
M.ROAD_PLAZA_S = T(2, 9)
M.ROAD_PLAZA_SE = T(3, 9)
M.HOUSE = T(8, 0)
M.HALL = T(9, 0)

--- Road tile from 4 neighbors (N/E/S/W = true when that neighbor is also road).
--- N = higher ty (top of the screen). No T/L tiles in the set, so corners and the plaza use (1,7)..(3,9).
function M.road_tile(n, e, s, w)
	n, e, s, w = not not n, not not e, not not s, not not w
	if not (n or e or s or w) then
		return M.ROAD_SOLO
	end
	-- Horizontal stretch only.
	if not n and not s then
		if e and w then
			return M.ROAD_H_MID
		end
		if e then
			return M.ROAD_H_L
		end
		return M.ROAD_H_R
	end
	-- Vertical stretch only.
	if not e and not w then
		if n and s then
			return M.ROAD_V_MID
		end
		if s then
			return M.ROAD_V_TOP -- no N → top end
		end
		return M.ROAD_V_BOT -- no S → bottom end
	end
	-- Plaza / corners (neighborhood on both axes).
	if n and e and s and w then
		return M.ROAD_PLAZA_C
	end
	if e and w and s and not n then
		return M.ROAD_PLAZA_N
	end
	if e and w and n and not s then
		return M.ROAD_PLAZA_S
	end
	if n and s and e and not w then
		return M.ROAD_PLAZA_W
	end
	if n and s and w and not e then
		return M.ROAD_PLAZA_E
	end
	if e and s and not n and not w then
		return M.ROAD_PLAZA_NW
	end
	if w and s and not n and not e then
		return M.ROAD_PLAZA_NE
	end
	if e and n and not s and not w then
		return M.ROAD_PLAZA_SW
	end
	if w and n and not s and not e then
		return M.ROAD_PLAZA_SE
	end
	return M.ROAD_SOLO
end

local function in_bounds(x, y)
	return x >= 0 and y >= 0 and x < COLS and y < ROWS
end

--- land[ty+1][tx+1] == 1 means land (ty is a row from the bottom of the world, as in map.lua).
function M.is_land_at(land, x, y)
	if not in_bounds(x, y) then
		return false
	end
	return land[y + 1][x + 1] == 1
end

-- Cache shore_tile per grid (collisions ask for the same tile thousands of times).
-- The grid changes only via gen3 set_land, which calls M.invalidate(land).
local shore_cache = setmetatable({}, { __mode = "k" })

function M.invalidate(land)
	shore_cache[land] = nil
end

local shore_tile_raw

function M.shore_tile(land, x, y)
	local c = shore_cache[land]
	if not c then
		c = {}
		shore_cache[land] = c
	end
	local k = y * 64 + x
	local t = c[k]
	if t == nil then
		t = shore_tile_raw(land, x, y)
		c[k] = t
	end
	return t
end

shore_tile_raw = function(land, x, y)
	local n = M.is_land_at(land, x, y + 1)
	local s = M.is_land_at(land, x, y - 1)
	local e = M.is_land_at(land, x + 1, y)
	local w = M.is_land_at(land, x - 1, y)

	if (n and s) or (e and w) then
		return M.WATER
	end

	if n and w then
		return M.SH_NW
	end
	if n and e then
		return M.SH_NE
	end
	if s and w then
		return M.SH_SW
	end
	if s and e then
		return M.SH_SE
	end
	if n then
		return M.SH_N
	end
	if s then
		return M.SH_S
	end
	if w then
		return M.SH_W
	end
	if e then
		return M.SH_E
	end

	local nw = M.is_land_at(land, x - 1, y + 1)
	local ne = M.is_land_at(land, x + 1, y + 1)
	local sw = M.is_land_at(land, x - 1, y - 1)
	local se = M.is_land_at(land, x + 1, y - 1)
	local diags = {
		{ nw, M.REV_NW },
		{ ne, M.REV_NE },
		{ se, M.REV_SE },
		{ sw, M.REV_SW },
	}
	local hits = {}
	for i = 1, #diags do
		if diags[i][1] then
			hits[#hits + 1] = diags[i][2]
		end
	end
	if #hits == 1 then
		return hits[1]
	end
	return M.WATER
end

function M.grass_variant(x, y)
	if (x + y) % 7 == 0 then
		return M.GRASS2
	end
	if (x * 3 + y * 5) % 11 == 0 then
		return M.GRASS3
	end
	return M.GRASS
end


local function empty_grid()
	local g = {}
	for y = 1, ROWS do
		g[y] = {}
		-- false = no tile; number = tilesource index (0 = first tile / grass).
		for x = 1, COLS do
			g[y][x] = false
		end
	end
	return g
end

--- Defold tilemap.set_tile: 0 = empty, 1 = the first tilesource tile (the .tilemap file is 0-based).
function M.to_set_tile(index_or_false)
	if index_or_false == false or index_or_false == nil then
		return 0
	end
	return index_or_false + 1
end

local function apply_deco_char(land_tiles, deco, x, y, ch)
	if ch == "H" then
		deco[y + 1][x + 1] = M.HOUSE
		land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
	elseif ch == "B" then
		deco[y + 1][x + 1] = M.HALL
		land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
	elseif ch == "T" then
		deco[y + 1][x + 1] = ((x + y) % 2 == 0) and M.TREE1 or M.TREE2
		land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
	elseif ch == "P" then
		-- P without tiles (4,7)/(4,9) on water — only grass on land.
		land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
	elseif ch == "=" then
		-- Road on the deco layer; grass underneath (transparent corners).
		land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
	elseif ch == "g" or ch == "#" then
		-- grass already set
	end
end

local function is_road_at(chars, x, y)
	return chars[y * 100 + x] == "="
end

--- Hash 0..1 from the tile position (stable for a run).
function M.tile_hash01(tx, ty)
	local h = (tx * 73856093 + ty * 19349663 + 83492791) % 100000
	if h < 0 then
		h = -h
	end
	return h / 100000
end

--- Place road tiles on the deco layer (grass stays on the land layer).
local function apply_roads(land_tiles, deco, chars)
	for key, ch in pairs(chars) do
		if ch == "=" then
			local ty = math.floor(key / 100)
			local tx = key % 100
			local n = is_road_at(chars, tx, ty + 1)
			local s = is_road_at(chars, tx, ty - 1)
			local e = is_road_at(chars, tx + 1, ty)
			local w = is_road_at(chars, tx - 1, ty)
			land_tiles[ty + 1][tx + 1] = M.grass_variant(tx, ty)
			deco[ty + 1][tx + 1] = M.road_tile(n, e, s, w)
		end
	end
end

--- Emission layer: the same tile index as the building; some windows are off (hash).
local function apply_lights(deco, lights, chars, off_chance)
	off_chance = off_chance or 0.4
	for key, ch in pairs(chars) do
		if ch == "H" or ch == "B" then
			local ty = math.floor(key / 100)
			local tx = key % 100
			if M.tile_hash01(tx, ty) >= off_chance then
				local tile = deco[ty + 1][tx + 1]
				if tile == M.HOUSE or tile == M.HALL then
					lights[ty + 1][tx + 1] = tile
				end
			end
		end
	end
end

--- Builds tile-index grids (false = empty, 0+ = tilesource index).
--- Returns water, land_tiles, deco, lights.
--- opts.mode = "watch" | "port"
--- opts.deco_chars = { [ty*100+tx] = char } from the templates
--- opts.rng / tree_count — extra trees on the shore (watch)
--- opts.light_off_chance — share of buildings with no emission
function M.build_layers(land, opts)
	opts = opts or {}
	local mode = opts.mode or "watch"
	local water = empty_grid()
	local land_tiles = empty_grid()
	local deco = empty_grid()
	local lights = empty_grid()
	local off_chance = opts.light_off_chance

	for y = 0, ROWS - 1 do
		for x = 0, COLS - 1 do
			if M.is_land_at(land, x, y) then
				land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
			else
				water[y + 1][x + 1] = M.shore_tile(land, x, y)
			end
		end
	end

	if mode == "port" then
		-- Port: roads on deco with grass underneath (no pier tiles on water).
		if M.is_land_at(land, 27, 4) then
			land_tiles[5][28] = M.grass_variant(27, 4)
			deco[5][28] = M.ROAD_H
		end
		if M.is_land_at(land, 27, 3) then
			land_tiles[4][28] = M.grass_variant(27, 3)
			deco[4][28] = M.ROAD_H
		end
		local placements = {
			{ 29, 2, M.TREE2 },
			{ 27, 2, M.HOUSE },
			{ 29, 12, M.TREE1 },
			{ 28, 13, M.HALL },
			{ 27, 14, M.TREE2 },
			{ 1, 0, M.TREE1 },
			{ 4, 1, M.TREE2 },
			{ 25, 16, M.TREE1 },
			{ 28, 15, M.TREE2 },
		}
		local port_chars = {}
		for i = 1, #placements do
			local x, y, tile = placements[i][1], placements[i][2], placements[i][3]
			if M.is_land_at(land, x, y) then
				deco[y + 1][x + 1] = tile
				land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
				if tile == M.HOUSE then
					port_chars[y * 100 + x] = "H"
				elseif tile == M.HALL then
					port_chars[y * 100 + x] = "B"
				end
			end
		end
		apply_lights(deco, lights, port_chars, off_chance)
	else
		local chars = opts.deco_chars or {}
		for key, ch in pairs(chars) do
			local ty = math.floor(key / 100)
			local tx = key % 100
			if M.is_land_at(land, tx, ty) then
				apply_deco_char(land_tiles, deco, tx, ty, ch)
			end
		end
		apply_roads(land_tiles, deco, chars)
		apply_lights(deco, lights, chars, off_chance)
		-- Dodatkowe drzewa on shore (not on wysepkach ze templates).
		local rng = opts.rng
		local n_trees = opts.tree_count or 2
		if rng then
			local placed = 0
			for _ = 1, n_trees * 10 do
				if placed >= n_trees then
					break
				end
				local x = rng:int(1, COLS - 2)
				local y = rng:int(0, 1)
				if rng:next() < 0.5 then
					y = ROWS - 1 - rng:int(0, 1)
				end
				if M.is_land_at(land, x, y) and not deco[y + 1][x + 1] and not chars[y * 100 + x] then
					deco[y + 1][x + 1] = (rng:next() < 0.5) and M.TREE1 or M.TREE2
					land_tiles[y + 1][x + 1] = M.grass_variant(x, y)
					placed = placed + 1
				end
			end
		end
	end

	return water, land_tiles, deco, lights
end

return M
