-- Orchestrates clearing and reloading world visuals.
local S = require("game.view.shared")
local hazards_view = require("game.view.hazards")
local ship_fx = require("game.view.ship_fx")
local explode = require("game.view.explode")
local map_view = require("game.view.map")
local shader = require("game.view.shader")
local debug_col = require("game.client.debug_col")
local screens -- bound later

local M = {}

function M.bind_screens(mod)
	screens = mod
end

function M.clear_visuals(self)
	ship_fx.clear_path_dots(self)
	hazards_view.clear_hazard_visuals(self)
	debug_col.clear_collision_overlay(self)
	explode.clear_explode_visuals(self)
	if self.ship_go then
		go.delete(self.ship_go)
		self.ship_go = nil
	end
	if self.saved_go then
		go.delete(self.saved_go)
		self.saved_go = nil
	end
	for i = 1, #self.wreck_gos do
		go.delete(self.wreck_gos[i])
	end
	self.wreck_gos = {}
	self.wreck_data = {}
	for i = 1, #self.rock_gos do
		go.delete(self.rock_gos[i])
	end
	self.rock_gos = {}
	self.rock_data = {}
	for i = 1, #(self.pickup_gos or {}) do
		go.delete(self.pickup_gos[i])
	end
	self.pickup_gos = {}
end

function M.reload_watch_visuals(self)
	local perf_t0 = os.clock()
	M._reload_inner(self)
	if self.boot and self.boot.PERF then
		print(string.format("PERF_RELOAD %.0fms", (os.clock() - perf_t0) * 1000))
	end
end

function M._reload_inner(self)
	self._visual_level = self.run and self.run.level or nil
	map_view.clear_map_overlay(self)
	M.clear_visuals(self)
	self.level_def = S.active_def(self)
	map_view.apply_tilemaps(self, self.level_def)
	S.place_masts(self)
	hazards_view.spawn_rocks(self)
	hazards_view.spawn_whirlpools(self)
	hazards_view.spawn_pickups(self)
	hazards_view.spawn_current_zones(self)
	hazards_view.spawn_storm(self)
	local lv = S.active_level(self)
	if lv then
		hazards_view.spawn_wrecks_from_list(self, lv.wrecks)
		if lv.ship and lv.ship.state == "sail" then
			ship_fx.spawn_ship_go(self, lv.ship)
		end
	end
	debug_col.refresh_collision_overlay(self, false)
	self._col_ship_pending = true
	self._col_acc = 0
	shader.push_shader(self, 0, false)
	if screens then
		screens.push_hud(self)
	end
end

return M
