local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local storm = require("game.logic.storm")
local hazards = require("game.logic.hazards")

local M = {}

function M.clear_storm_visuals(self)
	if self.storm_go then
		go.delete(self.storm_go)
		self.storm_go = nil
	end
	for i = 1, #(self.storm_rain_gos or {}) do
		go.delete(self.storm_rain_gos[i])
	end
	self.storm_rain_gos = {}
	self.storm_rain = {}
	self._storm_dir = nil
	self._storm_flash_frame = nil
	-- Cached component URLs must not outlive the deleted storm GO.
	self._storm_url_c = nil
	self._storm_url_s = nil
end

function M.clear_hazard_visuals(self)
	for i = 1, #self.whirl_gos do
		go.delete(self.whirl_gos[i])
	end
	self.whirl_gos = {}
	self.whirl_data = {}
	for i = 1, #(self.particle_gos or {}) do
		go.delete(self.particle_gos[i])
	end
	self.particle_gos = {}
	self.particles = {}
	self.zone_flow = {}
	M.clear_storm_visuals(self)
end

function M.spawn_rocks(self)
	for i = 1, #self.rock_gos do
		go.delete(self.rock_gos[i])
	end
	self.rock_gos = {}
	self.rock_data = {}
	local lv = S.active_level(self)
	local def = S.active_def(self)
	local rocks = (lv and lv.def and lv.def.rocks) or (def and def.rocks) or {}
	for i = 1, #rocks do
		local r = rocks[i]
		local id = factory.create("#rock_factory", vmath.vector3(r.x, r.y, 0.15))
		local scale = (r.r or 10) / 10
		go.set(id, "scale", vmath.vector3(scale, scale, 1))
		go.set(msg.url(nil, id, "sprite"), "tint", S.ROCK_TINT)
		self.rock_gos[#self.rock_gos + 1] = id
		self.rock_data[#self.rock_data + 1] = { x = r.x, y = r.y, r = r.r or 10, id = id }
	end
end

function M.spawn_whirlpools(self)
	for i = 1, #self.whirl_gos do
		go.delete(self.whirl_gos[i])
	end
	self.whirl_gos = {}
	self.whirl_data = {}
	local lv = S.active_level(self)
	local def = S.active_def(self)
	local pools = (lv and lv.def and lv.def.whirlpools) or (def and def.whirlpools) or {}
	for i = 1, #pools do
		local w = pools[i]
		local R = w.R or config.WHIRL_R
		local id = factory.create("#whirl_factory", vmath.vector3(w.x, w.y, 0.12))
		local s = (2 * R) / S.WHIRL_SPRITE
		go.set(id, "scale", vmath.vector3(s, s, 1))
		sprite.play_flipbook(msg.url(nil, id, "sprite"), hash("whirl"))
		self.whirl_gos[#self.whirl_gos + 1] = id
		self.whirl_data[#self.whirl_data + 1] = { x = w.x, y = w.y, id = id }
	end
end

function M.storm_set_tile(url, dir_i, frame_i)
	local row = S.STORM_ANIM[dir_i or 0] or S.STORM_ANIM[0]
	local anim = row[frame_i or 0] or row[0]
	sprite.play_flipbook(url, anim)
end

function M.spawn_storm(self)
	M.clear_storm_visuals(self)
	local def = S.active_def(self)
	local st = def and def.storm
	if not st then
		return
	end
	local lv = S.active_level(self)
	local t = (lv and lv.time) or 0
	local cx, cy = storm.pos(t, st)
	local id = factory.create("#storm_factory", vmath.vector3(cx, cy, S.STORM_Z_CLOUD))
	self.storm_go = id
	local ox = config.STORM_SHADOW_OX or 7
	local oy = config.STORM_SHADOW_OY or -5
	-- Shadow: offset, local z just under the cloud sprite (above the fog in the world).
	go.set(msg.url(nil, id, "shadow"), "position", vmath.vector3(ox, oy, S.STORM_Z_SHADOW - S.STORM_Z_CLOUD))
	local dir_i = storm.dir8(t, st, nil)
	local flash_i = storm.flash_frame(t, st)
	M.storm_set_tile(msg.url(nil, id, "cloud"), dir_i, flash_i)
	M.storm_set_tile(msg.url(nil, id, "shadow"), dir_i, 0)
	self._storm_dir = dir_i
	self._storm_flash_frame = flash_i
	-- Rain: slanted strokes under the cloud (z < fog), angle = wind direction.
	local r = st.r or config.STORM_R or 48
	local vx, vy = storm.vel(t, st)
	local rain_ang = math.atan2(vy, vx)
	if math.abs(vx) < 1e-6 and math.abs(vy) < 1e-6 then
		rain_ang = -0.65
	else
		-- A stroke falls with the wind: slightly downward from the direction of motion.
		rain_ang = rain_ang - 0.55
	end
	for i = 1, S.STORM_RAIN_N do
		local rid = factory.create("#streak_factory", vmath.vector3(cx, cy, S.STORM_Z_RAIN))
		local p = {
			id = rid,
			seed = i * 17.13,
			life = (i / S.STORM_RAIN_N) * 0.8,
			max_life = 0.55 + (i % 5) * 0.08,
		}
		self.storm_rain_gos[#self.storm_rain_gos + 1] = rid
		self.storm_rain[#self.storm_rain + 1] = p
		go.set_rotation(vmath.quat_rotation_z(rain_ang), rid)
		go.set(rid, "scale", vmath.vector3(0.7, 2.2, 1))
		go.set(msg.url(nil, rid, "sprite"), "tint", S.STORM_RAIN_TINT)
	end
end

function M.update_storm_visuals(self, dt)
	local def = S.active_def(self)
	local st = def and def.storm
	if not st or not self.storm_go then
		return
	end
	local lv = S.active_level(self)
	local t = (lv and lv.time) or self.time or 0
	local cx, cy = storm.pos(t, st)
	go.set_position(vmath.vector3(cx, cy, S.STORM_Z_CLOUD), self.storm_go)
	local dir_i = storm.dir8(t, st, self._storm_dir)
	local flash_i = storm.flash_frame(t, st)
	if dir_i ~= self._storm_dir or flash_i ~= self._storm_flash_frame then
		M.storm_set_tile(msg.url(nil, self.storm_go, "cloud"), dir_i, flash_i)
		if dir_i ~= self._storm_dir then
			M.storm_set_tile(msg.url(nil, self.storm_go, "shadow"), dir_i, 0)
		end
		self._storm_dir = dir_i
		self._storm_flash_frame = flash_i
	end
	local half_w = (config.STORM_CLOUD_W or 113) * 0.5
	local half_h = (config.STORM_CLOUD_H or 75) * 0.5
	self._storm_center = self._storm_center or vmath.vector4(0, 0, 0, 0)
	self._storm_wave = self._storm_wave or vmath.vector4(0, 0, 0, 0)
	self._storm_anim = self._storm_anim or vmath.vector4(0, 0, 0, 0)
	self._storm_shadow_wave = self._storm_shadow_wave or vmath.vector4(0.08, 1.0, 1.0, 1)
	self._storm_cloud_tint = self._storm_cloud_tint or vmath.vector4(config.STORM_CLOUD_BRIGHT or 1, config.STORM_CLOUD_BRIGHT or 1, config.STORM_CLOUD_BRIGHT or 1, 1)
	self._storm_shadow_tint = self._storm_shadow_tint or vmath.vector4(0, 0, 0, 0)
	local center = self._storm_center
	center.x, center.y, center.z, center.w = cx, cy, half_w, half_h
	local wave_amp = config.STORM_WAVE_AMP or 0.10
	local wave = self._storm_wave
	wave.x, wave.y, wave.z, wave.w = wave_amp, 1.15, 1.0, 0 -- amp, freq, darken, mode cloud
	local url_c = self._storm_url_c or msg.url(nil, self.storm_go, "cloud")
	local url_s = self._storm_url_s or msg.url(nil, self.storm_go, "shadow")
	self._storm_url_c, self._storm_url_s = url_c, url_s
	local anim = self._storm_anim
	anim.x = t
	go.set(url_c, "anim", anim)
	go.set(url_c, "wave", wave)
	go.set(url_c, "center", center)
	go.set(url_c, "tint", self._storm_cloud_tint)
	local sa = config.STORM_SHADOW_A or 0.4
	go.set(url_s, "anim", anim)
	go.set(url_s, "wave", self._storm_shadow_wave)
	go.set(url_s, "center", center)
	local stint = self._storm_shadow_tint
	stint.x, stint.y, stint.z, stint.w = S.STORM_SHADOW_TINT.x, S.STORM_SHADOW_TINT.y, S.STORM_SHADOW_TINT.z, sa
	go.set(url_s, "tint", stint)

	local r = st.r or config.STORM_R or 48
	local vx, vy = storm.vel(t, st)
	local wind_ang = math.atan2(vy, vx)
	local rain_ang = wind_ang - 0.55
	if math.abs(vx) < 1e-6 and math.abs(vy) < 1e-6 then
		rain_ang = -0.65
		vx, vy = 1, 0
	end
	local wlen = math.sqrt(vx * vx + vy * vy)
	local wx, wy = vx / wlen, vy / wlen
	self._rain_pos = self._rain_pos or vmath.vector3(0, 0, S.STORM_Z_RAIN)
	self._rain_tint = self._rain_tint or vmath.vector4(0, 0, 0, 0)
	local rain_pos = self._rain_pos
	local rain_tint = self._rain_tint
	for i = 1, #(self.storm_rain or {}) do
		local p = self.storm_rain[i]
		p.life = p.life + dt
		if p.life >= p.max_life then
			p.life = 0
			p.max_life = 0.5 + ((i * 13) % 7) * 0.06
		end
		local u = p.life / p.max_life
		local ang = p.seed
		-- Scatter around the center, plus a drift with the wind along the fall.
		local px = cx + math.cos(ang) * (r * 0.85) * (0.15 + (i % 5) * 0.15)
			+ wx * u * (r * 0.55)
		local py = cy + math.sin(ang * 1.7) * 6
			+ wy * u * (r * 0.55) - u * (r * 0.75 + 6)
		local a = 0.35 + 0.35 * math.sin(u * math.pi)
		rain_pos.x, rain_pos.y, rain_pos.z = px, py, S.STORM_Z_RAIN
		go.set_position(rain_pos, p.id)
		go.set_rotation(vmath.quat_rotation_z(rain_ang), p.id)
		if not p.spr then
			p.spr = msg.url(nil, p.id, "sprite")
		end
		rain_tint.x = S.STORM_RAIN_TINT.x
		rain_tint.y = S.STORM_RAIN_TINT.y
		rain_tint.z = S.STORM_RAIN_TINT.z
		rain_tint.w = a
		go.set(p.spr, "tint", rain_tint)
	end
end

--- Pickup: a small amber point with a pulsing glow (white.atlas).
function M.spawn_pickups(self)
	for i = 1, #(self.pickup_gos or {}) do
		go.delete(self.pickup_gos[i])
	end
	self.pickup_gos = {}
	local lv = S.active_level(self)
	local def = S.active_def(self)
	local p = (lv and lv.def and lv.def.pickup) or (def and def.pickup)
	if not p or p.taken then
		return
	end
	-- Heart from the game tilemap (tile 15,10), under the fog.
	local id = factory.create("#path_dot_factory", vmath.vector3(p.x, p.y, 0.18))
	local spr = msg.url(nil, id, "sprite")
	sprite.play_flipbook(spr, hash("heart"))
	go.set(spr, "size", vmath.vector3(16, 16, 0))
	self.pickup_gos[#self.pickup_gos + 1] = id
	-- A soft blinking light above the fog, so the pickup reads through it.
	local gid = factory.create("#path_dot_factory", vmath.vector3(p.x, p.y, S.PICKUP_GLOW_Z))
	if gid then
		local gspr = msg.url(nil, gid, "sprite")
		sprite.play_flipbook(gspr, hash("glow"))
		go.set(gspr, "size", vmath.vector3(16, 16, 0))
		go.set(gspr, "tint", vmath.vector4(S.PICKUP_GLOW_TINT.x, S.PICKUP_GLOW_TINT.y, S.PICKUP_GLOW_TINT.z, config.PICKUP_GLOW_MIN or 0.15))
		go.animate(gspr, "tint.w", go.PLAYBACK_LOOP_PINGPONG, config.PICKUP_GLOW_MAX or 0.7, go.EASING_INOUTSINE, config.PICKUP_GLOW_PERIOD or 0.8)
		self.pickup_gos[#self.pickup_gos + 1] = gid
	end
end

function M.spawn_wrecks_from_list(self, wrecks)
	for i = 1, #self.wreck_gos do
		go.delete(self.wreck_gos[i])
	end
	self.wreck_gos = {}
	self.wreck_data = {}
	wrecks = wrecks or {}
	for i = 1, #wrecks do
		local w = wrecks[i]
		local anim = S.SHIP_ANIMS[((w.ship or i) - 1) % 5 + 1] or S.SHIP_ANIMS[1]
		local id = factory.create(
			"#ship_factory",
			vmath.vector3(w.x, w.y - S.WRECK_SINK, 0.27)
		)
		sprite.play_flipbook(msg.url(nil, id, "body"), anim)
		go.set(msg.url(nil, id, "body"), "tint", S.WRECK_TINT)
		go.set(msg.url(nil, id, "lamp"), "tint", vmath.vector4(0, 0, 0, 0))
		go.set_rotation(S.WRECK_ROT, id)
		self.wreck_gos[#self.wreck_gos + 1] = id
		self.wreck_data[#self.wreck_data + 1] = { x = w.x, y = w.y - S.WRECK_SINK, id = id }
	end
end

function M.hash01(a, b)
	local s = (a * 1664525 + b * 1013904223) % 2147483647
	if s < 0 then
		s = -s
	end
	return (s % 10000) / 10000
end

function M.particle_alpha(life, max_life)
	local u = life / max_life
	if u < 0.15 then
		return u / 0.15
	end
	if u > 0.75 then
		return (1 - u) / 0.25
	end
	return 1
end

function M.respawn_particle(p, zi, i)
	local x1, x2, y1, y2 = p.x1, p.x2, p.y1, p.y2
	local r1 = M.hash01(zi * 17 + i, 3)
	local r2 = M.hash01(zi * 19 + i, 7)
	local r3 = M.hash01(zi * 23 + i, 11)
	p.base_x = x1 + 3 + r1 * math.max(4, x2 - x1 - 6)
	if p.kind == "edge" then
		-- Foam at the inlet / outlet (y1 or y2).
		local at_top = (i % 2 == 0)
		p.y = at_top and (y2 - 2 - r2 * 4) or (y1 + 2 + r2 * 4)
		p.edge_top = at_top
	else
		p.y = y1 + 4 + r2 * math.max(4, y2 - y1 - 8)
	end
	p.speed_mul = 0.65 + r3 * 0.7
	p.sway_amp = (p.kind == "edge") and (2.5 + r1 * 2.5) or (1.2 + r1 * 2.2)
	p.sway_freq = 1.4 + r2 * 2.2
	p.sway_phase = r3 * S.TWO_PI
	p.len = (p.kind == "wave") and (0.9 + r1 * 1.4) or (0.7 + r2 * 0.9)
	p.max_life = 1.2 + r1 * 2.2
	p.life = r2 * p.max_life * 0.6
end

function M.spawn_current_zones(self)
	local def = S.active_def(self)
	local zones = def and def.currents
	-- Chevrons live in the shader; here only foam at y1/y2 (the channel edge).
	self.particles = {}
	self.particle_gos = {}
	self.zone_flow = {}
	if not zones then
		return
	end
	for zi = 1, #zones do
		local z = zones[zi]
		local x1, x2, y1, y2 = S.zone_visual_bounds(z, def)
		if x1 then
			self.zone_flow[zi] = 0
			local base_sign = ((z.vy or 0) >= 0) and 1 or -1
			for i = 1, S.EDGE_FOAM_PER_END * 2 do
				local id = factory.create("#path_dot_factory", vmath.vector3(0, 0, 0.125))
				local p = {
					id = id,
					zone = z,
					zone_i = zi,
					kind = "edge",
					x1 = x1,
					x2 = x2,
					y1 = y1,
					y2 = y2,
					sign = base_sign,
				}
				M.respawn_particle(p, zi, 100 + i)
				self.particle_gos[#self.particle_gos + 1] = id
				self.particles[#self.particles + 1] = p
			end
		end
	end
end

function M.update_current_particles(self, dt)
	local def = S.active_def(self)
	local lv = S.active_level(self)
	local zones = def and def.currents
	if zones then
		self.zone_flow = self.zone_flow or {}
		local t = (lv and lv.time) or self.time or 0
		for zi = 1, math.min(#zones, S.MAX_SHADER_ZONES) do
			local cvy = hazards.zone_vy(t, zones[zi])
			self.zone_flow[zi] = (self.zone_flow[zi] or 0) + cvy * dt
		end
	end
	if not self.particles or #self.particles == 0 then
		return
	end
	local t = (lv and lv.time) or self.time or 0
	for i = 1, #self.particles do
		local p = self.particles[i]
		local cvy = hazards.zone_vy(t, p.zone)
		if cvy > 1e-3 then
			p.sign = 1
		elseif cvy < -1e-3 then
			p.sign = -1
		end
		p.life = p.life + dt
		if p.life >= p.max_life then
			M.respawn_particle(p, p.zone_i, i)
		end
		-- With a period, particles slow as |vy|→0.
		p.y = p.y + cvy * p.speed_mul * dt
		if p.y > p.y2 - 1 then
			p.y = p.y1 + 2
		elseif p.y < p.y1 + 1 then
			p.y = p.y2 - 2
		end
		local sway = math.sin(t * p.sway_freq + p.sway_phase) * p.sway_amp
		local x = p.base_x + sway
		if x < p.x1 + 1 then
			x = p.x1 + 1
		elseif x > p.x2 - 1 then
			x = p.x2 - 1
		end
		local a = M.particle_alpha(p.life, p.max_life)
		local s = 1.2 + p.len * 0.4
		go.set(p.id, "scale", vmath.vector3(s, s, 1))
		go.set_rotation(vmath.quat(), p.id)
		go.set(msg.url(nil, p.id, "sprite"), "tint", vmath.vector4(S.FOAM_TINT.x, S.FOAM_TINT.y, S.FOAM_TINT.z, a * 0.85))
		go.set_position(vmath.vector3(x, p.y, 0.12), p.id)
	end
end

local SCORCH_ANIMS = { hash("scorch1"), hash("scorch2"), hash("scorch3"), hash("scorch4") }
local FLAME_A = { hash("flame_a0"), hash("flame_a1"), hash("flame_a2") }
local FLAME_B = { hash("flame_b0"), hash("flame_b1"), hash("flame_b2") }
local SMOKE_ANIMS = { hash("smoke0"), hash("smoke1"), hash("smoke2") }

return M
