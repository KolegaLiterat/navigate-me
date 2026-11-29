-- Input handling for play / map / pause shortcuts.
local config = require("game.data.config")
local run_logic = require("game.logic.run")
local savegame = require("game.data.savegame")
local S = require("game.view.shared")
local audio = require("game.view.audio")
local map_view = require("game.view.map")
local screens = require("game.client.screens")
local world = require("game.view.world")

local M = {}

local function note_phase_input(self)
	if self.run then
		run_logic.note_phase_input(self.run)
	end
end


function M.handle(self, action_id, action)
	if action and action.pressed then
		audio.post("unlock")
	end
	if self.ui_mode == "menu" or (self.run and self.run.status == "menu") then
		-- Menu navigation lives in hud.gui_script (ui_action).
		return
	end

	if self.run and self.run.status == "brief" then
		-- Any key or click, after the minimum read time. Repeats do not skip the next card.
		if action and action.pressed and not action.repeated then
			local res = run_logic.dismiss_brief(self.run)
			if res == "play" then
				audio.restore_world()
				screens.push_hud(self)
			elseif res == "next" then
				screens.push_brief_ui(self)
			elseif res == "exit" then
				screens.go_to_menu(self, "START")
			end
		end
		return true
	end

	if self.run and (self.run.status == "pause" or self.run.status == "tutorial_done") then
		return
	end

	if self.run and (self.run.status == "map" or self.run.status == "run_over") then
		if action_id == hash("map_toggle") and action.pressed and self.run.status == "map" then
			self.run.status = "playing"
			self._map_built = false
			map_view.clear_map_overlay(self)
			msg.post("hud#gui", "hide_result")
			world.reload_watch_visuals(self)
			return
		elseif action_id == hash("map_close") and action.pressed and self.run.status == "map" then
			self.run.status = "playing"
			self._map_built = false
			map_view.clear_map_overlay(self)
			msg.post("hud#gui", "hide_result")
			world.reload_watch_visuals(self)
			return
		elseif action.pressed and (
			action_id == hash("map_scroll_up")
			or (self.run.status == "map" and action_id == hash("phase_down"))
		) then
			-- Up / left: earlier segments.
			map_view.map_scroll_by(self, -(config.MAP_SCROLL_STEP or 40))
			return
		elseif action.pressed and (
			action_id == hash("map_scroll_down")
			or (self.run.status == "map" and action_id == hash("phase_up"))
		) then
			-- Down / right: later segments.
			map_view.map_scroll_by(self, (config.MAP_SCROLL_STEP or 40))
			return
		elseif action_id == hash("phase_wheel_up") and action.value and action.value ~= 0 then
			map_view.map_scroll_by(self, -(config.MAP_SCROLL_WHEEL or 24))
			return
		elseif action_id == hash("phase_wheel_down") and action.value and action.value ~= 0 then
			map_view.map_scroll_by(self, (config.MAP_SCROLL_WHEEL or 24))
			return
		elseif self.run.status == "run_over" then
			-- MENU / SAVE / AGAIN are handled by the GUI (ui_action); these are shortcuts.
			if action_id == hash("map_save") and action.pressed then
				map_view.save_map_snapshot(self)
				return
			elseif action_id == hash("restart") and action.pressed then
				self._from_best_menu = false
				screens.start_watch(self, (os.time() % 100000) + 1, {})
				return
			elseif action_id == hash("map_toggle") and action.pressed then
				return
			end
			return
		end
	end

	if action_id == hash("phase_up") then
		if action.pressed then
			self.hold_up = true
			note_phase_input(self)
		elseif action.released then
			self.hold_up = false
		end
	elseif action_id == hash("phase_down") then
		if action.pressed then
			self.hold_down = true
			note_phase_input(self)
		elseif action.released then
			self.hold_down = false
		end
	elseif action_id == hash("phase_wheel_up") and action.value and action.value ~= 0 then
		self.phase = S.wrap_phase(self.phase + config.PHASE_WHEEL_STEP)
		note_phase_input(self)
		msg.post("hud#gui", "phase_changed", { phase = self.phase })
	elseif action_id == hash("phase_wheel_down") and action.value and action.value ~= 0 then
		self.phase = S.wrap_phase(self.phase - config.PHASE_WHEEL_STEP)
		note_phase_input(self)
		msg.post("hud#gui", "phase_changed", { phase = self.phase })
	elseif action_id == hash("map_close") and action.pressed then
		if self.run and self.run.status == "playing" and run_logic.open_pause(self.run) then
			self.hold_up = false
			self.hold_down = false
			audio.duck_world()
			self._hud_sent = nil -- force a full HUD push after any other screen
			msg.post("hud#gui", "ui_set", { screen = "pause", reset = true })
		end
	elseif action_id == hash("map_toggle") and action.pressed then
		if self.run and self.run.status == "playing" then
			run_logic.toggle_map(self.run)
			map_view.rebuild_map_overlay(self)
		end
	elseif action_id == hash("restart") and action.pressed then
		if self.run then
			screens.start_watch(self, (os.time() % 100000) + 1, {})
		end
	elseif action_id == hash("level_next") and action.pressed then
		-- Old levels are gone.
		return
	elseif action_id == hash("level_prev") and action.pressed then
		return
	end
end


return M
