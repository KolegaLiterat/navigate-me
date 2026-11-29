local run_logic = require("game.logic.run")
local config = require("game.data.config")

-- New run: segment 1, full HP; segment 2 is prefetched in the background
do
	local r = run_logic.new(42)
	assert(r.seed == 42)
	assert(r.segment_n == 1)
	assert(r.hull and r.hull.hp == (config.SHIP_HP or 10))
	assert(r.level and r.level.ship)
	assert(r.segments[1] and r.segments[1].def)
	assert(r.gen_job, "segment 2 should be queued after start")
	for _ = 1, 5000 do
		if r.segments[2] then
			break
		end
		run_logic.tick_gen(r, 2)
	end
	assert(r.segments[2] and r.segments[2].def, "segment 2 should be ready after prefetch")
	-- Same seed again: segment 1 comes from the cache and matches.
	local r2 = run_logic.new(42)
	assert(r2.segments[1].def.gate_y == r.segments[1].def.gate_y)
	assert(r2.segments[1].def ~= r.segments[1].def, "cache must hand out copies")
end
print("run new OK")

-- Memory discoveries
do
	local mem = run_logic.memory_new()
	run_logic.mark_circle(mem, 100, 100, 20)
	assert(run_logic.memory_seen(mem, 100, 100))
	assert(run_logic.memory_seen(mem, 105, 100))
	assert(not run_logic.memory_seen(mem, 200, 200))
end
print("run memory OK")

-- Trafienie: −1 HP, invulnerability, ship dalej flows (without wraka / kolejnego ship)
do
	local r = run_logic.new(7)
	local def1 = r.segments[1].def
	run_logic.debug_hit(r, "rock")
	assert(r.hull.hp == (config.SHIP_HP or 10) - 1)
	assert(r.status == "playing")
	assert(r.segment_n == 1)
	assert(r.level.ship.state == "sail", "ship keeps sailing after hit")
	assert(#(r.segments[1].hits or {}) >= 1, "hit mark on segment")
	assert(#(r.segments[1].wrecks or {}) == 0, "no wreck obstacle")
	assert((r.hull.invuln or 0) > 0, "invuln after hit")
	assert(r.segments[1].def.seed == 7)
	assert(r.segments[1].def == def1 or r.segments[1].def.gate_y == def1.gate_y)
end
print("run hit −1 HP OK")

-- HP → 0: wybuch, potem run_over po EXPLODE_DUR
do
	local r = run_logic.new(11, { hp = 1 })
	assert(r.hull.hp == 1)
	run_logic.debug_hit(r, "rock")
	assert(r.hull.hp == 0)
	assert(r.explode, "explode starts at HP 0")
	assert(r.status == "playing", "run_over waits for explode")
	local dur = (config.EXPLODE_DUR or 1.5) + 0.05
	run_logic.update(r, dur, 0)
	assert(r.status == "run_over", "0 HP ends run after explode")
	assert(r.explode == nil)
end
print("run HP 0 → explode → run_over OK")

-- Passage gate → segment 2, start on gate_y
do
	local r = run_logic.new(3)
	local gate_y = r.segments[1].gate_y
	local ship = r.level.ship
	ship.x = config.GATE_SAVE_X + 1
	ship.y = gate_y
	run_logic.update(r, 0.05, 0)
	assert(r.segment_n == 2, "should advance to segment 2")
	assert(r.level.ship)
	assert(math.abs(r.level.ship.y - gate_y) < 1e-3, "start y = previous gate_y")
	assert(math.abs(r.level.ship.x - config.SHIP_SPAWN_X) < 1e-3)
end
print("run gate transition OK")

-- HUD: HP bar on a watch run
do
	local r = run_logic.new(1)
	local h = run_logic.hud(r)
	assert(h.segment == 1)
	assert(h.hp == (config.SHIP_HP or 10))
	assert(h.hp_max == (config.SHIP_HP or 10))
	assert(h.best >= 1)
	assert(h.seed == 1)
end
print("run hud / HP OK")

-- Pickup: +PICKUP_HEAL HP (not +ship)
do
	local r = run_logic.new(19, { hp = 3 })
	assert(r.hull.hp == 3)
	assert(run_logic.collect_pickup_at(r, 100, 100))
	assert(r.finds == 1)
	assert(r.hull.hp == 3 + config.PICKUP_HEAL)
	-- Cap at max
	r.hull.hp = r.hull.max_hp
	assert(run_logic.collect_pickup_at(r, 120, 100))
	assert(r.hull.hp == r.hull.max_hp)
end
print("run pickup heals HP OK")

-- Hit burst → teleport to segment start (free)
do
	local r = run_logic.new(23)
	local entry_y = r.segments[1].entry_y
	local ev
	for _ = 1, (config.TELEPORT_HITS or 3) do
		r.hull.invuln = 0
		r.level.ship.invuln = 0
		r.level.ship.x, r.level.ship.y = 165, 142
		ev = run_logic.debug_hit(r, "rock")
	end
	local saw_tow = false
	for i = 1, #(ev or {}) do
		if ev[i].type == "tow" then
			saw_tow = true
		end
	end
	assert(saw_tow, "expected tow event")
	assert(r.hull.hp == (config.SHIP_HP or 10) - (config.TELEPORT_HITS or 3), "hp after teleport=" .. tostring(r.hull.hp))
	assert(r.level.ship.x == (config.SHIP_SPAWN_X or 16), "ship back at segment start")
	assert(r.status == "playing")
end
print("run tow OK")

print("run_test OK")
