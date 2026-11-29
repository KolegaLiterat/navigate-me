-- Shared view constants and tiny helpers for main.script modules.
local config = require("game.data.config")
local level_logic = require("game.logic.level")
local hazards = require("game.logic.hazards")

local M = {}

M.TWO_PI = math.pi * 2
M.WATER_TILEMAP = "water#tilemap"
M.LAND_TILEMAP = "land#tilemap"
M.LIGHTS_TILEMAP = "lights#tilemap"
M.FOG_SPRITE = "fog#sprite"
M.MAST_SPRITES = { "mast_left#sprite", "mast_right#sprite" }
M.MAST_LIGHTS = { "mast_left_light#sprite", "mast_right_light#sprite" }
M.SHIP_ANIMS = { hash("ship1"), hash("ship2"), hash("ship3"), hash("ship4"), hash("ship5") }
M.ROCK_TINT = vmath.vector4(0.35, 0.38, 0.42, 1)
M.PICKUP_GLOW_TINT = vmath.vector4(1.0, 0.42, 0.42, 1.0) -- warm red under the heart
M.LAMP_TINT = vmath.vector4(1.0, 0.75, 0.35, 1.0)
M.WRECK_TINT = vmath.vector4(0.35, 0.32, 0.30, 1.0)
M.SAVED_TINT = vmath.vector4(1.0, 0.95, 0.55, 1.0)
M.NORMAL_TINT = vmath.vector4(1, 1, 1, 1)
M.PATH_OK_TINT = vmath.vector4(1.0, 0.92, 0.55, 0.95)
M.PATH_HIT_TINT = vmath.vector4(1.0, 0.25, 0.18, 1.0)
M.FOAM_TINT = vmath.vector4(0.75, 0.92, 1.0, 1.0)
M.STORM_RAIN_TINT = vmath.vector4(0.55, 0.68, 0.85, 0.75)
M.STORM_SHADOW_TINT = vmath.vector4(0.08, 0.10, 0.16, 1.0)
M.STORM_ANIM = {}
for d = 0, 7 do
	M.STORM_ANIM[d] = {}
	for f = 0, 3 do
		M.STORM_ANIM[d][f] = hash(string.format("storm_d%d_f%d", d, f))
	end
end
M.STORM_RAIN_N = 20
-- Fog sits at z=0.3. Shadow and rain draw above it (readable on a shot); the cloud is highest.
-- Under the fog they would vanish — the fog layer is opaque.
M.STORM_Z_CLOUD = 0.38
M.PICKUP_GLOW_Z = 0.31 -- above fog (0.3), under the storm shadow
M.STORM_Z_SHADOW = 0.33
M.STORM_Z_RAIN = 0.34
-- Boat tiles already point bow-right, so no rotation. A wreck gets a slight tilt.
M.WRECK_ROT = vmath.quat_rotation_z(0.35)
M.WRECK_SINK = 2.5
M.PATH_MAX = 12
M.EDGE_FOAM_PER_END = 4
M.WHIRL_SPRITE = 32 -- px atlas frame; scaled to 2·R
M.WATER_Y_LO = 36
M.WATER_Y_HI = 236
M.PATH_DOT_SIZE = 2
M.MAX_SHADER_ZONES = 3
-- Up to 6 polyline points (the shader joins them into one band).
M.MAX_FOG_TRAIL = 6
M.MAX_FOG_RECTS = 2
M.FOG_P_NAMES = { "fog_p0", "fog_p1", "fog_p2", "fog_p3", "fog_p4", "fog_p5" }

function M.wrap_phase(p)
	p = p % M.TWO_PI
	if p < 0 then
		p = p + M.TWO_PI
	end
	return p
end

function M.night_tint_vec()
	local t = config.NIGHT_TINT
	return vmath.vector4(t.x, t.y, t.z, t.w)
end

function M.water_tint_vec()
	local t = config.WATER_NIGHT_TINT
	return vmath.vector4(t.x, t.y, t.z, t.w)
end

function M.apply_night_tint()
	local tint = M.night_tint_vec()
	go.set(M.LAND_TILEMAP, "tint", tint)
	for i = 1, #M.MAST_SPRITES do
		go.set(M.MAST_SPRITES[i], "tint", tint)
	end
	go.set(M.WATER_TILEMAP, "tint", M.water_tint_vec())
end

function M.start_mast_lights()
	local c = config.MAST_LIGHT_COLOR
	local base = vmath.vector4(c.x, c.y, c.z, 0.25)
	local bright = vmath.vector4(c.x, c.y, c.z, 1.0)
	local period = config.MAST_LIGHT_PERIOD
	for i = 1, #M.MAST_LIGHTS do
		local url = M.MAST_LIGHTS[i]
		go.set(url, "tint", base)
		go.animate(url, "tint", go.PLAYBACK_LOOP_PINGPONG, bright, go.EASING_INOUTQUAD, period)
	end
end

function M.hit_obstacle(x, y, rocks, wrecks, def)
	local sr = config.SHIP_RADIUS
	local function circles(list, kind)
		local default_r = (kind == "rock") and (config.WALL_ROCK_R or 9) or config.WRECK_RADIUS
		for i = 1, #list do
			local o = list[i]
			local ox, oy = o.x, o.y
			if kind == "rock" then
				ox, oy = level_logic.rock_center(o)
			end
			local dx = x - ox
			local dy = y - oy
			local rr = (o.r or default_r) + sr
			if kind == "rock" then
				rr = rr - (config.ROCK_HIT_SHRINK or 0)
			end
			if dx * dx + dy * dy <= rr * rr then
				return true
			end
		end
		return false
	end
	if circles(rocks, "rock") or circles(wrecks, "wreck") then
		return true
	end
	return level_logic.ship_hits_land(x, y, def)
end

function M.active_def(self)
	if self.run and self.run.level and self.run.level.def then
		return self.run.level.def
	end
	return self.level_def
end

function M.active_level(self)
	if self.run then
		return self.run.level
	end
	return self.level
end

function M.place_masts(self)
	local def = M.active_def(self)
	local left = (def and def.mast_left) or config.MAST_LEFT
	local right = (def and def.mast_right) or config.MAST_RIGHT
	go.set_position(vmath.vector3(left.x, left.y, 0.2), "mast_left")
	go.set_position(vmath.vector3(right.x, right.y, 0.2), "mast_right")
	go.set_position(vmath.vector3(left.x, left.y, 0.21), "mast_left_light")
	go.set_position(vmath.vector3(right.x, right.y, 0.21), "mast_right_light")
end

--- Current band only over water: y from water_y_range in the zone's columns, not the whole map.
function M.zone_visual_bounds(z, def)
	local x1, x2, y1, y2 = hazards.zone_xy(z)
	if not x1 then
		return nil
	end
	local lo, hi = nil, nil
	local step = 8
	local x = x1
	while x <= x2 do
		local wlo, whi = level_logic.water_y_range(x, def)
		if not lo or wlo > lo then
			lo = wlo
		end
		if not hi or whi < hi then
			hi = whi
		end
		x = x + step
	end
	do
		local wlo, whi = level_logic.water_y_range(x2, def)
		if not lo or wlo > lo then
			lo = wlo
		end
		if not hi or whi < hi then
			hi = whi
		end
	end
	lo = lo or M.WATER_Y_LO
	hi = hi or M.WATER_Y_HI
	if hi < lo then
		lo, hi = M.WATER_Y_LO, M.WATER_Y_HI
	end
	if y1 == nil then
		y1 = lo
	else
		y1 = math.max(y1, lo)
	end
	if y2 == nil then
		y2 = hi
	else
		y2 = math.min(y2, hi)
	end
	if y2 < y1 then
		y1, y2 = lo, hi
	end
	return x1, x2, y1, y2
end

function M.lv_fog(self)
	local lv = M.active_level(self)
	return lv and lv.fog
end

return M
