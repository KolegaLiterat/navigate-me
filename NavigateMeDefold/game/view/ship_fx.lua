local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local level_logic = require("game.logic.level")
local ship_logic = require("game.logic.ship")
local fog = require("game.logic.fog")
local hazards = require("game.logic.hazards")
local wave = require("game.logic.wave")
local hull = require("game.logic.hull")

local SCORCH_ANIMS = { hash("scorch1"), hash("scorch2"), hash("scorch3"), hash("scorch4") }
local FLAME_A = { hash("flame_a0"), hash("flame_a1"), hash("flame_a2") }
local FLAME_B = { hash("flame_b0"), hash("flame_b1"), hash("flame_b2") }
local SMOKE_ANIMS = { hash("smoke0"), hash("smoke1"), hash("smoke2") }

local M = {}

function M.clear_path_dots(self)
	local gos = self.path_gos
	if not gos then
		self.path_gos = {}
		return
	end
	for i = 1, #gos do
		go.delete(gos[i])
		gos[i] = nil
	end
end
function M.set_sprite_enabled(url, on)
	local ok, err = pcall(function()
		msg.post(url, on and "enable" or "disable")
	end)
	if not ok then
		-- fallback: transparent
		pcall(function()
			go.set(url, "tint", on and vmath.vector4(1, 1, 1, 1) or vmath.vector4(1, 1, 1, 0))
		end)
	end
end

function M.sync_ship_damage(self, hp)
	if not self.ship_go then
		return
	end
	local id = self.ship_go
	local tier = hull.damage_tier(hp)
	local scorch_url = msg.url(nil, id, "scorch")
	if tier <= 0 then
		M.set_sprite_enabled(scorch_url, false)
	else
		M.set_sprite_enabled(scorch_url, true)
		sprite.play_flipbook(scorch_url, SCORCH_ANIMS[math.min(4, tier)])
	end
	local fa = msg.url(nil, id, "flame_a")
	local fb = msg.url(nil, id, "flame_b")
	local sm = msg.url(nil, id, "smoke")
	M.set_sprite_enabled(fa, hull.has_flame1(hp))
	M.set_sprite_enabled(fb, hull.has_flame2(hp))
	M.set_sprite_enabled(sm, hull.has_smoke(hp))
end

function M.tick_ship_damage_fx(self, dt)
	if not self.ship_go then
		return
	end
	local hp = self.run and self.run.hull and self.run.hull.hp or (config.SHIP_HP or 10)
	self._dmg_fx_t = (self._dmg_fx_t or 0) + dt
	local frame = math.floor(self._dmg_fx_t * 8) % 3
	local id = self.ship_go
	if hull.has_flame1(hp) then
		sprite.play_flipbook(msg.url(nil, id, "flame_a"), FLAME_A[frame + 1])
	end
	if hull.has_flame2(hp) then
		sprite.play_flipbook(msg.url(nil, id, "flame_b"), FLAME_B[frame + 1])
	end
	if hull.has_smoke(hp) then
		sprite.play_flipbook(msg.url(nil, id, "smoke"), SMOKE_ANIMS[frame + 1])
		-- Light smoke rise
		local oy = 5 + (frame % 3)
		go.set(msg.url(nil, id, "smoke"), "position", vmath.vector3(0, oy, 0.15))
	end
end

function M.spawn_ship_go(self, ship)
	if self.ship_go then
		go.delete(self.ship_go)
		self.ship_go = nil
	end
	if self.saved_go then
		go.delete(self.saved_go)
		self.saved_go = nil
	end
	local anim = S.SHIP_ANIMS[ship.color] or S.SHIP_ANIMS[1]
	local id = factory.create("#ship_factory", vmath.vector3(ship.x, ship.y, 0.33))
	sprite.play_flipbook(msg.url(nil, id, "body"), anim)
	go.set(msg.url(nil, id, "lamp"), "tint", S.LAMP_TINT)
	-- no rotation: the tile already points bow-right
	self.ship_go = id
	local hp = self.run and self.run.hull and self.run.hull.hp or (config.SHIP_HP or 10)
	M.sync_ship_damage(self, hp)
	return id
end

function M.update_path_dots(self, ship)
	if not ship or ship.state ~= "sail" then
		M.clear_path_dots(self)
		return
	end
	local lv = S.active_level(self)
	if not lv then
		M.clear_path_dots(self)
		return
	end
	local def = lv.def or S.active_def(self)
	local emitters = level_logic.emitters_from_phase(self.phase, def)
	local rocks = (def and def.rocks) or {}
	local wrecks = lv.wrecks or {}
	local t0 = lv.time or 0
	-- Sample fog trail once per frame; predict used to re-sample every step.
	local fog_opts = nil
	if lv.fog and lv.def and lv.def.fog then
		local raw = fog.sample_trail(lv.fog.trail, lv.def.fog, lv.fog.reveal_fade, S.MAX_FOG_TRAIL)
		local samples = {}
		for i = 1, #raw do
			local p = raw[i]
			samples[i] = { x = p.x, y = p.y, r = p.r }
		end
		fog_opts = {
			trail = lv.fog.trail,
			reveal_fade = lv.fog.reveal_fade,
			fog_rects = lv.def.fog,
			ship = lv.fog.ship,
			samples = samples,
		}
	end
	local points = ship_logic.predict(ship, emitters, config.WAVE_K, {
		duration = config.PREDICT_DURATION,
		spacing = config.PREDICT_SPACING,
		dt = 1 / 30,
		def = def,
		t0 = t0,
		in_channel_fn = function(x, y)
			return level_logic.in_passage(x, y, def)
		end,
		fog_stop_fn = fog_opts and function(x, y)
			return fog.is_covered(x, y, lv.def.fog, fog_opts)
		end or nil,
		hit_fn = function(x, y)
			if lv.fog and not level_logic.obstacle_visible(lv, x, y) then
				return false
			end
			return S.hit_obstacle(x, y, rocks, wrecks, def)
		end,
		core_fn = function(x, y)
			if lv.fog and not level_logic.obstacle_visible(lv, x, y) then
				return false
			end
			return hazards.in_core(x, y, def)
		end,
	})
	local gos = self.path_gos
	if not gos then
		gos = {}
		self.path_gos = gos
	end
	local n = 0
	local max_n = math.min(#points, S.PATH_MAX)
	for i = 1, max_n do
		local p = points[i]
		n = n + 1
		local id = gos[n]
		if id then
			go.set_position(vmath.vector3(p.x, p.y, 0.34), id)
		else
			id = factory.create("#path_dot_factory", vmath.vector3(p.x, p.y, 0.34))
			gos[n] = id
		end
		local tint = p.hit and S.PATH_HIT_TINT or S.PATH_OK_TINT
		go.set(msg.url(nil, id, "sprite"), "tint", tint)
		if p.hit or p.fog then
			break
		end
	end
	for i = n + 1, #gos do
		go.delete(gos[i])
		gos[i] = nil
	end
end

local EXPLODE_Z = 0.36 -- above the fog (0.3), with the lights and rain
local DEBRIS_ANIMS = {
	hash("debris0"), hash("debris1"), hash("debris2"), hash("debris3"),
	hash("debris4"), hash("debris5"), hash("debris6"), hash("debris7"),
}
local RING_ANIMS = { hash("ring0"), hash("ring1"), hash("ring2") }
local SMOKE_PUFF = { hash("smoke0"), hash("smoke1"), hash("smoke2") }
local FLASH_ANIMS = { hash("flash0"), hash("flash1") }

function M.update_ship_visual(self, ship, dt)
	if not ship then
		return
	end
	if ship.state == "sail" and self.ship_go then
		go.set_position(vmath.vector3(ship.x, ship.y, 0.33), self.ship_go)
		local tint = S.NORMAL_TINT
		local inv = ship.invuln or 0
		if inv > 0 then
			-- Blink while invulnerable
			local blink = (math.floor(inv * 10) % 2 == 0)
			tint = blink and vmath.vector4(1, 1, 1, 0.35) or S.NORMAL_TINT
		end
		-- Tow: a short flash of the whole hull
		if self.run and self.run.hull and (self.run.hull.tow_flash or 0) > 0 then
			tint = vmath.vector4(1, 0.85, 0.55, 0.7)
		end
		go.set(msg.url(nil, self.ship_go, "body"), "tint", tint)
		local hp = self.run and self.run.hull and self.run.hull.hp
		if hp ~= nil then
			if self._ship_hp_vis ~= hp then
				self._ship_hp_vis = hp
				M.sync_ship_damage(self, hp)
			end
			M.tick_ship_damage_fx(self, dt)
		end
	elseif ship.state == "wreck" then
		-- The ship disappears on the first explosion frame (start_ship_explode).
	elseif ship.state == "saved" then
		local go_id = self.ship_go or self.saved_go
		if go_id then
			self.saved_go = go_id
			self.ship_go = nil
			ship.timer = ship.timer + dt
			local flash = math.min(1, ship.timer / config.SAVED_FLASH)
			go.set(msg.url(nil, go_id, "body"), "tint", vmath.lerp(flash, S.SAVED_TINT, vmath.vector4(1, 1, 1, 0)))
			if ship.timer >= config.SAVED_FLASH then
				go.delete(go_id)
				self.saved_go = nil
			end
		end
	end
end


return M
