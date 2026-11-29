local audio_map = require("game.logic.audio_map")
local config = require("game.data.config")
local wave = require("game.logic.wave")
local level = require("game.logic.level")

local beat_max = config.BEACON_BEAT_MAX_HZ or 6
local base = config.BEACON_BASE_HZ or 220
local opts = { beat_max_hz = beat_max, base_hz = base }

-- Center of the bright beams → no throb (speed 1).
local s_bright = audio_map.beacon_speed(1, opts)
assert(math.abs(s_bright - 1) < 1e-9, "bright speed=" .. tostring(s_bright))
assert(audio_map.beat_hz(1, beat_max) == 0)

-- Ciemny pas → max ~6 Hz → speed ≈ 1 + 6/220.
local s_dark = audio_map.beacon_speed(0, opts)
local expect_dark = 1 + beat_max / base
assert(math.abs(s_dark - expect_dark) < 1e-9, "dark speed=" .. tostring(s_dark))
assert(math.abs(audio_map.beat_hz(0, beat_max) - beat_max) < 1e-9)

-- Half intensity → half dudnienia.
local s_mid = audio_map.beacon_speed(0.5, opts)
assert(math.abs(s_mid - (1 + (beat_max * 0.5) / base)) < 1e-9)

-- Smoothing: krok w side celu, not przeskok.
local sm = audio_map.smooth(1.0, expect_dark, 1 / 30, 8)
assert(sm > 1.0 and sm < expect_dark, "smooth mid=" .. tostring(sm))

-- Mapowanie korzysta z tej samej intensity co ship_test (wave.intensity).
local emitters0 = level.emitters_from_phase(0)
local I = wave.intensity(80, 135, emitters0, config.WAVE_K)
local sp = audio_map.beacon_speed(I, opts)
assert(sp >= 1 and sp <= expect_dark + 1e-9, "I-mapped speed=" .. tostring(sp))

-- proximity: full / zero / center
assert(audio_map.proximity_gain(0, 10, 25) == 1)
assert(audio_map.proximity_gain(10, 10, 25) == 1)
assert(audio_map.proximity_gain(25, 10, 25) == 0)
assert(math.abs(audio_map.proximity_gain(17.5, 10, 25) - 0.5) < 1e-9)

-- Wir: full w R, 0 at 2.5R
local R = 48
assert(audio_map.whirl_gain(0, R) == 1)
assert(audio_map.whirl_gain(R, R) == 1)
assert(audio_map.whirl_gain(2.5 * R, R) == 0)
assert(audio_map.whirl_gain(3 * R, R) == 0)
local mid_w = audio_map.whirl_gain(R + 0.5 * (2.5 * R - R), R)
assert(math.abs(mid_w - 0.5) < 1e-9, "whirl mid=" .. tostring(mid_w))

-- Nearest whirl
local pools = { { x = 100, y = 100, R = R }, { x = 400, y = 100, R = R } }
assert(audio_map.nearest_whirl_gain(100, 100, pools) == 1)
assert(audio_map.nearest_whirl_gain(250, 100, pools) == 0)

-- Current: dystans w x; poza y → cisza
local zone = { x1 = 200, x2 = 260, y1 = 100, y2 = 160, vy = 20 }
assert(audio_map.current_band_dist(230, 130, zone) == 0)
assert(audio_map.current_band_dist(180, 130, zone) == 20)
assert(audio_map.current_band_dist(230, 50, zone) == math.huge)
assert(audio_map.current_gain(0, 30) == 1)
assert(audio_map.current_gain(30 * 2.5, 30) == 0)
assert(audio_map.nearest_current_gain(230, 130, { zone }) == 1)
assert(audio_map.nearest_current_gain(230, 50, { zone }) == 0)

-- Thunder: min 0.3 far away, 1 at the center
assert(math.abs(audio_map.thunder_gain(0, 56) - 1) < 1e-9)
assert(math.abs(audio_map.thunder_gain(2.5 * 56, 56) - 0.3) < 1e-9)
local tg = audio_map.thunder_gain(56, 56)
assert(tg > 0.3 and tg < 1, "thunder mid=" .. tostring(tg))

print("audio_map OK")
