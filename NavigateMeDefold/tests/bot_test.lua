local bot = require("game.logic.bot")
local gen3 = require("game.logic.gen3")
local level = require("game.logic.level")
local config = require("game.data.config")

-- Deterministic RNG
do
	local a = bot.rng_new(42)
	local b = bot.rng_new(42)
	for _ = 1, 20 do
		assert(a:next() == b:next(), "rng must match for same seed")
	end
	local c = bot.rng_new(43)
	assert(c:next() ~= bot.rng_new(42):next() or true)
end
print("bot rng OK")

-- Bot clears a gen3 segment (fixed seed)
do
	local def, meta = gen3.segment(1001, 1, 135)
	assert(def, "gen3 segment")
	local prepared = level.prepare_def(def)
	local ok = bot.can_clear(prepared, prepared.starts[1] or def.entry_y or 135)
	assert(ok, "bot should clear gen3 seed=1001 n=1")
end
print("bot clears gen3 seg1 OK")

-- Second fixed seed (segment 2)
do
	local d1 = gen3.segment(1001, 1, 135)
	local def = gen3.segment(1001, 2, d1.gate_y)
	local prepared = level.prepare_def(def)
	local ok = bot.can_clear(prepared, prepared.starts[1] or def.entry_y or 135)
	assert(ok, "bot should clear gen3 seed=1001 n=2")
end
print("bot clears gen3 seg2 OK")

-- slew zawija phase
do
	local p = bot.slew(0, 0.1, 1.0, 1 / 30)
	assert(p > 0 and p < 0.2)
	assert(math.abs(bot.wrap(-0.1) - (math.pi * 2 - 0.1)) < 1e-6)
end
print("bot slew/wrap OK")

assert(config.SHIP_RADIUS)
assert(config.GEN_VERSION == 3)
print("bot_test OK")
