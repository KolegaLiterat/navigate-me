-- Parses and flips watch-segment templates. No Defold API.

local data = require("game.data.templates")

local M = {}

M.LEGEND = data.LEGEND

local function trim_grid(grid)
	local out = {}
	for i = 1, #grid do
		out[i] = grid[i]
	end
	return out
end

function M.parse_grid(grid)
	assert(type(grid) == "table" and #grid >= 1, "grid must be non-empty")
	local h = #grid
	local w = #grid[1]
	assert(w >= 1, "empty row")
	local cells = {} -- cells[row][col] = char; row 1 = top
	for r = 1, h do
		local line = grid[r]
		assert(#line == w, string.format("row %d width %d != %d", r, #line, w))
		cells[r] = {}
		for c = 1, w do
			local ch = line:sub(c, c)
			assert(M.LEGEND[ch], string.format("unknown legend '%s' at %d,%d", ch, c, r))
			cells[r][c] = ch
		end
	end
	return { w = w, h = h, cells = cells, grid = trim_grid(grid) }
end

function M.flip_h(parsed)
	local cells = {}
	local grid = {}
	for r = 1, parsed.h do
		cells[r] = {}
		local chars = {}
		for c = 1, parsed.w do
			local ch = parsed.cells[r][parsed.w - c + 1]
			cells[r][c] = ch
			chars[c] = ch
		end
		grid[r] = table.concat(chars)
	end
	return { w = parsed.w, h = parsed.h, cells = cells, grid = grid }
end

function M.flip_v(parsed)
	local cells = {}
	local grid = {}
	for r = 1, parsed.h do
		local src = parsed.h - r + 1
		cells[r] = {}
		local chars = {}
		for c = 1, parsed.w do
			local ch = parsed.cells[src][c]
			cells[r][c] = ch
			chars[c] = ch
		end
		grid[r] = table.concat(chars)
	end
	return { w = parsed.w, h = parsed.h, cells = cells, grid = grid }
end

local function clone_entry(raw, parsed, id, kind)
	return {
		id = id,
		kind = kind,
		min_n = raw.min_n or 1,
		weight = raw.weight or 1,
		w = parsed.w,
		h = parsed.h,
		cells = parsed.cells,
		grid = parsed.grid,
	}
end

--- Expanded list: cape_top also yields cape_bottom (flip_v), plus flip_h variants with a suffix.
function M.all()
	if M._cache then
		return M._cache
	end
	local list = {}
	for i = 1, #data.RAW do
		local raw = data.RAW[i]
		local parsed = M.parse_grid(raw.grid)
		list[#list + 1] = clone_entry(raw, parsed, raw.id, raw.kind)

		local fh = M.flip_h(parsed)
		list[#list + 1] = clone_entry(raw, fh, raw.id .. "_fh", raw.kind)

		if raw.kind == "cape_top" then
			local fv = M.flip_v(parsed)
			list[#list + 1] = clone_entry(raw, fv, raw.id .. "_fv", "cape_bottom")
			local fhv = M.flip_h(fv)
			list[#list + 1] = clone_entry(raw, fhv, raw.id .. "_fhv", "cape_bottom")
		end
	end
	M._cache = list
	return list
end

function M.by_kind(kind, n)
	n = n or 1
	local out = {}
	local all = M.all()
	for i = 1, #all do
		local t = all[i]
		if t.kind == kind and n >= (t.min_n or 1) then
			out[#out + 1] = t
		end
	end
	return out
end

function M.find(id)
	local all = M.all()
	for i = 1, #all do
		if all[i].id == id then
			return all[i]
		end
	end
	return nil
end

--- Whether a character is land (collision / mask).
function M.is_land_char(ch)
	return ch == "#" or ch == "H" or ch == "B" or ch == "=" or ch == "T" or ch == "P" or ch == "g"
end

function M.is_building_char(ch)
	return ch == "H" or ch == "B"
end

function M.is_rock_char(ch)
	return ch == "R"
end

--- Raw list (no flips), for the template sheet.
function M.raw_list()
	local out = {}
	for i = 1, #data.RAW do
		local raw = data.RAW[i]
		local parsed = M.parse_grid(raw.grid)
		out[#out + 1] = clone_entry(raw, parsed, raw.id, raw.kind)
	end
	return out
end

M.RAW_COUNT = #data.RAW

return M
