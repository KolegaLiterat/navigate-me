local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local fog = require("game.logic.fog")
local hazards = require("game.logic.hazards")

local M = {}

-- Reused uniforms (go.set copies values; mutating these between frames is safe).
local zone_rects = {
	vmath.vector4(0, -1, 0, 0),
	vmath.vector4(0, -1, 0, 0),
	vmath.vector4(0, -1, 0, 0),
}
local emitters = {
	vmath.vector4(0, 0, 1, 0),
	vmath.vector4(0, 0, 1, 0),
	vmath.vector4(0, 0, 0, 0),
	vmath.vector4(0, 0, 0, 0),
}
local params = vmath.vector4(0, 0, 0, 0)
local lane = vmath.vector4(0, 0, 0, 0)
local zone_flow_u = vmath.vector4(0, 0, 0, 0)
local fog_rects = {
	vmath.vector4(0, -1, 0, 0),
	vmath.vector4(0, -1, 0, 0),
}
local fog_params = vmath.vector4(0, 0, 0, 0)
local fog_ship = vmath.vector4(0, 0, 0, 0)
local fog_storm = vmath.vector4(0, 0, 0, 0)
local trail_u = {}
for i = 1, S.MAX_FOG_TRAIL do
	trail_u[i] = vmath.vector4(0, 0, 0, 0)
end
local lights_params = vmath.vector4(0, 0, 0, 0)
local lights_fog_glow = vmath.vector4(0, 0, 0, 0)
local tint_off = vmath.vector4(0, 0, 0, 0)
local tint_fog = vmath.vector4(1, 1, 1, 1)
local tint_lit = vmath.vector4(1.35, 1.05, 0.55, 1)
local vels = { 0, 0, 0 }
local flows = { 0, 0, 0 }

local function set4(v, x, y, z, w)
	v.x, v.y, v.z, v.w = x, y, z, w
end

function M.push_shader(self, band, band_on)
	local def = S.active_def(self)
	local left = (def and def.mast_left) or config.MAST_LEFT
	local right = (def and def.mast_right) or config.MAST_RIGHT
	-- emitters[2]=(vy0,vy1,0,ref) emitters[3]=(vy2,fill,0,chevron); .z=0 so it is not a fake emitter.
	-- zone_flow.w = edge_vis
	vels[1], vels[2], vels[3] = 0, 0, 0
	flows[1], flows[2], flows[3] = 0, 0, 0
	local zones = def and def.currents
	local flow_state = self.zone_flow or {}
	local lv_now = S.active_level(self)
	local t_now = (lv_now and lv_now.time) or self.time or 0
	for i = 1, S.MAX_SHADER_ZONES do
		set4(zone_rects[i], 0, -1, 0, 0)
	end
	if zones then
		for i = 1, math.min(#zones, S.MAX_SHADER_ZONES) do
			local x1, x2, y1, y2 = S.zone_visual_bounds(zones[i], def)
			if x1 then
				set4(zone_rects[i], x1, x2, y1, y2)
				flows[i] = flow_state[i] or 0
				vels[i] = hazards.zone_vy(t_now, zones[i])
			end
		end
	end
	set4(emitters[1], left.x, left.y, 1, 0)
	set4(emitters[2], right.x, right.y, 1, self.phase)
	set4(emitters[3], vels[1], vels[2], 0, config.CURRENT_VIS_REF_VY or 22)
	set4(
		emitters[4],
		vels[3],
		config.CURRENT_VIS_FILL or 0.28,
		0,
		config.CURRENT_VIS_CHEVRON or 0.50
	)
	set4(params, config.WAVE_K, config.WAVE_OMEGA, self.time, config.NIGHT_STRENGTH)
	set4(lane, band or 0, band_on and 1 or 0, 0, 0)
	set4(zone_flow_u, flows[1], flows[2], flows[3], config.CURRENT_VIS_EDGE or 0.32)
	go.set(S.WATER_TILEMAP, "emitters", emitters)
	go.set(S.WATER_TILEMAP, "params", params)
	go.set(S.WATER_TILEMAP, "lane", lane)
	go.set(S.WATER_TILEMAP, "zone_rect", zone_rects)
	go.set(S.WATER_TILEMAP, "zone_flow", zone_flow_u)

	-- Fog: its own layer (S.FOG_SPRITE) above the world, under the ship and path dots.
	set4(fog_rects[1], 0, -1, 0, 0)
	set4(fog_rects[2], 0, -1, 0, 0)
	local fog_on = 0
	local reveal_fade = 1
	local fog_state = S.lv_fog(self)
	local def_fog = def and def.fog
	-- Map preview / run over: hide the live fog (the map has its own memory layer).
	-- The menu does not turn the fog off — the menu backdrop covers it (z=0.9); START leaves it on.
	local hide_live_fog = self.run and (self.run.status == "map" or self.run.status == "run_over")
	local nofog = self.boot and self.boot.NOFOG
	if fog_state and def_fog and #def_fog > 0 and not hide_live_fog and not nofog then
		fog_on = 1
		reveal_fade = fog_state.reveal_fade or 1
		for i = 1, math.min(#def_fog, S.MAX_FOG_RECTS) do
			local x1, x2, y1, y2 = fog.rect_xy(def_fog[i])
			if x1 then
				set4(fog_rects[i], x1, x2, y1, y2)
			end
		end
	end
	set4(fog_params, fog_on, reveal_fade, self.time, config.FOG_REVEAL_R or 40)
	go.set(S.FOG_SPRITE, "emitters", emitters)
	go.set(S.FOG_SPRITE, "params", params)
	go.set(S.FOG_SPRITE, "lane", lane)
	go.set(S.FOG_SPRITE, "fog_rect", fog_rects)
	go.set(S.FOG_SPRITE, "fog_params", fog_params)

	-- Ship and trail use the same points as fog.sample_trail (one source of truth).
	local lv = S.active_level(self)
	local ship = lv and lv.ship
	local ship_active = 0
	local sx, sy, sr = 0, 0, 0
	if fog_state and fog_state.ship and ship and ship.state == "sail" and not hide_live_fog then
		ship_active = 1
		sx = fog_state.ship.x
		sy = fog_state.ship.y
		sr = fog_state.ship.r or config.FOG_REVEAL_R
	end
	set4(fog_ship, sx, sy, ship_active, sr)
	go.set(S.FOG_SPRITE, "fog_ship", fog_ship)

	local storm_x, storm_y, storm_r, storm_flash = 0, 0, 0, 0
	if fog_state and fog_state.storm_flash and not hide_live_fog then
		local f = fog_state.storm_flash
		storm_x, storm_y = f.x or 0, f.y or 0
		storm_r = f.r or 0
		storm_flash = f.amount or 0
	end
	set4(fog_storm, storm_x, storm_y, storm_r, storm_flash)
	go.set(S.FOG_SPRITE, "fog_storm", fog_storm)

	for i = 1, S.MAX_FOG_TRAIL do
		set4(trail_u[i], 0, 0, 0, 0)
	end
	if fog_state and def_fog and #def_fog > 0 and not hide_live_fog then
		local samples = fog.sample_trail(fog_state.trail, def_fog, reveal_fade, S.MAX_FOG_TRAIL)
		for i = 1, #samples do
			local p = samples[i]
			set4(trail_u[i], p.x, p.y, p.r, 1)
		end
	end
	for i = 1, S.MAX_FOG_TRAIL do
		go.set(S.FOG_SPRITE, S.FOG_P_NAMES[i], trail_u[i])
	end

	-- Emission (lights.material): sharp windows or a soft blob from fog cover (same as fog.fp).
	-- Under the menu blur keep alpha 0 (clear_menu_backdrop restores it).
	if self._menu_hid_world then
		go.set(S.LIGHTS_TILEMAP, "tint", tint_off)
	else
		local fog_a = config.BLD_LIGHT_FOG_ALPHA or 0.13
		local period = config.BLD_LIGHT_PERIOD or 2.8
		local lights_fog_on = (fog_on > 0.5 and not hide_live_fog) and 1 or 0
		local fc = config.BLD_LIGHT_FOG_COLOR or config.BLD_LIGHT_COLOR or { x = 0.78, y = 0.42, z = 0.08 }
		local fr = config.BLD_LIGHT_FOG_RADIUS or 12
		set4(lights_params, self.time, period, fog_a, lights_fog_on)
		set4(lights_fog_glow, fc.x, fc.y, fc.z, fr)
		go.set(S.LIGHTS_TILEMAP, "params", lights_params)
		go.set(S.LIGHTS_TILEMAP, "fog_glow", lights_fog_glow)
		go.set(S.LIGHTS_TILEMAP, "fog_rect", fog_rects[1])
		go.set(S.LIGHTS_TILEMAP, "fog_params", fog_params)
		go.set(S.LIGHTS_TILEMAP, "fog_ship", fog_ship)
		for i = 1, S.MAX_FOG_TRAIL do
			go.set(S.LIGHTS_TILEMAP, S.FOG_P_NAMES[i], trail_u[i])
		end
		-- Under fog, do not boost the tint (a sharp salmon would punch through the soft blob).
		-- Outside the fog, a light boost on the sharp windows.
		if lights_fog_on > 0.5 then
			go.set(S.LIGHTS_TILEMAP, "tint", tint_fog)
		else
			go.set(S.LIGHTS_TILEMAP, "tint", tint_lit)
		end
	end
end

return M
