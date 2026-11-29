-- Screen / watch flow helpers (menu, HUD, start_watch).
local config = require("game.data.config")
local savegame = require("game.data.savegame")
local run_logic = require("game.logic.run")
local hull = require("game.logic.hull")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local map_view = require("game.view.map")
local shader = require("game.view.shader")
local ship_fx = require("game.view.ship_fx")
local world -- bound to avoid cycle with world.lua

local M = {}

function M.bind_world(mod)
	world = mod
end

function M.push_ui_menu(self, select_id)
	self._hud_sent = nil -- force a full HUD push after any other screen
	msg.post("hud#gui", "ui_set", {
		screen = "menu",
		has_best = savegame.has_best(),
		select = select_id,
	})
end

function M.push_hud(self)
	if self.ui_mode == "menu" then
		M.push_ui_menu(self)
		return
	end
	if self.run and (self.run.status == "map" or self.run.status == "run_over"
		or self.run.status == "pause" or self.run.status == "brief") then
		self._hud_sent = nil
		return
	end
	if self.run then
		local h = run_logic.hud(self.run)
		local hp_flash = h.hp_flash == true
		local finds = h.finds or 0
		local hint_text = h.hint_text
		local hint_alpha = h.hint_alpha
		-- Skip msg.post when the HUD payload is unchanged (hint_alpha still ticks while visible).
		local prev = self._hud_sent
		if prev
			and prev.segment == h.segment
			and prev.seg_label == h.seg_label
			and prev.seg_num == h.seg_num
			and prev.hp == h.hp
			and prev.hp_max == h.hp_max
			and prev.hp_flash == hp_flash
			and prev.finds == finds
			and prev.hint_text == hint_text
			and prev.hint_alpha == hint_alpha
		then
			return
		end
		local payload = {
			screen = "hud",
			segment = h.segment,
			seg_label = h.seg_label,
			seg_num = h.seg_num,
			hp = h.hp,
			hp_max = h.hp_max,
			hp_flash = hp_flash,
			finds = finds,
			hint_text = hint_text,
			hint_alpha = hint_alpha,
		}
		self._hud_sent = payload
		msg.post("hud#gui", "ui_set", payload)
		return
	end
end

function M.push_brief_ui(self)
	if not self.run then
		return
	end
	local h = run_logic.hud(self.run)
	local b = h.brief or {}
	self._hud_sent = nil -- force a full HUD push after any other screen
	msg.post("hud#gui", "ui_set", {
		screen = "brief",
		segment = h.segment,
		seg_label = h.seg_label,
		seg_num = h.seg_num,
		hp = h.hp,
		hp_max = h.hp_max,
		hp_flash = h.hp_flash == true,
		finds = h.finds or 0,
		hint_text = "",
		line1 = b.line1 or "",
		line2 = b.line2 or "",
		show_press = b.show_press == true,
	})
end

function M.map_layout_opts(self)
	if self.run and self.run.status == "run_over" then
		return {
			top_pad = config.MAP_RUNOVER_TOP_PAD or 48,
			bot_pad = config.MAP_RUNOVER_BOT_PAD or 54,
		}
	end
	return {
		top_pad = config.MAP_TOP_PAD or 48,
		bot_pad = config.MAP_BOT_PAD or 36,
	}
end

function M.push_run_over_ui(self, opts)
	opts = opts or {}
	local best = savegame.load_best()
	local dist = self.run and (self.run.best_segment or 1) or 1
	local prev = best and (best.best_segments or 0) or 0
	local new_best = opts.new_best
	if new_best == nil then
		new_best = self._new_best == true or (not best) or (dist > prev)
	end
	local reach = { 1 }
	if self.run and self.run.ship_reach then
		reach[1] = self.run.ship_reach[1] or dist
	end
	self._hud_sent = nil -- force a full HUD push after any other screen
	msg.post("hud#gui", "ui_set", {
		screen = "run_over",
		segments = dist,
		ship_reach = reach,
		new_best = new_best,
		saved_flash = opts.saved_flash == true,
		has_best = true,
	})
end

function M.maybe_save_best(self)
	if not self.run or self.run._from_best then
		return
	end
	local best = savegame.load_best()
	local dist = self.run.best_segment or 1
	local prev = best and (best.best_segments or 0) or 0
	if dist > prev then
		savegame.save_best(self.run)
		self._new_best = true
	else
		self._new_best = false
	end
end
function M.push_map_banner(self)
	if not self.run or not self._map_banner then
		return
	end
	if self.run.status == "run_over" then
		if not self._best_checked then
			M.maybe_save_best(self)
			self._best_checked = true
		end
		M.push_run_over_ui(self, { new_best = self._new_best or self.boot and self.boot.NEW_BEST })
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
function M.start_watch(self, seed, opts)
	opts = opts or {}
	map_view.clear_map_overlay(self)
	world.clear_visuals(self)
	msg.post("hud#gui", "hide_result")
	self.ui_mode = "play"
	self.level = nil
	self.level_def = nil
	self._map_built = false
	self._map_scroll_inited = false
	self._map_save_path = nil
	self._map_scroll_tested = false
	self._best_checked = false
	self._new_best = opts.new_best == true
	if not seed or seed == 0 then
		seed = (os.time() % 100000) + 1
	end
	self.run = run_logic.new(seed, {
		segment = opts.segment or 1,
		entry_y = opts.entry_y or 135,
		phase = opts.phase or 0,
		finds = opts.finds or 0,
		shift_used = opts.shift_used == true,
		tutorial = opts.tutorial == true,
		tutorial_lesson = opts.tutorial_lesson,
	})
	if opts.hp then
		self.run.hull.hp = opts.hp
	end
	-- FORCE_HIT shots: invulnerable until the forced hit, so a rock does not sink the ship first.
	self._force_hit_done = false
	if self.boot and self.boot.FORCE_HIT and self.run.hull then
		local guard = (tonumber(self.boot.FORCE_HIT) or 1.2) + 0.25
		self.run.hull.invuln = math.max(self.run.hull.invuln or 0, guard)
		if self.run.level and self.run.level.ship then
			self.run.level.ship.invuln = self.run.hull.invuln
		end
	end
	self.phase = opts.phase or 0
	self.time = 0
	self._force_pickup_done = false
	self._ship_hp_vis = nil
	world.reload_watch_visuals(self)
	if self.run and (self.run.status == "brief" or self.run.status == "pause") then
		audio.duck_world()
	else
		audio.restore_world()
	end
	self._force_land_done = false

	local function ensure_visited(n)
		local ey = self.run.segments[1].entry_y
		for i = 1, n do
			if not self.run.segments[i] then
				run_logic.ensure_segment(self.run, i, ey)
			end
			ey = self.run.segments[i].gate_y
			local seen = false
			for vi = 1, #self.run.visited do
				if self.run.visited[vi] == i then
					seen = true
					break
				end
			end
			if not seen then
				self.run.visited[#self.run.visited + 1] = i
			end
		end
		if n > self.run.best_segment then
			self.run.best_segment = n
		end
	end

	local function paint_trail(seg, ship_i, y0, y1, x_end, wobble)
		seg.trails[ship_i] = {}
		local trail = seg.trails[ship_i]
		local steps = 48
		for t = 0, steps do
			local u = t / steps
			local x = config.SHIP_SPAWN_X + ((x_end or config.GATE_X) - config.SHIP_SPAWN_X) * u
			local y = y0 + (y1 - y0) * u + math.sin(u * 6 + ship_i) * (wobble or 8)
			trail[#trail + 1] = { x = x, y = y }
			run_logic.mark_circle(seg.memory, x, y, config.FOG_REVEAL_R or 40)
		end
	end

	-- Map shot: one route plus hit markers.
	if opts.show_map and self.run then
		ensure_visited(2)
		local s1, s2 = self.run.segments[1], self.run.segments[2]
		paint_trail(s1, 1, s1.entry_y, s1.gate_y, config.GATE_X, 6)
		paint_trail(s2, 1, s2.entry_y, s2.gate_y, config.WORLD_WIDTH * 0.62, 10)
		s2.hits = s2.hits or {}
		s2.hits[#s2.hits + 1] = {
			x = config.WORLD_WIDTH * 0.62,
			y = s2.entry_y + (s2.gate_y - s2.entry_y) * 0.62,
			kind = "rock",
		}
		self.run.hull.hp = opts.hp or 6
		self.run.ship_index = 1
		self.run.segment_n = 1
		self.run.voyage_times = { 14.2 }
		self.run.ship_reach = { 2 }
		self.run.status = "map"
		self._map_built = false
	elseif opts.run_over and self.run then
		-- One route of ≥6 segments plus hit markers (shots / end screen).
		local nseg = opts.segments or 6
		if nseg < 3 then
			nseg = 3
		end
		ensure_visited(nseg)
		self.run.ship_reach[1] = nseg
		self.run.voyage_times[1] = 42.0
		local hit_at = { math.max(1, nseg - 3), math.max(2, nseg - 2), math.max(3, nseg - 1), nseg }
		for sn = 1, nseg do
			local seg = self.run.segments[sn]
			local x_end = (sn == nseg) and 180 or config.GATE_X
			paint_trail(seg, 1, seg.entry_y, seg.gate_y, x_end, 8)
		end
		for hi = 1, #hit_at do
			local sn = hit_at[hi]
			local seg = self.run.segments[sn]
			local trail = seg.trails[1]
			local last = trail and trail[#trail]
			if last then
				seg.hits = seg.hits or {}
				seg.hits[#seg.hits + 1] = { x = last.x, y = last.y, kind = "rock" }
			end
		end
		self.run.hull.hp = 0
		self.run.best_segment = nseg
		if opts.map_scroll ~= nil then
			self.run.map_scroll = opts.map_scroll
			self._map_scroll_inited = true
		else
			self.run.map_scroll = 0
			self._map_scroll_inited = false
			self._runover_scroll_ships = true
		end
		self.run.status = "run_over"
		self._map_built = false
	elseif opts.mark_memory and self.run then
		local segs = run_logic.visited_segments(self.run)
		for si = 1, #segs do
			local seg = segs[si]
			paint_trail(seg, 1, seg.entry_y, seg.gate_y, config.GATE_X, 8)
		end
	elseif opts.hp_lineup and self.run then
		-- Damage shot: 5 ships at HP 10/8/6/4/2 (NOFOG, frozen).
		self.run.hull.hp = 2
		world.clear_visuals(self)
		self._lineup_gos = self._lineup_gos or {}
		local hps = { 10, 8, 6, 4, 2 }
		local y = 135
		for i = 1, #hps do
			local x = 48 + (i - 1) * 80
			local fake = { x = x, y = y, color = 1, state = "sail", invuln = 0 }
			local id = factory.create("#ship_factory", vmath.vector3(x, y, 0.33))
			sprite.play_flipbook(msg.url(nil, id, "body"), S.SHIP_ANIMS[1])
			go.set(msg.url(nil, id, "lamp"), "tint", S.LAMP_TINT)
			self.ship_go = id
			ship_fx.sync_ship_damage(self, hps[i])
			self._lineup_gos[#self._lineup_gos + 1] = id
		end
		self.ship_go = self._lineup_gos[#self._lineup_gos]
		self.run.status = "map" -- pauza logiki
		-- No map — the tilemap already provides the black water
		self._map_built = true
		map_view.clear_map_overlay(self)
		map_view.apply_tilemaps(self, self.run.segments[1] and self.run.segments[1].def)
		shader.push_shader(self, 0, false)
		self._hud_sent = nil -- force a full HUD push after any other screen
		msg.post("hud#gui", "ui_set", { screen = "hidden" })
	end
end
function M.go_to_menu(self, select_id)
	map_view.clear_map_overlay(self)
	local seed = (os.time() % 90000) + 1000
	M.start_watch(self, seed, { segment = 1 })
	self.ui_mode = "menu"
	if self.run then
		self.run.status = "menu"
	end
	audio.post("beacons_stop")
	audio.post("ambient_menu")
	world.clear_visuals(self)
	map_view.show_menu_backdrop(self)
	M.push_ui_menu(self, select_id)
end

function M.show_best_run(self)
	local data = savegame.load_best()
	if not data then
		M.push_ui_menu(self)
		return
	end
	map_view.clear_map_overlay(self)
	world.clear_visuals(self)
	self.ui_mode = "play"
	self.run = savegame.inflate_run(data)
	self._map_built = false
	self._map_scroll_inited = false
	self._best_checked = true
	self._new_best = false
	self._from_best_menu = true
	map_view.rebuild_map_overlay(self)
	self._map_built = true
	M.push_run_over_ui(self, { new_best = false })
end

return M
