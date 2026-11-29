local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")

local EXPLODE_Z = 0.36 -- above the fog (0.3), with the lights and rain
local DEBRIS_ANIMS = {
	hash("debris0"), hash("debris1"), hash("debris2"), hash("debris3"),
	hash("debris4"), hash("debris5"), hash("debris6"), hash("debris7"),
}
local RING_ANIMS = { hash("ring0"), hash("ring1"), hash("ring2") }
local SMOKE_PUFF = { hash("smoke0"), hash("smoke1"), hash("smoke2") }
local FLASH_ANIMS = { hash("flash0"), hash("flash1") }

local function hash01(a, b)
	local s = (a * 1664525 + b * 1013904223) % 2147483647
	if s < 0 then
		s = -s
	end
	return (s % 10000) / 10000
end

local M = {}

function M.clear_explode_visuals(self)
	local fx = self.explode_fx
	if not fx then
		return
	end
	if fx.flash_id then
		go.delete(fx.flash_id)
	end
	if fx.ring_id then
		go.delete(fx.ring_id)
	end
	if fx.smoke_id then
		go.delete(fx.smoke_id)
	end
	for i = 1, #(fx.debris or {}) do
		local d = fx.debris[i]
		if d and d.id then
			go.delete(d.id)
		end
	end
	self.explode_fx = nil
end

function M.start_ship_explode(self, x, y)
	local already = self.explode_fx ~= nil
	M.clear_explode_visuals(self)
	if not already then
		audio.play("ship_explode")
	end
	if self.ship_go then
		go.delete(self.ship_go)
		self.ship_go = nil
	end
	local n = config.EXPLODE_DEBRIS_N or 8
	if n < 6 then
		n = 6
	elseif n > 10 then
		n = 10
	end
	local fx = {
		t = 0,
		x = x,
		y = y,
		debris = {},
	}
	local fscale = config.EXPLODE_FLASH_SCALE or 2.4
	local flash_id = factory.create("#vfx_flash_factory", vmath.vector3(x, y, EXPLODE_Z))
	sprite.play_flipbook(msg.url(nil, flash_id, "sprite"), FLASH_ANIMS[1])
	go.set(msg.url(nil, flash_id, "sprite"), "tint", vmath.vector4(1, 0.92, 0.55, 1))
	go.set(flash_id, "scale", vmath.vector3(fscale, fscale, 1))
	fx.flash_id = flash_id
	fx.flash_frame = 0
	fx.flash_scale = fscale

	local ring_id = factory.create("#vfx_bit_factory", vmath.vector3(x, y, EXPLODE_Z - 0.02))
	sprite.play_flipbook(msg.url(nil, ring_id, "sprite"), RING_ANIMS[1])
	go.set(msg.url(nil, ring_id, "sprite"), "tint", vmath.vector4(0.55, 0.85, 0.95, 0.95))
	go.set(ring_id, "scale", vmath.vector3(1.4, 1.4, 1))
	fx.ring_id = ring_id
	fx.ring_frame = 0

	local smoke_id = factory.create("#vfx_bit_factory", vmath.vector3(x, y + 2, EXPLODE_Z - 0.01))
	sprite.play_flipbook(msg.url(nil, smoke_id, "sprite"), SMOKE_PUFF[1])
	go.set(msg.url(nil, smoke_id, "sprite"), "tint", vmath.vector4(0.7, 0.72, 0.78, 0.95))
	go.set(smoke_id, "scale", vmath.vector3(1.5, 1.5, 1))
	fx.smoke_id = smoke_id
	fx.smoke_frame = 0

	for i = 1, n do
		local ang = (i - 0.5) / n * S.TWO_PI + hash01(i, 25) * 0.4
		local spd = 34 + hash01(i, 7) * 42
		local id = factory.create("#vfx_bit_factory", vmath.vector3(x, y, EXPLODE_Z))
		sprite.play_flipbook(msg.url(nil, id, "sprite"), DEBRIS_ANIMS[((i - 1) % #DEBRIS_ANIMS) + 1])
		go.set(id, "scale", vmath.vector3(1.5, 1.5, 1))
		fx.debris[#fx.debris + 1] = {
			id = id,
			x = x,
			y = y,
			vx = math.cos(ang) * spd,
			vy = math.sin(ang) * spd + 22,
			rot = hash01(i, 11) * S.TWO_PI,
			spin = (hash01(i, 13) - 0.5) * 10,
		}
	end
	self.explode_fx = fx
end

function M.update_explode_visuals(self, dt)
	local fx = self.explode_fx
	if not fx then
		return
	end
	fx.t = (fx.t or 0) + dt
	local flash_dur = config.EXPLODE_FLASH or 0.1
	if fx.flash_id then
		local fs = fx.flash_scale or (config.EXPLODE_FLASH_SCALE or 2.4)
		if fx.t < flash_dur * 0.45 then
			if fx.flash_frame ~= 0 then
				fx.flash_frame = 0
				sprite.play_flipbook(msg.url(nil, fx.flash_id, "sprite"), FLASH_ANIMS[1])
			end
			go.set(fx.flash_id, "scale", vmath.vector3(fs, fs, 1))
		elseif fx.t < flash_dur then
			if fx.flash_frame ~= 1 then
				fx.flash_frame = 1
				sprite.play_flipbook(msg.url(nil, fx.flash_id, "sprite"), FLASH_ANIMS[2])
				go.set(msg.url(nil, fx.flash_id, "sprite"), "tint", vmath.vector4(1, 0.75, 0.35, 0.85))
			end
			go.set(fx.flash_id, "scale", vmath.vector3(fs * 0.7, fs * 0.7, 1))
		else
			go.delete(fx.flash_id)
			fx.flash_id = nil
		end
	end

	local ring_dt = config.EXPLODE_RING_FRAME or 0.18
	if fx.ring_id then
		local fi = math.min(2, math.floor(fx.t / ring_dt))
		if fi ~= fx.ring_frame then
			fx.ring_frame = fi
			sprite.play_flipbook(msg.url(nil, fx.ring_id, "sprite"), RING_ANIMS[fi + 1])
		end
		local a = math.max(0, 1 - fx.t / (ring_dt * 3.2))
		go.set(msg.url(nil, fx.ring_id, "sprite"), "tint", vmath.vector4(0.55, 0.85, 0.95, a))
		go.set(fx.ring_id, "scale", vmath.vector3(1 + fi * 0.35, 1 + fi * 0.35, 1))
		if a <= 0.02 then
			go.delete(fx.ring_id)
			fx.ring_id = nil
		end
	end

	if fx.smoke_id then
		local fi = math.min(2, math.floor(fx.t / 0.22))
		if fi ~= fx.smoke_frame then
			fx.smoke_frame = fi
			sprite.play_flipbook(msg.url(nil, fx.smoke_id, "sprite"), SMOKE_PUFF[fi + 1])
		end
		local sy = fx.y + 2 + fx.t * 10
		go.set_position(vmath.vector3(fx.x, sy, EXPLODE_Z - 0.01), fx.smoke_id)
		local a = math.max(0, 0.95 - fx.t * 0.7)
		go.set(msg.url(nil, fx.smoke_id, "sprite"), "tint", vmath.vector4(0.7, 0.72, 0.78, a))
		go.set(fx.smoke_id, "scale", vmath.vector3(1 + fx.t * 0.8, 1 + fx.t * 0.8, 1))
		if a <= 0.02 then
			go.delete(fx.smoke_id)
			fx.smoke_id = nil
		end
	end

	local grav = 48
	local dur = config.EXPLODE_DUR or 1.5
	for i = 1, #(fx.debris or {}) do
		local d = fx.debris[i]
		if d and d.id then
			d.vy = d.vy - grav * dt
			d.x = d.x + d.vx * dt
			d.y = d.y + d.vy * dt
			-- Fall toward the water, not deep under it
			if d.y < fx.y - 14 then
				d.y = fx.y - 14
				d.vx = d.vx * 0.85
				d.vy = 0
			end
			d.rot = d.rot + d.spin * dt
			local life = 1
			if fx.t > dur * 0.55 then
				life = math.max(0.15, 1 - (fx.t - dur * 0.55) / (dur * 0.45))
			end
			go.set_position(vmath.vector3(d.x, d.y, EXPLODE_Z), d.id)
			go.set_rotation(vmath.quat_rotation_z(d.rot), d.id)
			go.set(msg.url(nil, d.id, "sprite"), "tint", vmath.vector4(1, 1, 1, life))
		end
	end
end

return M
