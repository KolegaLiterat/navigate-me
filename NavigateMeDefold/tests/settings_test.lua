local settings = require("game.logic.settings")

-- defaults + normalize
local d = settings.defaults()
assert(d.fullscreen == false)
assert(d.master_volume == 100)
assert(d.ambient_volume == 100)
assert(d.music_volume == 100)
assert(d.mute_all == false)

local n = settings.normalize({
	fullscreen = 1,
	master_volume = 55,
	ambient_volume = -10,
	music_volume = 107,
	mute_all = "ON",
	display = "window", -- fullscreen flag wins when set
})
assert(n.fullscreen == true, "fullscreen from 1")
assert(n.master_volume == 60, "master clamp step=" .. tostring(n.master_volume))
assert(n.ambient_volume == 0)
assert(n.music_volume == 100)
assert(n.mute_all == true)

local n2 = settings.normalize({ display = "FULLSCREEN" })
assert(n2.fullscreen == true)
local n3 = settings.normalize({ display = "window" })
assert(n3.fullscreen == false)

-- clamp_volume
assert(settings.clamp_volume(14) == 10)
assert(settings.clamp_volume(15) == 20)
assert(settings.clamp_volume(1000) == 100)
assert(settings.clamp_volume(nil) == 100)

-- to_save / normalize roundtrip (= save/load shape)
local packed = settings.to_save(n)
assert(packed.fullscreen == 1)
assert(packed.mute_all == 1)
assert(packed.master_volume == 60)
local round = settings.normalize(packed)
assert(round.fullscreen == true)
assert(round.mute_all == true)
assert(round.master_volume == 60)
assert(round.ambient_volume == 0)
assert(round.music_volume == 100)

-- to_gains: master + multipliers music/ambient
local bases = { ui = 0.85, sfx = 1.0, beacon = 0.315, music = 0.35, ambient = 0.5 }
local g = settings.to_gains({
	master_volume = 50,
	music_volume = 80,
	ambient_volume = 40,
	mute_all = false,
}, bases)
assert(math.abs(g.master - 0.5) < 1e-9)
assert(math.abs(g.ui - 0.85) < 1e-9)
assert(math.abs(g.music - 0.35 * 0.8) < 1e-9)
assert(math.abs(g.ambient - 0.5 * 0.4) < 1e-9)

local g_mute = settings.to_gains({ mute_all = true, master_volume = 100, music_volume = 100 }, bases)
assert(g_mute.master == 0)
assert(math.abs(g_mute.music - 0.35) < 1e-9) -- suwak zostaje; master gasi

-- adjust / toggle
local s = settings.normalize({ music_volume = 50 })
s = settings.adjust_volume(s, "music_volume", 1)
assert(s.music_volume == 60)
assert(s.music_volume_prev == 60)
s = settings.adjust_volume(s, "music_volume", -10)
assert(s.music_volume == 0)

s = settings.normalize({ music_volume = 70 })
s = settings.toggle_music_mute(s)
assert(s.music_volume == 0)
assert(s.music_volume_prev == 70)
s = settings.toggle_music_mute(s)
assert(s.music_volume == 70)

s = settings.toggle_fullscreen(s)
assert(s.fullscreen == true)
s = settings.toggle_mute_all(s)
assert(s.mute_all == true)

assert(settings.display_label({ fullscreen = false }) == "WINDOW")
assert(settings.display_label({ fullscreen = true }) == "FULLSCREEN")
assert(settings.volume_label(55) == "60%")
assert(settings.mute_label({ mute_all = false }) == "OFF")

-- shared state
settings.set({ master_volume = 30 })
assert(settings.get().master_volume == 30)
settings.replace_from_raw({ master_volume = 90 })
assert(settings.get().master_volume == 90)

print("settings_test OK")
