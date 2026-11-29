local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local collision_draw = require("game.logic.collision_draw")

local M = {}

function M.clear_collision_overlay(self)
	if self.collision_go then
		go.delete(self.collision_go)
		self.collision_go = nil
	end
	-- Keep texture/atlas (the resource path is global; do not create it twice)
end

function M.collision_tex_type()
	if graphics and graphics.TEXTURE_TYPE_2D then
		return graphics.TEXTURE_TYPE_2D
	end
	return resource.TEXTURE_TYPE_2D
end

function M.collision_tex_format()
	if graphics and graphics.TEXTURE_FORMAT_RGBA then
		return graphics.TEXTURE_FORMAT_RGBA
	end
	return resource.TEXTURE_FORMAT_RGBA
end

function M.upload_collision_overlay(self, img)
	local w, h = img.w, img.h
	if not self.collision_tex then
		local tparams = {
			width = w,
			height = h,
			type = M.collision_tex_type(),
			format = M.collision_tex_format(),
		}
		self.collision_tex = resource.create_texture("/__collision_dbg.texturec", tparams)
		self.collision_atlas = resource.create_atlas("/__collision_dbg.texturesetc", {
			texture = self.collision_tex,
			animations = {
				{
					id = "col",
					width = w,
					height = h,
					frame_start = 1,
					frame_end = 2,
				},
			},
			geometries = {
				{
					width = w,
					height = h,
					pivot_x = 0.5,
					pivot_y = 0.5,
					vertices = { 0, h, 0, 0, w, 0, w, h },
					uvs = { 0, h, 0, 0, w, 0, w, h },
					indices = { 0, 1, 2, 0, 2, 3 },
				},
			},
		})
	end
	local buf = buffer.create(w * h, { { name = hash("rgba"), type = buffer.VALUE_TYPE_UINT8, count = 4 } })
	local stream = buffer.get_stream(buf, hash("rgba"))
	local bytes = collision_draw.to_rgba_bytes(img, true)
	for i = 1, #bytes do
		stream[i] = bytes[i]
	end
	resource.set_texture(self.collision_tex, {
		width = w,
		height = h,
		x = 0,
		y = 0,
		type = M.collision_tex_type(),
		format = M.collision_tex_format(),
		num_mip_maps = 1,
	}, buf)
	return self.collision_atlas
end

function M.refresh_collision_overlay(self, with_ship)
	if not (self.boot and self.boot.SHOW_COLLISION) then
		M.clear_collision_overlay(self)
		return
	end
	local def = S.active_def(self)
	local lv = S.active_level(self)
	local ship_pt = nil
	if with_ship then
		local ship = lv and lv.ship
		if ship and ship.state == "sail" then
			ship_pt = { x = ship.x, y = ship.y }
		end
	end
	local wrecks = (lv and lv.wrecks) or {}
	local img = collision_draw.draw(def, wrecks, ship_pt)
	local atlas = M.upload_collision_overlay(self, img)
	if not self.collision_go then
		local id = factory.create(
			"#path_dot_factory",
			vmath.vector3(config.WORLD_WIDTH * 0.5, config.WORLD_HEIGHT * 0.5, 0.55)
		)
		if id then
			self.collision_go = id
		end
	end
	if self.collision_go and atlas then
		local spr = msg.url(nil, self.collision_go, "sprite")
		go.set(spr, "image", atlas)
		sprite.play_flipbook(spr, hash("col"))
		go.set(spr, "size", vmath.vector3(config.WORLD_WIDTH, config.WORLD_HEIGHT, 0))
		go.set(self.collision_go, "scale", vmath.vector3(1, 1, 1))
		go.set(spr, "tint", vmath.vector4(1, 1, 1, 1))
	end
end

return M
