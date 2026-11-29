#!/usr/bin/env luajit
-- Dump 16 segments generatora (chain) to tools/out/_gen_sheet_<tag>.txt for renderu PNG.
-- Arg: seed tag out_path [gen_version]
package.path = "NavigateMeDefold/?.lua;NavigateMeDefold/?/init.lua;" .. package.path

local config = require("game.data.config")
local seed = tonumber(arg[1]) or 4242
local tag = arg[2] or "a"
local out_path = arg[3] or string.format("tools/out/_gen_sheet_%s.txt", tag)
local gen_ver = tonumber(arg[4]) or 2
config.GEN_VERSION = gen_ver
package.loaded["game.logic.gen_active"] = nil
package.loaded["game.logic.gen3"] = nil
package.loaded["game.logic.gen"] = nil
local gen = require("game.logic.gen_active")
local map = require("game.data.map")

local COLS = map.COLS or 30
local ROWS = map.ROWS or 17

local f = assert(io.open(out_path, "w"))
f:write(string.format("SEED %d\n", seed))
f:write(string.format("GEN %d\n", gen_ver))
f:write(string.format("GRID %d %d\n", COLS, ROWS))

local entry_y = math.floor((config.START_Y_MIN + config.START_Y_MAX) * 0.5)
local recent, used = {}, {}
local prev_trap = false
local since_trap = 0
for n = 1, 16 do
	local opts = {}
	if gen_ver == 3 then
		opts.recent = recent
		opts.used = used
		opts.prev_trap = prev_trap
		opts.since_trap = since_trap
	end
	local def, meta = gen.segment(seed, n, entry_y, opts)
	local narrow = def.narrowest_tiles or 0
	local hops = def.route_hops or 0
	local breath = def.breath and 1 or 0
	local dead = def.dead_bay
	local red = def.red or 0
	local cost = def.motif_cost or 0
	local budget = def.motif_budget or 0
	f:write(string.format(
		"SEG %d entry=%.1f gate=%.1f narrow=%.2f hops=%d breath=%d ok=%d ms=%.1f red=%d cost=%d budget=%.2f\n",
		n,
		entry_y,
		def.gate_y,
		narrow,
		hops,
		breath,
		(meta and meta.ok) and 1 or 0,
		(meta and meta.gen_ms) or 0,
		red,
		cost,
		budget
	))
	if def.motifs then
		local parts = {}
		for i = 1, #def.motifs do
			local flip = def.motif_flips and def.motif_flips[i] and "1" or "0"
			parts[#parts + 1] = def.motifs[i] .. ":" .. flip
		end
		f:write("MOTIFS " .. table.concat(parts, " ") .. "\n")
	end
	if def._bounds then
		local b = {}
		for i = 1, #def._bounds do
			b[i] = tostring(def._bounds[i])
		end
		f:write("BOUNDS " .. table.concat(b, " ") .. "\n")
	end
	if dead then
		f:write(string.format("DEAD %.1f %.1f\n", dead.x, dead.y))
	end
	if def.rocks and #def.rocks > 0 then
		f:write("ROCKS\n")
		for i = 1, #def.rocks do
			local r = def.rocks[i]
			f:write(string.format("%.1f %.1f %.1f\n", r.x, r.y, r.r or 9))
		end
	end
	if def.whirlpools and #def.whirlpools > 0 then
		f:write("WHIRLS\n")
		for i = 1, #def.whirlpools do
			local w = def.whirlpools[i]
			f:write(string.format("%.1f %.1f %.1f\n", w.x, w.y, w.R or 36))
		end
	end
	if def.currents and #def.currents > 0 then
		f:write("CURRENTS\n")
		for i = 1, #def.currents do
			local z = def.currents[i]
			f:write(string.format("%.1f %.1f %.1f\n", z.x1, z.x2, z.vy or 0))
		end
	end
	if def.pickup then
		f:write(string.format("PICKUP %.1f %.1f\n", def.pickup.x, def.pickup.y))
	end
	f:write("LAND\n")
	for ty = 0, ROWS - 1 do
		local row = {}
		for tx = 0, COLS - 1 do
			row[tx + 1] = tostring(def.land[ty + 1][tx + 1])
		end
		f:write(table.concat(row, "") .. "\n")
	end
	f:write("DECO\n")
	for k, ch in pairs(def.deco_chars or {}) do
		local ty = math.floor(k / 100)
		local tx = k % 100
		f:write(string.format("%d %d %s\n", tx, ty, ch))
	end
	-- Overlay reach: for each water cell 0=ok, 1=grey (not fwd), 2=red (fwd not bwd)
	if gen_ver == 3 and def._fwd and def._bwd then
		f:write("REACH\n")
		local fwd, bwd = def._fwd, def._bwd
		local trap = def._trap_cols or {}
		for ty = 0, ROWS - 1 do
			-- REACH wiersze w order ty=0.. (bottom→top); konwersja to motif-row at renderze
			local motif_r = ROWS - 1 - ty
			local row = {}
			for tx = 0, COLS - 1 do
				local land = def.land[ty + 1][tx + 1] == 1
				local code = 0
				if not land then
					if not fwd[tx][motif_r] then
						code = 1
					elseif not bwd[tx][motif_r] and not trap[tx] then
						code = 2
					elseif not bwd[tx][motif_r] then
						code = 0 -- deadbay: zamierzona unreachable cells — on arkuszu also show jako 2
						code = 2
					end
				end
				row[tx + 1] = tostring(code)
			end
			f:write(table.concat(row, "") .. "\n")
		end
	end
	f:write("ROUTE\n")
	for i = 1, #(def.route or {}) do
		local p = def.route[i]
		f:write(string.format("%.1f %.1f\n", p.x, p.y))
	end
	f:write("ENDSEG\n")
	if gen_ver == 3 and def.motifs then
		local set = {}
		for i = 1, #def.motifs do
			set[def.motifs[i]] = true
			used[def.motifs[i]] = (used[def.motifs[i]] or 0) + 1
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
f:close()
print("Wrote " .. out_path)
