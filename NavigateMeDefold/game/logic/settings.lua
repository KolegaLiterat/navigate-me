-- Player settings: clamp, normalize, and map to gains. Pure logic.
-- File save/load (sys.save/load) is done by the script; here only the table shape.

local M = {}

local VOL_STEP = 10
local VOL_MIN = 0
local VOL_MAX = 100

local state = nil

local function clamp(v, lo, hi)
	if v < lo then
		return lo
	end
	if v > hi then
		return hi
	end
	return v
end

--- Rounds volume to a step of 10 in the range 0-100.
function M.clamp_volume(v)
	v = tonumber(v) or VOL_MAX
	v = math.floor(v / VOL_STEP + 0.5) * VOL_STEP
	return clamp(v, VOL_MIN, VOL_MAX)
end

function M.defaults()
	return {
		fullscreen = false,
		master_volume = 100,
		ambient_volume = 100,
		music_volume = 100,
		music_volume_prev = 100,
		mute_all = false,
	}
end

local function as_bool(v, default)
	if v == nil then
		return default
	end
	if v == true or v == 1 or v == "1" or v == "true" or v == "on" or v == "ON" then
		return true
	end
	if v == false or v == 0 or v == "0" or v == "false" or v == "off" or v == "OFF" then
		return false
	end
	return default
end

--- Normalizes a raw table (from the file or the UI) into canonical settings.
function M.normalize(raw)
	raw = raw or {}
	local d = M.defaults()
	local fullscreen = raw.fullscreen
	if fullscreen == nil and raw.display ~= nil then
		local disp = tostring(raw.display):lower()
		fullscreen = (disp == "fullscreen" or disp == "full")
	end
	local music = M.clamp_volume(raw.music_volume ~= nil and raw.music_volume or d.music_volume)
	local prev = M.clamp_volume(raw.music_volume_prev ~= nil and raw.music_volume_prev or music)
	if prev < VOL_STEP then
		prev = VOL_MAX
	end
	return {
		fullscreen = as_bool(fullscreen, d.fullscreen),
		master_volume = M.clamp_volume(raw.master_volume ~= nil and raw.master_volume or d.master_volume),
		ambient_volume = M.clamp_volume(raw.ambient_volume ~= nil and raw.ambient_volume or d.ambient_volume),
		music_volume = music,
		music_volume_prev = prev,
		mute_all = as_bool(raw.mute_all, d.mute_all),
	}
end

--- Table for sys.save (persisted fields only).
function M.to_save(s)
	s = M.normalize(s)
	return {
		fullscreen = s.fullscreen and 1 or 0,
		master_volume = s.master_volume,
		ambient_volume = s.ambient_volume,
		music_volume = s.music_volume,
		music_volume_prev = s.music_volume_prev,
		mute_all = s.mute_all and 1 or 0,
	}
end

--- Mixer-group gains. bases: { ui, sfx, beacon, music, ambient } from config.
--- master feeds the "master" group; music and ambient are also scaled by their own sliders.
function M.to_gains(s, bases)
	s = M.normalize(s)
	bases = bases or {}
	local master = s.mute_all and 0 or (s.master_volume / 100)
	local music_mul = s.music_volume / 100
	local ambient_mul = s.ambient_volume / 100
	return {
		master = master,
		ui = bases.ui or 1,
		sfx = bases.sfx or 1,
		beacon = bases.beacon or 1,
		music = (bases.music or 1) * music_mul,
		ambient = (bases.ambient or 1) * ambient_mul,
	}
end

function M.adjust_volume(s, key, delta_steps)
	s = M.normalize(s)
	local cur = s[key]
	if cur == nil then
		return s
	end
	s[key] = M.clamp_volume(cur + (delta_steps or 0) * VOL_STEP)
	if key == "music_volume" and s.music_volume >= VOL_STEP then
		s.music_volume_prev = s.music_volume
	end
	return s
end

function M.toggle_fullscreen(s)
	s = M.normalize(s)
	s.fullscreen = not s.fullscreen
	return s
end

function M.toggle_mute_all(s)
	s = M.normalize(s)
	s.mute_all = not s.mute_all
	return s
end

--- Key M: MUSIC VOLUME 0 ↔ the previous value (>0).
function M.toggle_music_mute(s)
	s = M.normalize(s)
	if s.music_volume > 0 then
		s.music_volume_prev = s.music_volume
		s.music_volume = 0
	else
		local prev = s.music_volume_prev
		if not prev or prev < VOL_STEP then
			prev = VOL_MAX
		end
		s.music_volume = M.clamp_volume(prev)
		s.music_volume_prev = s.music_volume
	end
	return s
end

function M.display_label(s)
	s = M.normalize(s)
	return s.fullscreen and "FULLSCREEN" or "WINDOW"
end

function M.volume_label(v)
	return string.format("%d%%", M.clamp_volume(v))
end

function M.mute_label(s)
	s = M.normalize(s)
	return s.mute_all and "ON" or "OFF"
end

-- Stan shared (shared_state): skrypty load raz i mutate tu.

function M.get()
	if not state then
		state = M.defaults()
	end
	return state
end

function M.set(s)
	state = M.normalize(s)
	return state
end

function M.replace_from_raw(raw)
	state = M.normalize(raw)
	return state
end

M.VOL_STEP = VOL_STEP
M.VOL_MIN = VOL_MIN
M.VOL_MAX = VOL_MAX

return M
