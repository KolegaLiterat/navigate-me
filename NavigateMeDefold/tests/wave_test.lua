local wave = require("game.logic.wave")
local config = require("game.data.config")

local TWO_PI = math.pi * 2
local k = config.WAVE_K
local left = config.MAST_LEFT
local right = config.MAST_RIGHT
-- Point on the mast perpendicular bisector (equal distance; masts vertical → y = center).
local mx = 200
local my = (left.y + right.y) * 0.5

local function emitters(phase1)
	return {
		{ x = left.x, y = left.y, phase = 0 },
		{ x = right.x, y = right.y, phase = phase1 },
	}
end

local i0 = wave.intensity(mx, my, emitters(0), k)
assert(math.abs(i0 - 1) < 1e-6, "equal phases on bisector should give I=1, got " .. tostring(i0))

local i_pi = wave.intensity(mx, my, emitters(math.pi), k)
assert(math.abs(i_pi - 0) < 1e-6, "phase π on bisector should give I=0, got " .. tostring(i_pi))

local i_2pi = wave.intensity(mx, my, emitters(TWO_PI), k)
assert(math.abs(i_2pi - i0) < 1e-6, "phase 2π should match phase 0")

-- Values zawsze w [0, 1]
for ph = 0, 20 do
	local phase = ph * 0.4
	for yi = 0, 10 do
		local y = yi * 20
		for xi = 0, 10 do
			local x = xi * 40
			local I = wave.intensity(x, y, emitters(phase), k)
			assert(I >= 0 and I <= 1, "I out of range: " .. tostring(I))
		end
	end
end

-- field returns a finished count
local psi = wave.field(mx, my, emitters(0.5), k, config.WAVE_OMEGA, 1.25)
assert(psi == psi, "field NaN")
assert(math.abs(psi) <= 2 + 1e-6, "field magnitude unexpected: " .. tostring(psi))

-- band_index: steady along jednego toru, different o 1 for neighboring.
local em = emitters(0)
local m_ref = wave.band_index(80, 135, em, k)
local same = 0
for x = 60, 200, 8 do
	-- szukaj y on this samym m (sample w pionie)
	local found = false
	for y = 40, 230, 1 do
		if wave.band_index(x, y, em, k) == m_ref then
			local I = wave.intensity(x, y, em, k)
			if I > 0.85 then
				same = same + 1
				found = true
				break
			end
		end
	end
	assert(found, "band_index should stay constant along a bright lane at x=" .. x)
end
assert(same >= 10, "expected many samples on same band")

-- Neighbor lane: y offset at a constant x → m differs by 1.
local y_on = nil
for y = 40, 230 do
	if wave.band_index(100, y, em, k) == m_ref and wave.intensity(100, y, em, k) > 0.9 then
		y_on = y
		break
	end
end
assert(y_on, "need a bright point on reference band")
local neighbor = nil
for dy = 1, 80 do
	local m2 = wave.band_index(100, y_on + dy, em, k)
	if math.abs(m2 - m_ref) == 1 then
		neighbor = m2
		break
	end
	m2 = wave.band_index(100, y_on - dy, em, k)
	if math.abs(m2 - m_ref) == 1 then
		neighbor = m2
		break
	end
end
assert(neighbor, "adjacent band should differ by 1")
print("band_index OK")

print("wave_test OK")
