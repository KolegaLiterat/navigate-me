-- Tutorial cards, pause menu, and the run key hint.

local config = require("game.data.config")
local text = require("game.data.tutorial_text")
local ui_flow = require("game.logic.ui_flow")
local run_logic = require("game.logic.run")

local function no_dot(s)
	assert(not tostring(s):find("·", 1, true), "separator must be / : " .. tostring(s))
end

-- Copy: one card per mechanic the three lessons actually show, two sentences max.
do
	local ids = {}
	for lesson = 1, 3 do
		local cards = text.lesson(lesson)
		assert(cards and #cards >= 1, "lesson " .. lesson)
		for i = 1, #cards do
			local lines = cards[i].lines
			assert(#lines >= 1 and #lines <= 2, cards[i].id)
			for L = 1, #lines do
				assert(#lines[L] > 0 and #lines[L] <= 26, lines[L])
				no_dot(lines[L])
			end
			ids[cards[i].id] = true
		end
	end
	assert(ids.beam and ids.steer and ids.rock and ids.heart and ids.whirl and ids.current)
	assert(text.done.lines[1] == "You can start the game!")
	assert(#text.done.lines <= 2)
	no_dot(text.done.lines[1])
	no_dot(text.done.lines[2])
	assert(text.press_any == "PRESS ANY KEY")
end
print("tutorial text OK")

-- Card stays locked until TUTORIAL_MSG_MIN_S, then advances, then releases play.
do
	local b = ui_flow.lesson_brief(1)
	assert(b.kind == "lesson")
	assert(#b.items == 2)
	ui_flow.tick_brief(b, (config.TUTORIAL_MSG_MIN_S or 0.8) - 0.05)
	assert(ui_flow.dismiss_brief(b) == "wait")
	assert(ui_flow.brief_view(b).show_press == false)
	ui_flow.tick_brief(b, 0.1)
	local view = ui_flow.brief_view(b)
	assert(view.ready and view.show_press)
	assert(view.line1:find("beam", 1, true))
	assert(ui_flow.dismiss_brief(b) == "next")
	assert(ui_flow.brief_view(b).show_press == false)
	assert(ui_flow.brief_view(b).id == "steer")
	ui_flow.tick_brief(b, config.TUTORIAL_MSG_MIN_S or 0.8)
	assert(ui_flow.dismiss_brief(b) == "play")
end
print("tutorial card lock OK")

-- The last lesson ends on the done card. Dismiss does not start a run.
do
	local b = ui_flow.done_brief()
	ui_flow.tick_brief(b, 0.1)
	assert(ui_flow.dismiss_brief(b) == "wait")
	ui_flow.tick_brief(b, config.TUTORIAL_MSG_MIN_S or 0.8)
	assert(ui_flow.brief_view(b).line1 == "You can start the game!")
	assert(ui_flow.dismiss_brief(b) == "exit")
end
print("tutorial done card OK")

-- Pause wraps, and the choice names match the panel.
do
	local p = ui_flow.new_pause()
	assert(ui_flow.pause_choice(p) == "RESUME")
	ui_flow.pause_move(p, 1)
	assert(ui_flow.pause_choice(p) == "SETTINGS")
	ui_flow.pause_move(p, 1)
	assert(ui_flow.pause_choice(p) == "QUIT TO MENU")
	ui_flow.pause_move(p, 1)
	assert(ui_flow.pause_choice(p) == "RESUME")
	ui_flow.pause_move(p, -1)
	assert(ui_flow.pause_choice(p) == "QUIT TO MENU")
end
print("pause menu OK")

-- Key lines: slash separator, no music hint on the run or the map, M stays in settings.
do
	no_dot(ui_flow.RUN_HINT)
	assert(ui_flow.RUN_HINT:find("A / D OR SCROLL", 1, true))
	assert(ui_flow.RUN_HINT:find("TAB MAP", 1, true))
	assert(ui_flow.RUN_HINT:find("ESC MENU", 1, true))
	assert(not ui_flow.RUN_HINT:find("MUSIC", 1, true))
	local map_h = ui_flow.screen_hint("map")
	no_dot(map_h)
	assert(map_h:find("TAB", 1, true))
	assert(not map_h:find("MUSIC", 1, true))
	assert(ui_flow.screen_hint("settings"):find("M MUSIC", 1, true))
	assert(ui_flow.screen_hint("pause"):find("ESC", 1, true))
	assert(ui_flow.screen_hint("brief") == "PRESS ANY KEY")
	no_dot(ui_flow.screen_hint("run_over"))
	no_dot(ui_flow.screen_hint("credits"))
end
print("key hints OK")

-- Full alpha for the opening, then fade after the first steer or after the window.
do
	local h = ui_flow.new_hint()
	ui_flow.tick_hint(h, 0.4)
	assert(h.alpha == 1)
	ui_flow.note_steer(h)
	ui_flow.tick_hint(h, 0.01)
	assert(h.alpha < 1)
	ui_flow.tick_hint(h, 5)
	local low = config.RUN_HINT_LOW_A or 0.35
	assert(math.abs(h.alpha - low) < 0.001)

	local h2 = ui_flow.new_hint()
	ui_flow.tick_hint(h2, (config.RUN_HINT_SHOW_S or 3.5) - 0.05)
	assert(h2.alpha == 1)
	ui_flow.tick_hint(h2, 0.1)
	assert(h2.alpha < 1)
	ui_flow.reset_hint(h2)
	assert(h2.alpha == 1 and h2.steered == false and h2.t == 0)
end
print("hint fade OK")

local function skip_cards(r)
	for _ = 1, 8 do
		if r.status ~= "brief" then
			return r.status
		end
		run_logic.update(r, 1, 0)
		local res = run_logic.dismiss_brief(r)
		if res == "play" or res == "exit" then
			return res
		end
	end
	return r.status
end

-- A tutorial starts on a card. The ship does not move until the cards are gone.
do
	local r = run_logic.new(1, { tutorial = true, tutorial_lesson = 1 })
	assert(r.status == "brief")
	assert(r.brief and r.brief.kind == "lesson")
	local x, y = r.level.ship.x, r.level.ship.y
	run_logic.update(r, 1.0, 0)
	assert(r.level.ship.x == x and r.level.ship.y == y)
	assert(not run_logic.open_pause(r), "no pause over a card")
	assert(skip_cards(r) == "play")
	assert(r.status == "playing")
	run_logic.update(r, 1.0, 0)
	assert(r.level.ship.x ~= x or r.level.ship.y ~= y, "ship sails after the cards")
end
print("tutorial pause-while-card OK")

-- Pause freezes the ship. Resume lets it sail.
do
	local r = run_logic.new(4)
	assert(r.status == "playing")
	local x, y = r.level.ship.x, r.level.ship.y
	assert(run_logic.open_pause(r))
	run_logic.update(r, 1.0, 0)
	assert(r.status == "pause")
	assert(r.level.ship.x == x and r.level.ship.y == y)
	assert(run_logic.resume(r))
	assert(r.status == "playing")
	run_logic.update(r, 1.0, 0)
	assert(r.level.ship.x ~= x or r.level.ship.y ~= y)
end
print("pause freezes logic OK")

-- Gate into the next lesson shows that lesson's card. After lesson 3, the menu card.
do
	local r = run_logic.new(7, { tutorial = true, tutorial_lesson = 1 })
	local seed = r.seed
	run_logic.pass_gate(r)
	assert(r.tutorial.lesson == 2)
	assert(r.status == "brief")
	assert(r.brief.kind == "lesson")
	assert(ui_flow.brief_view(r.brief).id == "rock")
	run_logic.pass_gate(r)
	assert(r.tutorial.lesson == 3)
	run_logic.pass_gate(r)
	assert(r.tutorial, "tutorial does not start a run")
	assert(r.status == "brief")
	assert(r.brief.kind == "done")
	assert(r.segment_n == 3)
	assert(r.seed == seed)
	run_logic.update(r, 1, 0)
	assert(run_logic.dismiss_brief(r) == "exit")
	assert(r.status == "tutorial_done")
	assert(r.tutorial)
	assert(r.segment_n == 3)
end
print("tutorial end returns, no auto-run OK")

-- A new segment shows the hint again. The first steer fades it.
do
	local r = run_logic.new(3)
	r.hint.t = 9
	r.hint.steered = true
	r.hint.alpha = 0.2
	run_logic.pass_gate(r)
	assert(r.hint.t == 0 and r.hint.steered == false and r.hint.alpha == 1)
	assert(run_logic.hud(r).hint_text == ui_flow.RUN_HINT)
	assert(run_logic.hud(r).hint_alpha == 1)
	run_logic.note_phase_input(r)
	run_logic.update(r, 1, 0)
	assert(run_logic.hud(r).hint_alpha < 1)
end
print("segment hint reset OK")

print("ui_flow_test OK")
