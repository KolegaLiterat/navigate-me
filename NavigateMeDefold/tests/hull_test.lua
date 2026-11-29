local hull = require("game.logic.hull")
local config = require("game.data.config")

do
	local h = hull.new()
	assert(h.hp == (config.SHIP_HP or 10))
	assert(hull.can_damage(h))
	local r = hull.apply_hit(h, 100, 100, { segment = 1, cause = "rock" })
	assert(r.damaged and r.hp == (config.SHIP_HP or 10) - 1)
	assert(not hull.can_damage(h), "invuln after hit")
	assert(#h.hit_marks == 1)
	-- Trafienie w invulnerability not zabiera HP
	local r2 = hull.apply_hit(h, 100, 100, { cause = "rock" })
	assert(not r2.damaged and r2.hp == (config.SHIP_HP or 10) - 1)
end
print("hull hit / invuln OK")

do
	-- Burst: TELEPORT_HITS hits in TELEPORT_WINDOW s → teleport (free).
	local h = hull.new()
	local r
	for i = 1, (config.TELEPORT_HITS or 3) do
		h.invuln = 0
		r = hull.apply_hit(h, 50, 50, { cause = "other" })
		if i < (config.TELEPORT_HITS or 3) then
			assert(not r.tow, "no teleport before series")
		end
		hull.tick(h, 1.5)
	end
	assert(r.tow == true, "series in window → teleport")
	local hp = h.hp
	local t = hull.apply_tow(h)
	assert(t.hp == hp, "teleport is free")
	assert(h.invuln > 0, "invuln after teleport")
	-- Uderzenia spread out w czasie: without teleportu.
	local h2 = hull.new()
	for _ = 1, 5 do
		h2.invuln = 0
		local r2 = hull.apply_hit(h2, 50, 50, { cause = "rock" })
		assert(not r2.tow, "spread hits → no teleport")
		hull.tick(h2, (config.TELEPORT_WINDOW or 5) * 0.6)
	end
end
print("hull teleport series OK")

do
	local h = hull.new()
	h.hp = 3
	local healed = hull.heal(h, config.PICKUP_HEAL)
	assert(healed == config.PICKUP_HEAL and h.hp == 3 + config.PICKUP_HEAL)
	hull.heal(h, 100)
	assert(h.hp == h.max_hp)
end
print("hull heal OK")

do
	local h = hull.new()
	for i = 1, 10 do
		h.invuln = 0
		h.recent_hits = {}
		local r = hull.apply_hit(h, 10 + i * 40, 100, { cause = "rock" })
		if r.died then
			assert(h.hp == 0)
			break
		end
	end
	assert(h.hp == 0)
end
print("hull sink at 0 OK")

do
	-- Tiers are relative to SHIP_HP: every hit is visible.
	local M = config.SHIP_HP or 10
	assert(hull.damage_tier(M) == 0)
	assert(hull.damage_tier(M - 1) >= 1)
	assert(hull.damage_tier(1) == 4)
	local prev = -1
	for hp = M, 1, -1 do
		local t = hull.damage_tier(hp)
		assert(t >= prev, "tiers must not decrease as HP drops")
		prev = t
	end
	assert(not hull.has_flame1(M) and hull.has_flame1(1))
	assert(hull.has_flame2(1) and hull.has_smoke(1))
end
print("hull damage tiers OK")

print("hull_test OK")
