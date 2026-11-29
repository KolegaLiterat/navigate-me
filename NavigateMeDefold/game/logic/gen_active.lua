-- Picks the live generator: config.GEN_VERSION, overridable from boot_level.
local config = require("game.data.config")

local ver = config.GEN_VERSION or 1
do
	local ok, boot = pcall(require, "game.data.boot_level")
	if ok and type(boot) == "table" and boot.GEN_VERSION then
		ver = boot.GEN_VERSION
	end
end

if ver == 3 then
	return require("game.logic.gen3")
end
return require("game.logic.gen")
