local config = require("game.data.config")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local mapdraw = require("game.logic.mapdraw")
local autotile = require("game.logic.autotile")
local savegame = require("game.data.savegame")
local map = require("game.data.map")
local bot = require("game.logic.bot")
local run_logic = require("game.logic.run")

local screens -- set via M.bind_screens
local M = {}

function M.bind_screens(mod)
	screens = mod
end

function M.clear_menu_backdrop(self)
	if self.menu_bg_go then
		go.delete(self.menu_bg_go)
		self.menu_bg_go = nil
	end
	-- Restore world layers (they were hidden under the blur).
	-- S.LIGHTS_TILEMAP too, or it stays at alpha 0 from show_menu_backdrop.
	if self._menu_hid_world then
		go.set(S.WATER_TILEMAP, "tint", S.water_tint_vec())
		go.set(S.LAND_TILEMAP, "tint", S.night_tint_vec())
		go.set(S.LIGHTS_TILEMAP, "tint", vmath.vector4(1, 1, 1, 1))
		self._menu_hid_world = false
	end
end

function M.clear_map_overlay(self)
	M.clear_menu_backdrop(self)
	for i = 1, #(self.map_gos or {}) do
		go.delete(self.map_gos[i])
	end
	self.map_gos = {}
	self.map_backdrop = nil
	self.map_seg_gos = {}
	self.map_images = {}
	self._map_banner = false
	self._map_layout = nil
	self._map_go_baseline = nil
end

function M.map_tex_type()
	if graphics and graphics.TEXTURE_TYPE_2D then
		return graphics.TEXTURE_TYPE_2D
	end
	return resource.TEXTURE_TYPE_2D
end

function M.map_tex_format()
	if graphics and graphics.TEXTURE_FORMAT_RGBA then
		return graphics.TEXTURE_FORMAT_RGBA
	end
	return resource.TEXTURE_FORMAT_RGBA
end

local function upload_map_atlas(self, seg_n, img)
	self.map_tex_ids = self.map_tex_ids or {}
	self.map_atlas_ids = self.map_atlas_ids or {}
	local w, h = img.w, img.h
	local tex = self.map_tex_ids[seg_n]
	if not tex then
		local tparams = {
			width = w,
			height = h,
			type = M.map_tex_type(),
			format = M.map_tex_format(),
		}
		tex = resource.create_texture(string.format("/__map_seg_%d.texturec", seg_n), tparams)
		self.map_tex_ids[seg_n] = tex
		local atlas = resource.create_atlas(string.format("/__map_seg_%d.texturesetc", seg_n), {
			texture = tex,
			animations = {
				{
					id = "map",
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
		self.map_atlas_ids[seg_n] = atlas
	end
	local buf = buffer.create(w * h, { { name = hash("rgba"), type = buffer.VALUE_TYPE_UINT8, count = 4 } })
	local stream = buffer.get_stream(buf, hash("rgba"))
	local bytes = mapdraw.to_rgba_bytes(img, true) -- flip_y: GPU y=0 at the bottom
	for i = 1, #bytes do
		stream[i] = bytes[i]
	end
	resource.set_texture(tex, {
		width = w,
		height = h,
		x = 0,
		y = 0,
		type = M.map_tex_type(),
		format = M.map_tex_format(),
		num_mip_maps = 1,
	}, buf)
	return self.map_atlas_ids[seg_n]
end

--- Menu backdrop: a low-res map scaled up (chunky blur) at brightness 0.35.
function M.show_menu_backdrop(self)
	M.clear_menu_backdrop(self)
	if not self.run then
		return
	end
	local seg = self.run.segments[self.run.segment_n or 1] or self.run.segments[1]
	if not seg then
		return
	end
	local tw, th = 96, 54
	local mem = run_logic.memory_new()
	for cy = 0, (mem.rows or 1) - 1 do
		for cx = 0, (mem.cols or 1) - 1 do
			mem.seen[cy * 10000 + cx] = true
		end
	end
	local fake = {
		n = seg.n,
		def = seg.def,
		memory = mem,
		trails = seg.trails or {},
		hits = seg.hits or {},
		wrecks = seg.wrecks or {},
	}
	local img = mapdraw.draw_segment(fake, tw, th)
	local atlas = upload_map_atlas(self, 9001, img)
	local id = factory.create("#path_dot_factory", vmath.vector3(
		config.WORLD_WIDTH * 0.5, config.WORLD_HEIGHT * 0.5, 0.9))
	if not id then
		return
	end
	local spr = msg.url(nil, id, "sprite")
	go.set(spr, "image", atlas)
	sprite.play_flipbook(spr, hash("map"))
	go.set(spr, "size", vmath.vector3(tw, th, 0))
	go.set(id, "scale", vmath.vector3(config.WORLD_WIDTH / tw, config.WORLD_HEIGHT / th, 1))
	go.set(spr, "tint", vmath.vector4(0.35, 0.35, 0.38, 1))
	self.menu_bg_go = id
	go.set(S.WATER_TILEMAP, "tint", vmath.vector4(0, 0, 0, 0))
	go.set(S.LAND_TILEMAP, "tint", vmath.vector4(0, 0, 0, 0))
	go.set(S.LIGHTS_TILEMAP, "tint", vmath.vector4(0, 0, 0, 0))
	self._menu_hid_world = true
end

function M.apply_map_scroll(self)
	if not self._map_layout then
		return
	end
	local L = self._map_layout
	local pitch = L.pitch or (L.strip_w + (L.gap or 3))
	-- Move the thumbnails directly (do not depend on set_parent).
	for si, gid in pairs(self.map_seg_gos or {}) do
		if gid then
			local x = L.root_x + (si - 1) * pitch + L.strip_w * 0.5
			local y = L.y0 + L.strip_h * 0.5
			go.set_position(vmath.vector3(x, y, 0.8), gid)
		end
	end
end

function M.map_scroll_by(self, delta)
	if not self.run or not self._map_layout then
		return
	end
	local n = #(run_logic.visited_segments(self.run))
	local L = mapdraw.layout(n, (self.run.map_scroll or 0) + delta, false, screens.map_layout_opts(self))
	self.run.map_scroll = L.scroll
	self._map_layout = L
	-- Scrolling only moves positions — no create/delete.
	M.apply_map_scroll(self)
	if self._map_go_baseline and #self.map_gos ~= self._map_go_baseline then
		print(string.format("ERROR map GO count changed on scroll: %d → %d", self._map_go_baseline, #self.map_gos))
	end
	if self.run.status == "map" then
		local max_s = L.max_scroll or 0
		local frac = (max_s > 0) and ((L.scroll or 0) / max_s) or 0
		local thumb = (max_s > 0) and (config.WORLD_WIDTH / (L.total_w or config.WORLD_WIDTH)) or 1
		self._hud_sent = nil -- force a full HUD push after any other screen
		msg.post("hud#gui", "ui_set", {
			screen = "map",
			scroll_frac = frac,
			scroll_thumb = thumb,
		})
	end
end

function M.rebuild_map_overlay(self)
	if not self.run then
		return
	end
	local segs = run_logic.visited_segments(self.run)
	local n = #segs
	if n < 1 then
		return
	end

	local opts_l = screens.map_layout_opts(self)
	local scroll = self.run.map_scroll or 0
	local prefer_end = false
	if self.run.status == "run_over" and not self._map_scroll_inited then
		if self._runover_scroll_ships then
			-- Start at the earliest wreck (ship 1) so the yellow route stays in frame.
			local min_r = n
			for i = 1, 3 do
				local r = self.run.ship_reach and self.run.ship_reach[i]
				if type(r) == "number" and r < min_r then
					min_r = r
				end
			end
			local L0 = mapdraw.layout(n, 0, false, opts_l)
			scroll = math.max(0, (min_r - 1) * (L0.pitch or 0))
		else
			prefer_end = true
		end
	end
	local L = mapdraw.layout(n, scroll, prefer_end, opts_l)
	self.run.map_scroll = L.scroll
	self._map_scroll_inited = true
	self._map_layout = L

	-- Backdrop once (not a child of the scroller).
	if not self.map_backdrop then
		local id = factory.create("#path_dot_factory", vmath.vector3(
			config.WORLD_WIDTH * 0.5, config.WORLD_HEIGHT * 0.5, 0.77))
		if id then
			go.set(id, "scale", vmath.vector3(
				config.WORLD_WIDTH / S.PATH_DOT_SIZE * 1.1,
				config.WORLD_HEIGHT / S.PATH_DOT_SIZE * 1.1, 1))
			go.set(msg.url(nil, id, "sprite"), "tint", vmath.vector4(0.03, 0.04, 0.07, 1))
			self.map_backdrop = id
			self.map_gos[#self.map_gos + 1] = id
		end
	end

	self.map_seg_gos = self.map_seg_gos or {}
	self.map_images = self.map_images or {}

	local tw = config.MAP_TEX_W or 240
	local th = config.MAP_TEX_H or 135
	local sx = L.strip_w / tw
	local sy = L.strip_h / th

	for si = 1, n do
		local seg = segs[si]
		local img = mapdraw.draw_segment(seg, tw, th)
		self.map_images[si] = img
		local atlas = upload_map_atlas(self, seg.n or si, img)
		local gid = self.map_seg_gos[si]
		if not gid then
			gid = factory.create("#path_dot_factory", vmath.vector3(0, 0, 0.8))
			if gid then
				self.map_seg_gos[si] = gid
				self.map_gos[#self.map_gos + 1] = gid
			end
		end
		if gid then
			local spr = msg.url(nil, gid, "sprite")
			go.set(spr, "image", atlas)
			sprite.play_flipbook(spr, hash("map"))
			-- SIZE_MODE_MANUAL: size = texture, scale = fit to the bar.
			go.set(spr, "size", vmath.vector3(tw, th, 0))
			go.set(gid, "scale", vmath.vector3(sx, sy, 1))
			go.set(spr, "tint", vmath.vector4(1, 1, 1, 1))
		end
	end

	M.apply_map_scroll(self)
	self._map_banner = true
	self._map_go_baseline = #self.map_gos

	-- Acceptance check: 50 scrolls must not change the GO count; seg1's position must move.
	if self.boot and self.boot.MAP_SCROLL_TEST and not self._map_scroll_tested then
		local before = #self.map_gos
		local x0 = self.map_seg_gos[1] and go.get_position(self.map_seg_gos[1]).x or 0
		for _ = 1, 50 do
			M.map_scroll_by(self, (config.MAP_SCROLL_STEP or 40))
			M.map_scroll_by(self, -(config.MAP_SCROLL_STEP or 40))
		end
		local after = #self.map_gos
		M.map_scroll_by(self, (config.MAP_SCROLL_STEP or 40))
		local x1 = self.map_seg_gos[1] and go.get_position(self.map_seg_gos[1]).x or 0
		print(string.format("map_scroll_test GO before=%d after=%d dx=%.1f", before, after, x1 - x0))
		if before ~= after then
			print("ERROR map_scroll_test GO count changed")
		end
		if math.abs(x1 - x0) < 1 then
			print("ERROR map_scroll_test position did not move")
		end
		self._map_scroll_tested = true
	end
end

function M.save_map_snapshot(self)
	if not self.run or self.run.status ~= "run_over" then
		return
	end
	local images = self.map_images
	if not images or #images < 1 then
		M.rebuild_map_overlay(self)
		images = self.map_images
	end
	if not images or #images < 1 then
		return
	end
	local banner = string.format("DISTANCE %d  SEED %d", self.run.best_segment or 1, self.run.seed or 0)
	-- encode_ppm draws digits only — banner digits for DISTANCE/SEED stay in their own field
	local digits = string.format("%d %d", self.run.best_segment or 1, self.run.seed or 0)
	local composed = mapdraw.compose_route(images, digits)
	-- Upscale for viewing (nearest), capped so long runs stay a sane file size.
	local k = math.max(1, math.min(4, math.floor(8000 / math.max(1, composed.w))))
	if k > 1 then
		local big = { w = composed.w * k, h = composed.h * k, pixels = {} }
		local src, dst = composed.pixels, big.pixels
		for y = 0, big.h - 1 do
			local sy = math.floor(y / k) * composed.w
			local row = y * big.w
			for x = 0, big.w - 1 do
				dst[row + x + 1] = src[sy + math.floor(x / k) + 1]
			end
		end
		composed = big
	end
	local png = mapdraw.encode_png(composed)
	local name = string.format("navigate-me_map_%d_%d.png", self.run.seed or 0, self.run.best_segment or 1)
	local shown
	if sys.get_sys_info().system_name == "HTML5" then
		-- Browser: hand the PNG to the page as a normal download.
		local js = "(function(){var a=document.createElement('a');a.href='data:image/png;base64,"
			.. mapdraw.base64(png) .. "';a.download='" .. name .. "';document.body.appendChild(a);a.click();a.remove();})()"
		html5.run(js)
		shown = "Downloaded: " .. name
	else
		-- Desktop: the player's Desktop folder, else the game's save folder.
		local home = os.getenv("HOME") or os.getenv("USERPROFILE")
		local candidates = {}
		if home then
			candidates[#candidates + 1] = home .. "/Desktop/" .. name
		end
		candidates[#candidates + 1] = sys.get_save_file("navigate-me", name)
		local path
		for i = 1, #candidates do
			local f = io.open(candidates[i], "wb")
			if f then
				f:write(png)
				f:close()
				path = candidates[i]
				break
			end
		end
		if not path then
			print("ERROR save_map_snapshot: no writable folder")
			return
		end
		self._map_save_path = path
		print("map saved: " .. path)
		shown = path
		if home and shown:sub(1, #home) == home then
			shown = "~" .. shown:sub(#home + 1)
		end
		shown = "Saved: " .. shown
	end
	msg.post("hud#gui", "ui_saved", { path = shown })
	screens.push_run_over_ui(self, { saved_flash = true, new_best = self._new_best })
end

function M.push_map_banner(self)
	if not self.run or not self._map_banner then
		return
	end
	if self.run.status == "run_over" then
		if not self._best_checked then
			screens.maybe_save_best(self)
			self._best_checked = true
		end
		screens.push_run_over_ui(self, { new_best = self._new_best or self.boot and self.boot.NEW_BEST })
	elseif self.run.status == "map" then
		local L = self._map_layout
		local max_s = L and L.max_scroll or 0
		local frac = (max_s > 0) and ((L.scroll or 0) / max_s) or 0
		local thumb = (max_s > 0) and (config.WORLD_WIDTH / (L.total_w or config.WORLD_WIDTH)) or 1
		self._hud_sent = nil -- force a full HUD push after any other screen
		msg.post("hud#gui", "ui_set", {
			screen = "map",
			scroll_frac = frac,
			scroll_thumb = thumb,
		})
	end
end

function M.apply_tilemaps(self, def)
	local land_grid = (def and def.land) or map.LAND
	local mode = (def and def.land) and "watch" or "port"
	local loc = self.boot and self.boot.LIGHT_OFF_CHANCE
	local opts = {
		mode = mode,
		light_off_chance = (loc ~= nil) and loc or (config.BLD_LIGHT_OFF_CHANCE or 0.4),
	}
	if mode == "watch" then
		local seed = def.tree_seed or ((def.seed or 1) + (def.segment_n or 1) * 17)
		opts.rng = bot.rng_new(seed)
		opts.tree_count = config.GEN_TREE_COUNT or 2
		opts.deco_chars = def.deco_chars
	end
	local water_t, land_t, deco_t, lights_t = autotile.build_layers(land_grid, opts)
	local cols = autotile.COLS or map.COLS
	local rows = autotile.ROWS or map.ROWS
	local n_lights = 0
	-- tilemap.set_tile is 1-based (the .tilemap file is 0-based).
	for y = 0, rows - 1 do
		for x = 0, cols - 1 do
			local lx, ly = x + 1, y + 1
			tilemap.set_tile(S.WATER_TILEMAP, "water", lx, ly, autotile.to_set_tile(water_t[y + 1][x + 1]))
			tilemap.set_tile(S.LAND_TILEMAP, "land", lx, ly, autotile.to_set_tile(land_t[y + 1][x + 1]))
			tilemap.set_tile(S.LAND_TILEMAP, "deco", lx, ly, autotile.to_set_tile(deco_t[y + 1][x + 1]))
			local lt = lights_t[y + 1][x + 1]
			if self.boot and self.boot.DEBUG_LIGHTS_FILL then
				lt = autotile.HOUSE
			end
			if lt then
				n_lights = n_lights + 1
			end
			tilemap.set_tile(S.LIGHTS_TILEMAP, "lights", lx, ly, autotile.to_set_tile(lt))
		end
	end
	self._tiles_mode = mode
end

return M
