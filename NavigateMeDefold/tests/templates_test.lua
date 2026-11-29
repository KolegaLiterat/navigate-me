local templates = require("game.logic.templates")
local gen = require("game.logic.gen")
local map = require("game.data.map")
local config = require("game.data.config")
local level = require("game.logic.level")

-- Parser: wymiary, legenda
do
	local p = templates.parse_grid({ "##", "#H" })
	assert(p.w == 2 and p.h == 2)
	assert(p.cells[1][1] == "#")
	assert(p.cells[2][2] == "H")
	local ok, err = pcall(templates.parse_grid, { "#X" })
	assert(not ok, "bad legend must fail")
end
print("templates parse OK")

-- Odbicia
do
	local p = templates.parse_grid({ "H#", ".#" })
	local fh = templates.flip_h(p)
	assert(fh.cells[1][1] == "#" and fh.cells[1][2] == "H")
	local fv = templates.flip_v(p)
	assert(fv.cells[1][1] == "." and fv.cells[2][1] == "H")
end
print("templates flip OK")

-- Zestaw: ~20 raw, expanded z odbiciami
do
	assert(templates.RAW_COUNT >= 18, "need ~20 raw templates")
	local all = templates.all()
	assert(#all > templates.RAW_COUNT, "flips expand list")
	local kinds = { island = 0, cape_top = 0, cape_bottom = 0, rocks = 0 }
	for i = 1, #all do
		kinds[all[i].kind] = (kinds[all[i].kind] or 0) + 1
	end
	assert(kinds.island >= 10)
	assert(kinds.cape_top >= 4)
	assert(kinds.cape_bottom >= 4)
	assert(kinds.rocks >= 4)
end
print("templates set OK")

-- Generator: templates without overlap; whirls/rocks outside land
do
	local def = gen.segment_raw(1601, 5, 135, { attempt = 0, density = 1 })
	assert(def.templates_placed)
	-- Bbox templates not overlap
	for i = 1, #def.templates_placed do
		local a = def.templates_placed[i]
		for j = i + 1, #def.templates_placed do
			local b = def.templates_placed[j]
			local ax1, ay1 = a.ox, a.oy
			local ax2, ay2 = a.ox + a.w - 1, a.oy + a.h - 1
			local bx1, by1 = b.ox, b.oy
			local bx2, by2 = b.ox + b.w - 1, b.oy + b.h - 1
			local overlap = not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1)
			assert(not overlap, "templates must not overlap bbox")
		end
	end
	for i = 1, #def.rocks do
		local r = def.rocks[i]
		assert(not map.is_land(r.x, r.y, def.land), "rock on land")
	end
	local margin = config.GEN_HAZARD_LAND_MARGIN or 16
	for i = 1, #(def.whirlpools or {}) do
		local w = def.whirlpools[i]
		local R = w.R or config.WHIRL_R or 36
		assert(not map.is_land(w.x, w.y, def.land), "whirl on land")
		assert(not gen.land_near(def.land, w.x, w.y, R + margin), "whirl radius overlaps land")
	end
	for i = 1, #def.rocks do
		local r = def.rocks[i]
		if r.loose then
			assert(not gen.land_near(def.land, r.x, r.y, (r.r or 8) + margin), "loose rock too close to land")
		end
	end
end
print("templates gen placement OK")

-- Collision with a building = land
do
	local def = gen.segment_raw(1602, 5, 140, { attempt = 0, density = 1 })
	if #def.buildings > 0 then
		local b = def.buildings[1]
		assert(level.blocks_land(b.x, b.y, def), "building tile is land")
	end
end
print("templates building land OK")

-- Roads: tips at H/B; no road cell touches water; no pier tiles on water
do
	local raw = require("game.data.templates").RAW
	local dirs = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }
	for ti = 1, #raw do
		local t = raw[ti]
		local grid = t.grid
		local h, w = #grid, #grid[1]
		local function cell(r, c)
			if r < 1 or c < 1 or r > h or c > w then
				return "."
			end
			return grid[r]:sub(c, c)
		end
		local function is_land_ch(ch)
			return ch == "#" or ch == "H" or ch == "B" or ch == "=" or ch == "T" or ch == "P" or ch == "g"
		end
		local function is_bld(ch)
			return ch == "H" or ch == "B"
		end
		local function is_road(ch)
			return ch == "="
		end
		for r = 1, h do
			for c = 1, w do
				local ch = cell(r, c)
				if is_road(ch) then
					for di = 1, #dirs do
						local nr, nc = r + dirs[di][2], c + dirs[di][1]
						local nch = cell(nr, nc)
						-- Poza the grid or '.' = water w szablonie (z marginesem water w gen).
						if not is_land_ch(nch) then
							error(string.format("%s: road at %d,%d touches water/edge", t.id, r, c))
						end
					end
					local n_road = 0
					for di = 1, #dirs do
						if is_road(cell(r + dirs[di][2], c + dirs[di][1])) then
							n_road = n_road + 1
						end
					end
					if n_road <= 1 then
						local ok_end = false
						for di = 1, #dirs do
							if is_bld(cell(r + dirs[di][2], c + dirs[di][1])) then
								ok_end = true
								break
							end
						end
						assert(ok_end, string.format("%s: road end at %d,%d not next to H/B", t.id, r, c))
					end
				end
			end
		end
	end
end
print("templates roads OK")

print("templates_test OK")
