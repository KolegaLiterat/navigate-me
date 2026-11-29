-- Draws a segment thumbnail into a pixel buffer. No Defold API.

local config = require("game.data.config")

local M = {}

-- Kolory RGBA 0–255 (zgodne z tintami mapy w main.script).
M.COLOR = {
	land = { 56, 97, 71, 255 },
	water = { 36, 56, 102, 255 },
	fog = { 148, 168, 199, 255 },
	current = { 115, 191, 242, 200 },
	rock = { 89, 97, 107, 255 },
	whirl = { 140, 217, 255, 230 },
	header = { 12, 14, 22, 255 },
	digit = { 255, 235, 140, 255 },
	banner_bg = { 8, 10, 18, 255 },
	banner_fg = { 230, 235, 245, 255 },
	trail = {
		{ 255, 217, 89, 255 },
		{ 115, 242, 255, 255 },
		{ 255, 115, 140, 255 },
	},
	-- Miejsca hits / holi (ostrzegawczy z palety, COL_NEWBEST ≈ #f29b80).
	hit = { 242, 155, 128, 255 },
}

local function copy_rgba(c)
	return { c[1], c[2], c[3], c[4] or 255 }
end

local function blend(dst, src)
	local a = (src[4] or 255) / 255
	if a >= 0.999 then
		dst[1], dst[2], dst[3], dst[4] = src[1], src[2], src[3], 255
		return
	end
	local ia = 1 - a
	dst[1] = math.floor(dst[1] * ia + src[1] * a + 0.5)
	dst[2] = math.floor(dst[2] * ia + src[2] * a + 0.5)
	dst[3] = math.floor(dst[3] * ia + src[3] * a + 0.5)
	dst[4] = 255
end

function M.new_image(w, h, fill)
	local px = {}
	local n = w * h
	local c = fill or { 0, 0, 0, 255 }
	for i = 1, n do
		px[i] = { c[1], c[2], c[3], c[4] or 255 }
	end
	return { w = w, h = h, pixels = px }
end

function M.get_pixel(img, x, y)
	if x < 0 or y < 0 or x >= img.w or y >= img.h then
		return nil
	end
	return img.pixels[y * img.w + x + 1]
end

function M.set_pixel(img, x, y, rgba)
	if x < 0 or y < 0 or x >= img.w or y >= img.h then
		return
	end
	local p = img.pixels[y * img.w + x + 1]
	p[1], p[2], p[3], p[4] = rgba[1], rgba[2], rgba[3], rgba[4] or 255
end

function M.blend_pixel(img, x, y, rgba)
	if x < 0 or y < 0 or x >= img.w or y >= img.h then
		return
	end
	blend(img.pixels[y * img.w + x + 1], rgba)
end

local function fill_rect(img, x0, y0, x1, y1, rgba)
	if x0 > x1 then
		x0, x1 = x1, x0
	end
	if y0 > y1 then
		y0, y1 = y1, y0
	end
	x0 = math.max(0, math.floor(x0))
	y0 = math.max(0, math.floor(y0))
	x1 = math.min(img.w - 1, math.floor(x1))
	y1 = math.min(img.h - 1, math.floor(y1))
	for y = y0, y1 do
		local row = y * img.w
		for x = x0, x1 do
			local p = img.pixels[row + x + 1]
			p[1], p[2], p[3], p[4] = rgba[1], rgba[2], rgba[3], rgba[4] or 255
		end
	end
end

local function fill_circle(img, cx, cy, r, rgba)
	r = math.max(1, r)
	local r2 = r * r
	local x0 = math.max(0, math.floor(cx - r))
	local x1 = math.min(img.w - 1, math.ceil(cx + r))
	local y0 = math.max(0, math.floor(cy - r))
	local y1 = math.min(img.h - 1, math.ceil(cy + r))
	for y = y0, y1 do
		for x = x0, x1 do
			local dx, dy = x + 0.5 - cx, y + 0.5 - cy
			if dx * dx + dy * dy <= r2 then
				M.blend_pixel(img, x, y, rgba)
			end
		end
	end
end

-- Linia Bresenhama; thick = 0 → 1 px, 1 → cross 3×3-ish.
function M.line(img, x0, y0, x1, y1, rgba, thick)
	thick = thick or 0
	x0, y0 = math.floor(x0 + 0.5), math.floor(y0 + 0.5)
	x1, y1 = math.floor(x1 + 0.5), math.floor(y1 + 0.5)
	local dx = math.abs(x1 - x0)
	local dy = math.abs(y1 - y0)
	local sx = x0 < x1 and 1 or -1
	local sy = y0 < y1 and 1 or -1
	local err = dx - dy
	while true do
		M.blend_pixel(img, x0, y0, rgba)
		if thick >= 1 then
			M.blend_pixel(img, x0 + 1, y0, rgba)
			M.blend_pixel(img, x0, y0 + 1, rgba)
		end
		if x0 == x1 and y0 == y1 then
			break
		end
		local e2 = err * 2
		if e2 > -dy then
			err = err - dy
			x0 = x0 + sx
		end
		if e2 < dx then
			err = err + dx
			y0 = y0 + sy
		end
	end
end

-- Simple 3×5 font for digits 0–9.
local DIGITS = {
	["0"] = { "111", "101", "101", "101", "111" },
	["1"] = { "010", "110", "010", "010", "111" },
	["2"] = { "111", "001", "111", "100", "111" },
	["3"] = { "111", "001", "111", "001", "111" },
	["4"] = { "101", "101", "111", "001", "001" },
	["5"] = { "111", "100", "111", "001", "111" },
	["6"] = { "111", "100", "111", "101", "111" },
	["7"] = { "111", "001", "010", "010", "010" },
	["8"] = { "111", "101", "111", "101", "111" },
	["9"] = { "111", "101", "111", "001", "111" },
}

local function draw_digit(img, x, y, ch, rgba, scale)
	scale = scale or 1
	local g = DIGITS[ch]
	if not g then
		return 0
	end
	for row = 1, 5 do
		local line = g[row]
		for col = 1, 3 do
			if line:sub(col, col) == "1" then
				for sy = 0, scale - 1 do
					for sx = 0, scale - 1 do
						M.set_pixel(img, x + (col - 1) * scale + sx, y + (row - 1) * scale + sy, rgba)
					end
				end
			end
		end
	end
	return 3 * scale + scale
end

function M.draw_text(img, x, y, text, rgba, scale)
	scale = scale or 1
	local cx = x
	for i = 1, #text do
		local ch = text:sub(i, i)
		if ch == " " then
			cx = cx + 2 * scale
		else
			cx = cx + draw_digit(img, cx, y, ch, rgba, scale)
		end
	end
	return cx - x
end

local function memory_seen(mem, x, y)
	if not mem then
		return false
	end
	local cell = mem.cell or config.MEMORY_CELL or 4
	local cx = math.floor(x / cell)
	local cy = math.floor(y / cell)
	local key = cy * 10000 + cx
	return mem.seen and mem.seen[key] == true
end

local function trail_color(ship_i)
	local t = M.COLOR.trail
	return t[((ship_i - 1) % #t) + 1]
end

--- Draws one segment. seg = { def, memory, trails, wrecks, n }.
--- Returns { w, h, pixels } (pixels[i] = {r,g,b,a}).
function M.draw_segment(seg, w, h)
	w = w or config.MAP_TEX_W or 240
	h = h or config.MAP_TEX_H or 135
	local header = config.MAP_NUM_HEADER or 0
	if header < 0 then
		header = 0
	end
	if header > 0 and header >= h then
		header = math.max(4, math.floor(h * 0.08))
	end
	local img = M.new_image(w, h, header > 0 and M.COLOR.header or M.COLOR.water)
	local def = seg.def or {}
	local mem = seg.memory
	local map_h = h - header

	local function wx(x)
		return x / config.WORLD_WIDTH * w
	end
	local function wy(y)
		return header + (config.WORLD_HEIGHT - y) / config.WORLD_HEIGHT * map_h
	end
	local function wr(r)
		return r / config.WORLD_WIDTH * w
	end

	-- Land + water (siatka segment or band water between brzegami)
	local water_lo = config.START_Y_MIN - 8
	local water_hi = config.START_Y_MAX + 8
	local land = def.land
	local island_cells = def.island_cells
	local tile = config.TILE_SIZE or 16
	local cols = 30
	local rows = 17
	if land then
		fill_rect(img, 0, header, w - 1, h - 1, M.COLOR.water)
		for ty = 0, rows - 1 do
			local row = land[ty + 1]
			if row then
				for tx = 0, cols - 1 do
					if row[tx + 1] == 1 then
						local key = ty * 100 + tx
						local is_island = island_cells and island_cells[key]
						-- Capes and shores always; islets only after discovery (same as rocks).
						local show = true
						if is_island and mem then
							show = memory_seen(mem, tx * tile + tile * 0.5, ty * tile + tile * 0.5)
						end
						if show then
							local x0 = wx(tx * tile)
							local x1 = wx((tx + 1) * tile) - 1
							local y_top = wy((ty + 1) * tile)
							local y_bot = wy(ty * tile)
							fill_rect(img, x0, y_top, x1, y_bot, M.COLOR.land)
						end
					end
				end
			end
		end
	else
		fill_rect(img, 0, header, w - 1, h - 1, M.COLOR.land)
		fill_rect(img, 0, wy(water_hi), w - 1, wy(water_lo), M.COLOR.water)
	end

	-- Currents (revealed)
	for i = 1, #(def.currents or {}) do
		local z = def.currents[i]
		local x1, x2 = z.x1, z.x2
		if x1 > x2 then
			x1, x2 = x2, x1
		end
		local y1 = z.y1 or water_lo
		local y2 = z.y2 or water_hi
		local mid = { x = (x1 + x2) * 0.5, y = (y1 + y2) * 0.5 }
		if not mem or memory_seen(mem, mid.x, mid.y) then
			fill_rect(img, wx(x1), wy(y2), wx(x2), wy(y1), M.COLOR.current)
		end
	end

	-- Rocks (only odkryte; boje gate after mgle)
	for i = 1, #(def.rocks or {}) do
		local r = def.rocks[i]
		if not r.gate_buoy and mem and memory_seen(mem, r.x, r.y) then
			fill_circle(img, wx(r.x), wy(r.y), math.max(1.2, wr(r.r or 8)), M.COLOR.rock)
		end
	end

	-- Revealed whirls
	for i = 1, #(def.whirlpools or {}) do
		local wh = def.whirlpools[i]
		if mem and memory_seen(mem, wh.x, wh.y) then
			fill_circle(img, wx(wh.x), wy(wh.y), math.max(2, wr(wh.R or config.WHIRL_R)), M.COLOR.whirl)
		end
	end

	-- Fog on unrevealed cells (rect from def.fog or fallback to strait land)
	local fog_rects = def.fog
	local fog_x1 = config.FOG_ENTRY_W or 40
	local fog_x2 = (def.land_x0 or (cols - (config.GATE_LAND_COLS or 3))) * tile
	if fog_rects and fog_rects[1] then
		fog_x1 = fog_rects[1].x1 or fog_x1
		fog_x2 = fog_rects[1].x2 or fog_x2
	end
	local cell = (mem and mem.cell) or config.MEMORY_CELL or 4
	if fog_x2 > fog_x1 and mem then
		local mcols = mem.cols or math.ceil(config.WORLD_WIDTH / cell)
		local mrows = mem.rows or math.ceil(config.WORLD_HEIGHT / cell)
		for cy = 0, mrows - 1 do
			for cx = 0, mcols - 1 do
				local mx = (cx + 0.5) * cell
				local my = (cy + 0.5) * cell
				if mx >= fog_x1 and mx <= fog_x2 and my >= water_lo and my <= water_hi then
					local key = cy * 10000 + cx
					if not (mem.seen and mem.seen[key]) then
						local x0 = wx(cx * cell)
						local x1 = wx((cx + 1) * cell) - 1
						local y_top = wy((cy + 1) * cell)
						local y_bot = wy(cy * cell)
						fill_rect(img, x0, y_top, x1, y_bot, M.COLOR.fog)
					end
				end
			end
		end
	elseif fog_x2 > fog_x1 then
		fill_rect(img, wx(fog_x1), wy(water_hi), wx(fog_x2), wy(water_lo), M.COLOR.fog)
	end

	-- Buildings from templates — bright points
	local bld_col = { 255, 210, 120, 255 }
	for i = 1, #(def.buildings or {}) do
		local b = def.buildings[i]
		fill_circle(img, wx(b.x), wy(b.y), math.max(1.2, wr(5)), bld_col)
	end

	-- Towers / boje gate
	if def.mast_left then
		fill_circle(img, wx(def.mast_left.x), wy(def.mast_left.y), math.max(1.5, wr(6)), M.COLOR.rock)
	end
	if def.mast_right then
		fill_circle(img, wx(def.mast_right.x), wy(def.mast_right.y), math.max(1.5, wr(6)), M.COLOR.rock)
	end
	for i = 1, #(def.rocks or {}) do
		local r = def.rocks[i]
		if r.gate_buoy then
			fill_circle(img, wx(r.x), wy(r.y), math.max(1.5, wr(r.r or config.GATE_BUOY_R or 10)), M.COLOR.rock)
		end
	end

	-- Trails
	local thick = config.MAP_TRAIL_THICK or 1
	for ship_i, trail in pairs(seg.trails or {}) do
		local col = trail_color(ship_i)
		for ti = 2, #trail do
			local a, b = trail[ti - 1], trail[ti]
			M.line(img, wx(a.x), wy(a.y), wx(b.x), wy(b.y), col, thick)
		end
	end

	-- Miejsca hits (cross / iskra); legacy wrecks jako fallback.
	local hit_col = M.COLOR.hit
	local function draw_hit_mark(hx, hy)
		local cx, cy = wx(hx), wy(hy)
		local arm = math.max(2, wr(5))
		M.line(img, cx - arm, cy - arm, cx + arm, cy + arm, hit_col, 1)
		M.line(img, cx - arm, cy + arm, cx + arm, cy - arm, hit_col, 1)
	end
	for i = 1, #(seg.hits or {}) do
		local h = seg.hits[i]
		draw_hit_mark(h.x, h.y)
	end
	for i = 1, #(seg.wrecks or {}) do
		local wrk = seg.wrecks[i]
		draw_hit_mark(wrk.x, wrk.y)
	end

	-- No segment numbers above the map.

	return img
end

--- Stitches segments horizontally, plus an optional banner strip at the bottom.
function M.compose_route(images, banner_text)
	if not images or #images < 1 then
		return M.new_image(8, 8, M.COLOR.banner_bg)
	end
	local tw, th = images[1].w, images[1].h
	local banner_h = banner_text and math.max(14, math.floor(th * 0.12)) or 0
	local out = M.new_image(tw * #images, th + banner_h, M.COLOR.banner_bg)
	for i = 1, #images do
		local src = images[i]
		local ox = (i - 1) * tw
		for y = 0, th - 1 do
			for x = 0, tw - 1 do
				local p = M.get_pixel(src, x, y)
				if p then
					M.set_pixel(out, ox + x, y, p)
				end
			end
		end
	end
	if banner_text and banner_h > 0 then
		fill_rect(out, 0, th, out.w - 1, out.h - 1, M.COLOR.banner_bg)
		local scale = math.max(1, math.floor(banner_h / 9))
		M.draw_text(out, 4, th + math.max(1, math.floor((banner_h - 5 * scale) * 0.5)), banner_text, M.COLOR.banner_fg, scale)
	end
	return out
end

--- Flattens to an RGBA byte table (for a buffer or PPM).
--- flip_y: Defold GPU textures have y=0 at the bottom — flip rows on upload.
function M.to_rgba_bytes(img, flip_y)
	local out = {}
	local o = 1
	if flip_y then
		for y = img.h - 1, 0, -1 do
			local row = y * img.w
			for x = 1, img.w do
				local p = img.pixels[row + x]
				out[o] = p[1]
				out[o + 1] = p[2]
				out[o + 2] = p[3]
				out[o + 3] = p[4] or 255
				o = o + 4
			end
		end
	else
		local n = img.w * img.h
		for i = 1, n do
			local p = img.pixels[i]
			out[o] = p[1]
			out[o + 1] = p[2]
			out[o + 2] = p[3]
			out[o + 3] = p[4] or 255
			o = o + 4
		end
	end
	return out
end

--- Writes a PPM (P6). No PNG dependency.
function M.encode_ppm(img)
	local parts = { string.format("P6\n%d %d\n255\n", img.w, img.h) }
	local chunk = {}
	local ci = 0
	local n = img.w * img.h
	for i = 1, n do
		local p = img.pixels[i]
		ci = ci + 1
		chunk[ci] = string.char(p[1], p[2], p[3])
		if ci >= 1024 then
			parts[#parts + 1] = table.concat(chunk)
			chunk = {}
			ci = 0
		end
	end
	if ci > 0 then
		local rest = {}
		for j = 1, ci do
			rest[j] = chunk[j]
		end
		parts[#parts + 1] = table.concat(rest)
	end
	return table.concat(parts)
end

-- PNG encoder (uncompressed deflate "stored" blocks): no native image encoder in Defold.
local bitlib = bit or require("bit")
local band, bxor, rshift, bnot = bitlib.band, bitlib.bxor, bitlib.rshift, bitlib.bnot
local CRC_TABLE = {}
for i = 0, 255 do
	local c = i
	for _ = 1, 8 do
		if band(c, 1) == 1 then
			c = bxor(0xEDB88320, rshift(c, 1))
		else
			c = rshift(c, 1)
		end
	end
	CRC_TABLE[i] = c
end

local function crc32(s)
	local c = 0xFFFFFFFF
	for i = 1, #s do
		c = bxor(CRC_TABLE[band(bxor(c, s:byte(i)), 0xFF)], rshift(c, 8))
	end
	return bnot(c)
end

local function u32(n)
	n = n % 4294967296
	return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end

local function chunk(kind, data)
	return u32(#data) .. kind .. data .. u32(crc32(kind .. data) % 4294967296)
end

function M.encode_png(img)
	local w, h = img.w, img.h
	local rows = {}
	local row = {}
	for y = 0, h - 1 do
		row[1] = "\0"
		for x = 1, w do
			local p = img.pixels[y * w + x]
			row[x + 1] = string.char(p[1], p[2], p[3])
		end
		rows[y + 1] = table.concat(row, "", 1, w + 1)
	end
	local raw = table.concat(rows)
	-- zlib stream with stored blocks + adler32
	local parts = { "\120\1" }
	local a, b = 1, 0
	for i = 1, #raw do
		a = (a + raw:byte(i)) % 65521
		b = (b + a) % 65521
	end
	local pos, n = 1, #raw
	while pos <= n do
		local len = math.min(65535, n - pos + 1)
		local final = (pos + len > n) and 1 or 0
		parts[#parts + 1] = string.char(final, len % 256, math.floor(len / 256), 255 - len % 256, 255 - math.floor(len / 256))
		parts[#parts + 1] = raw:sub(pos, pos + len - 1)
		pos = pos + len
	end
	parts[#parts + 1] = u32(b * 65536 + a)
	local idat = table.concat(parts)
	local ihdr = u32(w) .. u32(h) .. "\8\2\0\0\0"
	return "\137PNG\r\n\26\n" .. chunk("IHDR", ihdr) .. chunk("IDAT", idat) .. chunk("IEND", "")
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
function M.base64(s)
	local out = {}
	for i = 1, #s, 3 do
		local b1, b2, b3 = s:byte(i, i + 2)
		local nb = (b1 * 65536) + ((b2 or 0) * 256) + (b3 or 0)
		local c1 = math.floor(nb / 262144) % 64
		local c2 = math.floor(nb / 4096) % 64
		local c3 = math.floor(nb / 64) % 64
		local c4 = nb % 64
		out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
			.. (b2 and B64:sub(c3 + 1, c3 + 1) or "=") .. (b3 and B64:sub(c4 + 1, c4 + 1) or "=")
	end
	return table.concat(out)
end

--- Scroll layout: returns clamped scroll, max_scroll, strip_w/h, scale, root_x, y0.
function M.layout(n, scroll, prefer_end, opts)
	opts = opts or {}
	n = math.max(1, n or 1)
	local top_pad = opts.top_pad or config.MAP_TOP_PAD or 48
	local bot_pad = opts.bot_pad or config.MAP_BOT_PAD or 36
	local gap = 3
	local avail_h = config.WORLD_HEIGHT - top_pad - bot_pad
	local min_h = config.WORLD_HEIGHT * (config.MAP_MIN_HEIGHT_FRAC or 0.6)
	local strip_h = math.min(avail_h, math.max(min_h, avail_h * 0.92))
	local scale = strip_h / config.WORLD_HEIGHT
	local strip_w = config.WORLD_WIDTH * scale
	local pitch = strip_w + gap
	local total_w = pitch * n - gap
	local max_scroll = math.max(0, total_w - config.WORLD_WIDTH)
	scroll = scroll or 0
	if max_scroll <= 0 then
		scroll = 0
	else
		if prefer_end and (scroll == 0 or scroll == nil) then
			scroll = max_scroll
		end
		if scroll < 0 then
			scroll = 0
		elseif scroll > max_scroll then
			scroll = max_scroll
		end
	end
	local root_x
	if max_scroll <= 0 then
		root_x = (config.WORLD_WIDTH - total_w) * 0.5
	else
		root_x = -scroll
	end
	local y0 = bot_pad + (avail_h - strip_h) * 0.5
	return {
		scroll = scroll,
		max_scroll = max_scroll,
		strip_w = strip_w,
		strip_h = strip_h,
		scale = scale,
		root_x = root_x,
		y0 = y0,
		total_w = total_w,
		gap = gap,
		pitch = pitch,
	}
end

M.memory_seen = memory_seen
M.trail_color = trail_color
M.fill_rect = fill_rect
M.fill_circle = fill_circle
M.copy_rgba = copy_rgba

return M
