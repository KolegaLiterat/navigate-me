-- 3 tutorial lessons from gen3 (forces, bot clearability).

local tutorial = require("game.data.tutorial")
local gen3 = require("game.logic.gen3")
local bot = require("game.logic.bot")
local config = require("game.data.config")
local run_logic = require("game.logic.run")

assert(tutorial.count() == 3)

-- Lesson data
do
	for i = 1, 3 do
		local L = tutorial.lesson(i)
		assert(L, "lesson " .. i)
		assert(type(L.seed) == "number" and L.seed > 0)
		assert(type(L.entry_y) == "number")
	end
end
print("tutorial data OK")

-- gen3 forces + can_clear
do
	for i = 1, 3 do
		local L = tutorial.lesson(i)
		local def = gen3.segment(L.seed, L.gen_n or 1, L.entry_y, { tutorial = i })
		assert(def, "def lesson " .. i)
		assert(not def.storm, "no storm in tutorial " .. i)
		if i == 1 then
			assert(#(def.rocks or {}) == 0)
			assert(#(def.whirlpools or {}) == 0)
			assert(#(def.currents or {}) == 0)
			assert(not def.pickup)
			local dy = math.abs((def.gate_y or L.entry_y) - L.entry_y)
			assert(dy >= (config.TUTORIAL_GATE_DY or 40), "gate_dy=" .. dy)
		elseif i == 2 then
			local loose = 0
			for r = 1, #(def.rocks or {}) do
				if def.rocks[r].loose then
					loose = loose + 1
				end
			end
			assert(loose >= 2, "loose rocks=" .. loose)
			assert(def.pickup, "heart required")
			assert(#(def.whirlpools or {}) == 0)
			assert(#(def.currents or {}) == 0)
		else
			assert(#(def.whirlpools or {}) >= 1)
			assert(#(def.currents or {}) >= 1)
			assert(#(def.rocks or {}) == 0)
			assert(not def.pickup)
			local wh = def.whirlpools[1]
			local R = wh.R or 48
			-- Whole dysk on water.
			for ang = 0, 15 do
				local a = ang * (math.pi / 8)
				assert(not require("game.data.map").is_land(wh.x + math.cos(a) * R, wh.y + math.sin(a) * R, def.land),
					"whirl edge on land")
			end
			local cur = def.currents[1]
			assert((cur.x1 or 0) >= (wh.x or 0), "current after whirl")
		end
		local ok = select(1, bot.can_clear(def, L.entry_y, { fast = true }))
		assert(ok, "can_clear lesson " .. i)
	end
end
print("tutorial gen3 forces + can_clear OK")

-- HUD: LESSON n/3
do
	local r = run_logic.new(1, { tutorial = true, tutorial_lesson = 2 })
	local h = run_logic.hud(r)
	assert(h.seg_label == "LESSON")
	assert(h.seg_num == "2/3")
end
print("tutorial HUD LESSON OK")

-- Run: start tutorial, HP 0 → restart the lesson (no run_over). The card comes back.
do
	local r = run_logic.new(99, { tutorial = true, tutorial_lesson = 1 })
	assert(r.tutorial and r.tutorial.lesson == 1)
	assert(r.segment_n == 1)
	assert(r.status == "brief")
	r.hull.hp = 1
	run_logic.debug_hit(r, "rock")
	assert(r.status == "brief", "no run_over in tutorial")
	assert(r.hull.hp == (config.SHIP_HP or 7), "full HP after restart")
	assert(r.tutorial.lesson == 1)
end
print("tutorial no-lose restart OK")

-- Passage gate L1 → L2; after L3 the done card, not a new run.
do
	local r = run_logic.new(7, { tutorial = true, tutorial_lesson = 1 })
	run_logic.pass_gate(r)
	assert(r.tutorial and r.tutorial.lesson == 2)
	assert(r.segment_n == 2)
	assert(r.status == "brief")
	local h = run_logic.hud(r)
	assert(h.brief and h.brief.id == "rock")
	run_logic.pass_gate(r)
	assert(r.tutorial.lesson == 3)
	run_logic.pass_gate(r)
	assert(r.tutorial, "stays a tutorial until the player leaves")
	assert(r.status == "brief")
	assert(r.brief.kind == "done")
	assert(h.seg_label == "LESSON" or run_logic.hud(r).seg_label == "LESSON")
	assert(r.segment_n == 3)
	assert(r.hull.hp == (config.SHIP_HP or 7))
end
print("tutorial gate advance + done card OK")

print("tutorial_test OK")
