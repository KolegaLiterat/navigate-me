-- Collision preview buffer (SHOW_COLLISION): land mask and circles. No Defold API.

local config = require("game.data.config")
local map = require("game.data.map")
local level = require("game.logic.level")

local M = {}

local function put(img, x, y, r, g, b, a)
	if x < 0 or y < 0 or x >= img.w or y >= img.h then
		return
	end
	local i = (y * img.w + x) * 4 + 1
	local px = img.px
	-- alpha blend over existing
	local oa = px[i + 3] / 255
	local na = a / 255
	local out_a = na + oa * (1 - na)
	if out_a < 1e-6 then
		return
	end
	px[i] = math.floor((r * na + px[i] * oa * (1 - na)) / out_a + 0.5)
	px[i + 1] = math.floor((g * na + px[i + 1] * oa * (1 - na)) / out_a + 0.5)
	px[i + 2] = math.floor((b * na + px[i + 2] * oa * (1 - na)) / out_a + 0.5)
	px[i + 3] = math.floor(out_a * 255 + 0.5)
end

local function circle_outline(img, cx, cy, rad, r, g, b, a)
	local steps = math.max(24, math.floor(rad * 6))
	for i = 0, steps - 1 do
		local ang = (i / steps) * math.pi * 2
		local x = math.floor(cx + math.cos(ang) * rad + 0.5)
		local y = math.floor(cy + math.sin(ang) * rad + 0.5)
		put(img, x, y, r, g, b, a)
		put(img, x + 1, y, r, g, b, a)
		put(img, x, y + 1, r, g, b, a)
	end
end

--- New RGBA buffer (w×h), y=0 at the bottom of the world (same flip as mapdraw).
function M.new_image(w, h)
	local n = w * h * 4
	local px = {}
	for i = 1, n do
		px[i] = 0
	end
	return { w = w, h = h, px = px }
end

--- Draw the land mask and obstacle circles. ship is an optional {x,y}.
function M.draw(def, wrecks, ship)
	local w = config.WORLD_WIDTH
	local h = config.WORLD_HEIGHT
	local img = M.new_image(w, h)
	local land = def and def.land or nil
	-- Maska land co 2 px (szybszy debug); fill 2×2.
	for y = 0, h - 1, 2 do
		for x = 0, w - 1, 2 do
			if map.is_land(x + 0.5, y + 0.5, land) then
				put(img, x, y, 220, 40, 40, 100)
				put(img, x + 1, y, 220, 40, 40, 100)
				put(img, x, y + 1, 220, 40, 40, 100)
				put(img, x + 1, y + 1, 220, 40, 40, 100)
			end
		end
	end
	local rocks = (def and def.rocks) or {}
	for i = 1, #rocks do
		local o = rocks[i]
		local cx, cy = level.rock_center(o)
		local rr = o.r or config.WALL_ROCK_R
		circle_outline(img, cx, cy, rr, 255, 200, 40, 200)
	end
	wrecks = wrecks or {}
	for i = 1, #wrecks do
		local o = wrecks[i]
		local rr = o.r or config.WRECK_RADIUS
		circle_outline(img, o.x, o.y, rr, 180, 120, 255, 200)
	end
	local whirls = (def and def.whirlpools) or {}
	for i = 1, #whirls do
		local wh = whirls[i]
		local core = wh.core or config.WHIRL_CORE
		circle_outline(img, wh.x, wh.y, core, 40, 220, 255, 220)
	end
	if ship then
		local sr = config.SHIP_RADIUS
		circle_outline(img, ship.x, ship.y, sr, 80, 255, 120, 230)
	end
	return img
end

--- Like mapdraw.to_rgba_bytes: a byte table; flip_y=true puts GPU y=0 at the bottom.
function M.to_rgba_bytes(img, flip_y)
	local w, h, px = img.w, img.h, img.px
	local out = {}
	local n = 1
	if flip_y then
		for y = 0, h - 1 do
			local src_y = y
			for x = 0, w - 1 do
				local i = (src_y * w + x) * 4 + 1
				out[n] = px[i]
				out[n + 1] = px[i + 1]
				out[n + 2] = px[i + 2]
				out[n + 3] = px[i + 3]
				n = n + 4
			end
		end
	else
		for y = h - 1, 0, -1 do
			for x = 0, w - 1 do
				local i = (y * w + x) * 4 + 1
				out[n] = px[i]
				out[n + 1] = px[i + 1]
				out[n + 2] = px[i + 2]
				out[n + 3] = px[i + 3]
				n = n + 4
			end
		end
	end
	return out
end

return M
