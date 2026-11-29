-- Watch-segment templates as character grids.
-- First grid line = top of map (high ty); last = bottom.
--
-- Legenda:
--   .  water
--   #  land
--   H  budynek (dom)
--   B  budynek (hala)
--   =  road / path
--   T  drzewo
--   P  pier (land + deco)
--   R  rock (collision; no land)
--   g  greenery clump (1 land tile; no water collision outside this tile)

local M = {}

M.LEGEND = {
	["."] = "water",
	["#"] = "land",
	["H"] = "house",
	["B"] = "hall",
	["="] = "road",
	["T"] = "tree",
	["P"] = "pier",
	["R"] = "rock",
	["g"] = "green",
}

-- ~10 wysepek (2×2 … 5×4), part z buildings
M.RAW = {
	{
		id = "isle_dot",
		kind = "island",
		min_n = 1,
		weight = 3,
		grid = {
			"##",
			"##",
		},
	},
	{
		id = "isle_patch",
		kind = "island",
		min_n = 1,
		weight = 3,
		grid = {
			".##.",
			"####",
			".##.",
		},
	},
	{
		id = "isle_trees",
		kind = "island",
		min_n = 1,
		weight = 2,
		grid = {
			".###.",
			"#T#T#",
			".###.",
		},
	},
	{
		id = "isle_hut",
		kind = "island",
		min_n = 1,
		weight = 2,
		grid = {
			".###.",
			"#H##.",
			".###.",
		},
	},
	{
		id = "isle_lane",
		kind = "island",
		min_n = 2,
		weight = 2,
		grid = {
			".####.",
			"#H==B#",
			".#T##.",
		},
	},
	{
		id = "isle_pier",
		kind = "island",
		min_n = 2,
		weight = 2,
		-- Road only on land, ends at buildings (no pier tiles on water).
		grid = {
			".####.",
			"#H==B#",
			".#T##.",
		},
	},
	{
		id = "isle_hall",
		kind = "island",
		min_n = 3,
		weight = 2,
		grid = {
			".#####.",
			"#TB==H#",
			".#####.",
		},
	},
	{
		id = "isle_wide",
		kind = "island",
		min_n = 3,
		weight = 2,
		grid = {
			"..###..",
			".#####.",
			"##H==B#",
			".#T###.",
		},
	},
	{
		id = "isle_village",
		kind = "island",
		min_n = 5,
		weight = 1,
		-- 2×4 plaza between H and B (closed — no ends in grass).
		grid = {
			".######.",
			"#H====B#",
			"##====##",
			"#T####T#",
			".######.",
		},
	},
	{
		id = "isle_grove",
		kind = "island",
		min_n = 1,
		weight = 2,
		grid = {
			".##.",
			"#TT#",
			".##.",
		},
	},

	-- Upper capes (stuck to shore y=ROWS-2); vertical flip → lower
	{
		id = "cape_t_spur",
		kind = "cape_top",
		min_n = 1,
		weight = 3,
		grid = {
			"###",
			".#.",
		},
	},
	{
		id = "cape_t_hut",
		kind = "cape_top",
		min_n = 2,
		weight = 2,
		grid = {
			"####",
			"#H##",
			".##.",
		},
	},
	{
		id = "cape_t_pier",
		kind = "cape_top",
		min_n = 3,
		weight = 2,
		-- Path H–B within the land range (no exit / pier on water).
		grid = {
			"######",
			"#H==B#",
			".####.",
		},
	},
	{
		id = "cape_t_wide",
		kind = "cape_top",
		min_n = 1,
		weight = 2,
		grid = {
			"####",
			"####",
			".##.",
		},
	},
	{
		id = "cape_t_trees",
		kind = "cape_top",
		min_n = 2,
		weight = 2,
		grid = {
			"####",
			"#TT#",
			".##.",
		},
	},
	{
		id = "cape_t_step",
		kind = "cape_top",
		min_n = 4,
		weight = 1,
		grid = {
			"#####",
			"####.",
			".##..",
			".#...",
		},
	},

	-- Rock groups
	{
		id = "rocks_solo",
		kind = "rocks",
		min_n = 1,
		weight = 3,
		grid = {
			"R",
		},
	},
	{
		id = "rocks_green",
		kind = "rocks",
		min_n = 1,
		weight = 2,
		grid = {
			"gR",
			".g",
		},
	},
	{
		id = "rocks_pair",
		kind = "rocks",
		min_n = 2,
		weight = 2,
		grid = {
			"R.R",
			".R.",
		},
	},
	{
		id = "rocks_shoal",
		kind = "rocks",
		min_n = 3,
		weight = 2,
		grid = {
			".R.",
			"RgR",
			".R.",
		},
	},
}

return M
