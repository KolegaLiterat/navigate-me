-- Load and save settings (sys.save) and apply fullscreen (defos or html5).

local settings = require("game.logic.settings")

local M = {}

local SAVE_NAME = "settings"

local function is_html5()
	local info = sys.get_sys_info()
	return info and info.system_name == "HTML5"
end

function M.path()
	return sys.get_save_file("navigate-me", SAVE_NAME)
end

function M.load()
	local path = M.path()
	local raw = {}
	if sys.exists(path) then
		local ok, data = pcall(sys.load, path)
		if ok and type(data) == "table" then
			raw = data
		end
	end
	return settings.replace_from_raw(raw)
end

function M.save(s)
	s = settings.set(s or settings.get())
	sys.save(M.path(), settings.to_save(s))
	return s
end

--- Desktop: defos. HTML5: html5.run (requestFullscreen), because defos needs a synchronous click.
function M.apply_display(s)
	s = s or settings.get()
	s = settings.normalize(s)
	local want = s.fullscreen == true
	if is_html5() then
		if want then
			html5.run(
				"(function(){var e=document.documentElement;"
					.. "if(e.requestFullscreen)e.requestFullscreen();"
					.. "else if(e.webkitRequestFullscreen)e.webkitRequestFullscreen();})()"
			)
		else
			html5.run(
				"(function(){if(document.exitFullscreen)document.exitFullscreen();"
					.. "else if(document.webkitExitFullscreen)document.webkitExitFullscreen();})()"
			)
		end
		return
	end
	if defos then
		defos.set_fullscreen(want)
	end
end

function M.is_html5()
	return is_html5()
end

return M
