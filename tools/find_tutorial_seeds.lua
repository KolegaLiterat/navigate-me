#!/usr/bin/env luajit
-- Pick tutorial lesson seeds: forces + can_clear + human_trials ≥ 16/20.
-- Run from the NavigateMeDefold directory:
--   luajit -e 'package.path="./?.lua;"..package.path' ../tools/find_tutorial_seeds.lua

package.path = "./?.lua;" .. package.path

local gen3 = require("game.logic.gen3")
local bot = require("game.logic.bot")
local config = require("game.data.config")

local TRIALS = 20
local NEED = 16
local MAX_SEED = 8000

local function check_lesson(lesson, seed, entry_y)
	local def, meta = gen3.segment(seed, 1, entry_y, { tutorial = lesson })
	if not def then
		return false, "no_def"
	end
	local gate_dy = math.abs((def.gate_y or entry_y) - entry_y)
	if lesson == 1 then
		if #(def.rocks or {}) > 0 or #(def.whirlpools or {}) > 0 or #(def.currents or {}) > 0 then
			return false, "obst"
		end
		if def.storm or def.pickup then
			return false, "storm_or_heart"
		end
		if gate_dy < (config.TUTORIAL_GATE_DY or 40) then
			return false, "gate_dy=" .. tostring(gate_dy)
		end
	elseif lesson == 2 then
		local loose = 0
		for i = 1, #(def.rocks or {}) do
			if def.rocks[i].loose then
				loose = loose + 1
			end
		end
		if loose < 2 then
			return false, "loose=" .. tostring(loose)
		end
		if not def.pickup then
			return false, "no_heart"
		end
		if #(def.whirlpools or {}) > 0 or #(def.currents or {}) > 0 or def.storm then
			return false, "extra"
		end
	elseif lesson == 3 then
		if #(def.whirlpools or {}) < 1 then
			return false, "no_whirl"
		end
		if #(def.currents or {}) < 1 then
			return false, "no_current"
		end
		if #(def.rocks or {}) > 0 then
			return false, "rocks"
		end
		if def.storm or def.pickup then
			return false, "storm_or_heart"
		end
	end
	local ok = select(1, bot.can_clear(def, entry_y, { fast = false }))
	if not ok then
		return false, "can_clear"
	end
	local wins = bot.human_trials(def, entry_y, TRIALS, seed)
	if wins < NEED then
		return false, "human=" .. tostring(wins)
	end
	return true, {
		seed = seed,
		entry_y = entry_y,
		gate_y = def.gate_y,
		gate_dy = gate_dy,
		rocks = #(def.rocks or {}),
		loose = (function()
			local n = 0
			for i = 1, #(def.rocks or {}) do
				if def.rocks[i].loose then
					n = n + 1
				end
			end
			return n
		end)(),
		whirls = #(def.whirlpools or {}),
		currents = #(def.currents or {}),
		pickup = def.pickup and true or false,
		human = wins,
		fallback = meta and meta.fallback,
		gen_ms = meta and meta.gen_ms,
	}
end

local tutorial = require("game.data.tutorial")
local found = {}
for lesson = 1, 3 do
	local entry_y = tutorial.lesson(lesson).entry_y or 135
	print(string.format("=== searching lesson %d (entry_y=%s) ===", lesson, tostring(entry_y)))
	local ok_any = false
	for seed = 1, MAX_SEED do
		local ok, info = check_lesson(lesson, seed, entry_y)
		if ok then
			found[lesson] = info
			print(string.format(
				"L%d seed=%d gate_dy=%.1f rocks=%d loose=%d whirls=%d currents=%d heart=%s human=%d/%d ms=%.0f%s",
				lesson, info.seed, info.gate_dy, info.rocks, info.loose, info.whirls, info.currents,
				tostring(info.pickup), info.human, TRIALS, info.gen_ms or 0,
				info.fallback and " FALLBACK" or ""
			))
			ok_any = true
			break
		elseif seed % 200 == 0 then
			io.write(string.format("  …%d (%s)\n", seed, tostring(info)))
			io.flush()
		end
	end
	if not ok_any then
		print("FAIL lesson " .. lesson)
		os.exit(1)
	end
end

print("--- RESULT ---")
for i = 1, 3 do
	local f = found[i]
	print(string.format("lessons[%d].seed = %d  -- human %d/%d gate_dy=%.0f", i, f.seed, f.human, TRIALS, f.gate_dy))
end
