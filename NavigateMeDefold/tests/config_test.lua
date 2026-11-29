local config = require("game.data.config")

assert(config.PORT, "PORT missing")
assert(config.MAST_LEFT, "MAST_LEFT missing")
assert(config.MAST_RIGHT, "MAST_RIGHT missing")
assert(config.REEFS ~= nil, "REEFS missing")
assert(config.NIGHT_TINT, "NIGHT_TINT missing")
assert(config.WATER_NIGHT_TINT, "WATER_NIGHT_TINT missing")

-- Port on the right edge, masts above and below entry (spacing 100).
assert(config.PORT.x > config.WORLD_WIDTH * 0.7, "port should sit on the right side")
assert(config.MAST_LEFT.y < config.PORT.y, "south mast below port")
assert(config.PORT.y < config.MAST_RIGHT.y, "north mast above port")
assert(math.abs((config.MAST_RIGHT.y - config.MAST_LEFT.y) - 100) < 1, "mast spacing should be 100")
local mid = (config.MAST_LEFT.y + config.MAST_RIGHT.y) * 0.5
assert(math.abs(config.PORT.y - mid) < 20, "port should sit near mast midline")
assert(config.WAVE_LAMBDA == 24, "WAVE_LAMBDA should be 24")

print("config_test OK")
