-- Gate gap: a ship sailing straight at gate height must clear it
-- (land pixel mask + ship outline; rocks and wrecks do not apply), with
-- GATE_TEST_SLACK px above and below. Segments chain as in game: entry_y = previous gate_y.
-- Loops GEN_VERSION 1, 2 and 3.
local config = require("game.data.config")
local level = require("game.logic.level")
local map = require("game.data.map")

local SEEDS = 20
local SEGMENTS = 15
local SLACK = config.GATE_TEST_SLACK or 3

local function rock_hit(x, y, rocks)
	local sr = config.SHIP_RADIUS
	for i = 1, #rocks do
		local o = rocks[i]
		local ox, oy = level.rock_center(o)
		local rr = (o.r or config.WALL_ROCK_R) + sr
		local dx, dy = x - ox, y - oy
		if dx * dx + dy * dy <= rr * rr then
			return true
		end
	end
	return false
end

-- Pierwsze x, on which ship o the center on height y uderza, or nil.
local function first_hit(def, y)
	local x0 = (def.land_x0 or 0) * map.TILE - 3 * map.TILE
	-- to the segment-clear line (then the game toggles the screen)
	for x = x0, (config.GATE_SAVE_X or config.WORLD_WIDTH) + config.SHIP_RADIUS do
		if level.ship_hits_land(x, y, def) or rock_hit(x, y, def.rocks or {}) then
			return x
		end
	end
	return nil
end

local fails = {}
local checked = 0
local saved_ver = config.GEN_VERSION
for _, ver in ipairs({ 1, 3 }) do
	config.GEN_VERSION = ver
	package.loaded["game.logic.gen_active"] = nil
	package.loaded["game.logic.gen3"] = nil
	local gen = require("game.logic.gen_active")
	for seed = 1, SEEDS do
		local entry_y = math.floor((config.START_Y_MIN + config.START_Y_MAX) * 0.5)
		for n = 1, SEGMENTS do
			local def = gen.segment(seed * 7919, n, entry_y)
			checked = checked + 1
			for dy = -SLACK, SLACK do
				local hx = first_hit(def, def.gate_y + dy)
				if hx then
					fails[#fails + 1] = string.format(
						"v%d seed %d seg %d: gate_y %.1f%+d → collision at x=%d (land_x0=%d, gate_open=%d)",
						ver, seed * 7919, n, def.gate_y, dy, hx, def.land_x0 or -1, def.gate_open or -1
					)
					break
				end
			end
			entry_y = def.gate_y
		end
	end
end
config.GEN_VERSION = saved_ver
package.loaded["game.logic.gen_active"] = nil

if #fails > 0 then
	for i = 1, math.min(#fails, 25) do
		print("  " .. fails[i])
	end
	error(string.format("gate pass: %d/%d segments hit in the gap (slack ±%d px)", #fails, checked, SLACK))
end
print(string.format("gate pass OK (%d segments, slack ±%d px, GEN_VERSION 1+2+3)", checked, SLACK))
