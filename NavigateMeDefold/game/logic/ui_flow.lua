-- Tutorial cards, the pause menu, and the run key-hint fade.
-- Pure data: no engine calls. The game owns when to tick and draw.

local config = require("game.data.config")
local text = require("game.data.tutorial_text")

local M = {}

M.RUN_HINT = "A / D OR SCROLL  /  TAB MAP  /  ESC MENU"
M.PAUSE_ITEMS = { "RESUME", "SETTINGS", "QUIT TO MENU" }

local function copy_items(src)
	local items = {}
	for i = 1, #(src or {}) do
		items[i] = src[i]
	end
	return items
end

function M.lesson_brief(lesson_n)
	return {
		kind = "lesson",
		lesson = lesson_n,
		items = copy_items(text.lesson(lesson_n)),
		index = 1,
		t = 0,
		ready = false,
	}
end

function M.done_brief()
	return {
		kind = "done",
		items = { text.done },
		index = 1,
		t = 0,
		ready = false,
	}
end

function M.tick_brief(brief, dt)
	if not brief then
		return
	end
	brief.t = (brief.t or 0) + (dt or 0)
	if brief.t >= (config.TUTORIAL_MSG_MIN_S or 0.8) then
		brief.ready = true
	end
end

function M.dismiss_brief(brief)
	if not brief or not brief.ready then
		return "wait"
	end
	if brief.index < #brief.items then
		brief.index = brief.index + 1
		brief.t = 0
		brief.ready = false
		return "next"
	end
	if brief.kind == "done" then
		return "exit"
	end
	return "play"
end

function M.brief_view(brief)
	if not brief then
		return nil
	end
	local item = brief.items[brief.index] or {}
	local lines = item.lines or {}
	return {
		id = item.id,
		line1 = lines[1] or "",
		line2 = lines[2] or "",
		show_press = brief.ready == true,
		ready = brief.ready == true,
		kind = brief.kind,
		index = brief.index,
		count = #brief.items,
	}
end

function M.new_pause()
	return { sel = 1 }
end

function M.pause_move(state, dir)
	local n = #M.PAUSE_ITEMS
	state.sel = (state.sel or 1) + (dir or 0)
	if state.sel < 1 then
		state.sel = n
	elseif state.sel > n then
		state.sel = 1
	end
	return state.sel
end

function M.pause_choice(state)
	return M.PAUSE_ITEMS[(state and state.sel) or 1]
end

function M.screen_hint(screen)
	if screen == "map" then
		return "ARROWS SCROLL  /  TAB OR ESC CLOSE"
	elseif screen == "pause" then
		return "UP DOWN SELECT  /  ENTER  /  ESC RESUME"
	elseif screen == "settings" then
		return "ARROWS CHANGE  /  M MUSIC  /  ESC BACK"
	elseif screen == "credits" then
		return "ESC BACK"
	elseif screen == "run_over" then
		return "A / D SELECT  /  ENTER  /  S SAVE"
	elseif screen == "brief" then
		return text.press_any
	end
	return nil
end

function M.new_hint()
	return { t = 0, steered = false, alpha = 1 }
end

function M.note_steer(hint)
	if hint then
		hint.steered = true
	end
end

function M.reset_hint(hint)
	if not hint then
		return
	end
	hint.t = 0
	hint.steered = false
	hint.fade_from = nil
	hint.alpha = 1
end

function M.tick_hint(hint, dt)
	if not hint then
		return 1
	end
	local step = dt or 0
	hint.t = (hint.t or 0) + step
	local show_s = config.RUN_HINT_SHOW_S or 3.5
	local low = config.RUN_HINT_LOW_A or 0.35
	local fade_s = config.RUN_HINT_FADE_S or 0.45
	if fade_s < 0.0001 then
		fade_s = 0.0001
	end
	local should = hint.steered or hint.t >= show_s
	if not should then
		hint.alpha = 1
		hint.fade_from = nil
		return hint.alpha
	end
	if not hint.fade_from then
		-- This frame counts, so the fade is visible on the steer that caused it.
		hint.fade_from = hint.t - step
	end
	local u = (hint.t - hint.fade_from) / fade_s
	if u < 0 then
		u = 0
	elseif u > 1 then
		u = 1
	end
	hint.alpha = 1 + (low - 1) * u
	return hint.alpha
end

return M
