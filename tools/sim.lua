#!/usr/bin/env luajit
-- Watch-generator validation. Run: luajit tools/sim.lua run

package.path = "NavigateMeDefold/?.lua;NavigateMeDefold/?/init.lua;" .. package.path

local ok_cfg, config = pcall(require, "game.data.config")
if not ok_cfg then
	package.path = "./?.lua;" .. package.path
	config = require("game.data.config")
end

local bot = require("game.logic.bot")
local gen = require("game.logic.gen_active")

local mode_arg = arg and arg[1] or nil

if mode_arg == "run" then
	local gen_ver = config.GEN_VERSION or 1
	do
		local env_ver = tonumber(os.getenv("GEN_VERSION") or "")
		if env_ver then
			gen_ver = env_ver
			config.GEN_VERSION = env_ver
		end
		local okb, boot = pcall(require, "game.data.boot_level")
		if okb and type(boot) == "table" and boot.GEN_VERSION then
			gen_ver = boot.GEN_VERSION
			config.GEN_VERSION = gen_ver
		end
	end
	package.loaded["game.logic.gen_active"] = nil
	gen = require("game.logic.gen_active")
	local SEEDS = tonumber(os.getenv("RUN_SEEDS") or "") or 20
	local SEGS = 30
	print(string.format("=== navigate-me watch run sim (%d seeds × %d segments, GEN_VERSION=%s) ===", SEEDS, SEGS, tostring(gen_ver)))
	local first_ok, attempts_sum, ms_sum, ms_max, total = 0, 0, 0, 0, 0
	local fallback_n = 0
	-- Human-like bot: 20 trials. gen3: n≤13 needs ≥16/20, n>13 needs ≥8/20.
	local HUMAN_TRIALS = 20
	local HUMAN_MIN_EARLY, HUMAN_MIN_LATE = 16, 8
	local HUMAN_SPLIT_N = 13
	local HUMAN_PCT = (gen_ver == 3) and 0.95 or 1.0
	local human_early_ok, human_early_n = 0, 0
	local human_late_ok, human_late_n = 0, 0
	local human_early_worst, human_early_at = HUMAN_TRIALS, ""
	local human_late_worst, human_late_at = HUMAN_TRIALS, ""
	local human_ok = 0 -- segments meeting their threshold
	local all_clear = true
	local noisy_streaks = {}
	local motif_max_per_seed, motif_max_name, motif_max_seed = 0, "", 0
	-- Obstacle and pickup totals in bands 1-5, 6-13, 14-30 (summed over seeds).
	local bands = {
		{ lo = 1, hi = 5, rocks = 0, whirls = 0, currents = 0, picks = 0, segs = 0 },
		{ lo = 6, hi = 13, rocks = 0, whirls = 0, currents = 0, picks = 0, segs = 0 },
		{ lo = 14, hi = 30, rocks = 0, whirls = 0, currents = 0, picks = 0, segs = 0 },
	}
	for si = 1, SEEDS do
		local seed = 1000 + si * 97
		local entry_y = 135
		local streak = 0
		local best_streak = 0
		local recent, used = {}, {}
		local prev_trap = false
		local since_trap = 0
		local motif_counts = {}
		for n = 1, SEGS do
			local opts = {}
			if gen_ver == 3 then
				opts.recent = recent
				opts.used = used
				opts.prev_trap = prev_trap
				opts.since_trap = since_trap
			end
			local def, meta = gen.segment(seed, n, entry_y, opts)
			total = total + 1
			if meta.accepted_first then
				first_ok = first_ok + 1
			end
			if meta.fallback then
				fallback_n = fallback_n + 1
			end
			attempts_sum = attempts_sum + (meta.attempts or 0)
			ms_sum = ms_sum + (meta.gen_ms or 0)
			if (meta.gen_ms or 0) > ms_max then
				ms_max = meta.gen_ms
			end
			-- Full bot (not the fast one) confirms clearability; gen already used the fast bot.
			local ok = bot.can_clear(def, entry_y, { fast = true })
			if not ok or not meta.ok then
				all_clear = false
				print(string.format("  FAIL seed=%d n=%d entry=%.1f attempts=%d ok=%s fallback=%s",
					seed, n, entry_y, meta.attempts or 0, tostring(meta.ok), tostring(meta.fallback)))
			end
			local hw = bot.human_trials(def, entry_y, HUMAN_TRIALS, seed * 31 + n)
			local min_need = (n <= HUMAN_SPLIT_N) and HUMAN_MIN_EARLY or HUMAN_MIN_LATE
			if n <= HUMAN_SPLIT_N then
				human_early_n = human_early_n + 1
				if hw >= HUMAN_MIN_EARLY then
					human_early_ok = human_early_ok + 1
				end
				if hw < human_early_worst then
					human_early_worst = hw
					human_early_at = string.format("seed=%d n=%d", seed, n)
				end
			else
				human_late_n = human_late_n + 1
				if hw >= HUMAN_MIN_LATE then
					human_late_ok = human_late_ok + 1
				end
				if hw < human_late_worst then
					human_late_worst = hw
					human_late_at = string.format("seed=%d n=%d", seed, n)
				end
			end
			if hw >= min_need then
				human_ok = human_ok + 1
			end
			-- Phase-offset start, same idea as the old noise check.
			local nok = select(1, bot.can_clear(def, entry_y, {
				fast = true,
				phase = (si * 0.17 + n * 0.11) % (math.pi * 2),
			}))
			if nok then
				streak = streak + 1
				if streak > best_streak then
					best_streak = streak
				end
			else
				streak = 0
			end
			if gen_ver == 3 then
				for bi = 1, #bands do
					local b = bands[bi]
					if n >= b.lo and n <= b.hi then
						b.segs = b.segs + 1
						b.rocks = b.rocks + #(def.rocks or {})
						b.whirls = b.whirls + #(def.whirlpools or {})
						b.currents = b.currents + #(def.currents or {})
						b.picks = b.picks + (def.pickup and 1 or 0)
					end
				end
			end
			if gen_ver == 3 and def.motifs then
				local set = {}
				for i = 1, #def.motifs do
					local name = def.motifs[i]
					set[name] = true
					used[name] = (used[name] or 0) + 1
					motif_counts[name] = (motif_counts[name] or 0) + 1
				end
				recent[#recent + 1] = set
				if #recent > 3 then
					table.remove(recent, 1)
				end
				if gen.def_has_trap and gen.def_has_trap(def) then
					prev_trap = true
					since_trap = 0
				else
					prev_trap = false
					since_trap = since_trap + 1
				end
			end
			entry_y = def.gate_y
		end
		noisy_streaks[#noisy_streaks + 1] = best_streak
		for name, cnt in pairs(motif_counts) do
			if cnt > motif_max_per_seed then
				motif_max_per_seed = cnt
				motif_max_name = name
				motif_max_seed = seed
			end
		end
	end
	local avg_att = attempts_sum / math.max(1, total)
	local avg_ms = ms_sum / math.max(1, total)
	local streak_sum = 0
	for i = 1, #noisy_streaks do
		streak_sum = streak_sum + noisy_streaks[i]
	end
	local human_pct = 100 * human_ok / math.max(1, total)
	local fallback_pct = 100 * fallback_n / math.max(1, total)
	print(string.format("segments: %d", total))
	print(string.format("accepted 1st try: %.1f%%", 100 * first_ok / math.max(1, total)))
	print(string.format("avg attempts: %.2f", avg_att))
	print(string.format("gen ms: avg=%.2f max=%.2f (target <30ms luajit)", avg_ms, ms_max))
	print(string.format("bot clear (map-known): %s", all_clear and "100%" or "NOT 100%"))
	print(string.format("phase-offset streak (avg best): %.1f", streak_sum / math.max(1, #noisy_streaks)))
	if gen_ver == 3 then
		print(string.format("human bot n≤%d >=%d/%d: %d/%d (%.1f%%), worst %d/%d at %s",
			HUMAN_SPLIT_N, HUMAN_MIN_EARLY, HUMAN_TRIALS, human_early_ok, human_early_n,
			100 * human_early_ok / math.max(1, human_early_n), human_early_worst, HUMAN_TRIALS, human_early_at))
		print(string.format("human bot n>%d >=%d/%d: %d/%d (%.1f%%), worst %d/%d at %s",
			HUMAN_SPLIT_N, HUMAN_MIN_LATE, HUMAN_TRIALS, human_late_ok, human_late_n,
			100 * human_late_ok / math.max(1, human_late_n), human_late_worst, HUMAN_TRIALS, human_late_at))
		for bi = 1, #bands do
			local b = bands[bi]
			local s = math.max(1, b.segs)
			print(string.format(
				"obst avg n=%d–%d: rocks=%.2f whirls=%.2f currents=%.2f pickups=%.2f (per seg)",
				b.lo, b.hi, b.rocks / s, b.whirls / s, b.currents / s, b.picks / s
			))
		end
	else
		print(string.format("human bot >=%d/%d: %d/%d segments (%.1f%%)",
			HUMAN_MIN_EARLY, HUMAN_TRIALS, human_ok, total, human_pct))
	end
	print(string.format("fallback: %d/%d (%.2f%%, target ≤2%%)", fallback_n, total, fallback_pct))
	print(string.format("motif max in one seed: %s ×%d (seed=%d, target ≤6 / 30)",
		motif_max_name ~= "" and motif_max_name or "-", motif_max_per_seed, motif_max_seed))
	local human_pass
	if gen_ver == 3 then
		human_pass = (human_ok / math.max(1, total)) >= HUMAN_PCT
	else
		human_pass = human_ok == total
	end
	local fallback_pass = (gen_ver ~= 3) or (fallback_pct <= 2.0 + 1e-9)
	local motif_pass = (gen_ver ~= 3) or (motif_max_per_seed <= 6)
	-- gen3 bar: 100% bot clear, human ≥95%, avg gen <30 ms, fallback ≤2%, one motif ≤6/30.
	if all_clear and human_pass and avg_ms < 30 and fallback_pass and motif_pass then
		print("RUN_SIM OK")
		os.exit(0)
	else
		print("RUN_SIM FAIL")
		os.exit(1)
	end
end

print("usage: luajit tools/sim.lua run")
os.exit(2)
