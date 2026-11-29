-- Interference field. Pure logic, no Defold API.
-- I = |Σ exp(i(k·r_i + phi_i))|² / N² ∈ [0, 1]

local M = {}

local function clamp01(v)
	if v < 0 then
		return 0
	end
	if v > 1 then
		return 1
	end
	return v
end

--- Interference intensity at a point (the lanes).
-- @param x number
-- @param y number
-- @param emitters table lista {x, y, phase}
-- @param k number wave number (2π / λ)
-- @return number ∈ [0, 1]
function M.intensity(x, y, emitters, k)
	local n = #emitters
	if n == 0 then
		return 0
	end
	local sum_re = 0
	local sum_im = 0
	for i = 1, n do
		local e = emitters[i]
		local dx = x - e.x
		local dy = y - e.y
		local r = math.sqrt(dx * dx + dy * dy)
		local ang = k * r + (e.phase or 0)
		sum_re = sum_re + math.cos(ang)
		sum_im = sum_im + math.sin(ang)
	end
	local inv_n2 = 1 / (n * n)
	return clamp01((sum_re * sum_re + sum_im * sum_im) * inv_n2)
end

--- Wave field (ripples): ψ = Σ cos(k·r − ω·t + φ).
function M.field(x, y, emitters, k, omega, t)
	local psi = 0
	for i = 1, #emitters do
		local e = emitters[i]
		local dx = x - e.x
		local dy = y - e.y
		local r = math.sqrt(dx * dx + dy * dy)
		psi = psi + math.cos(k * r - omega * t + (e.phase or 0))
	end
	return psi
end

local TWO_PI = math.pi * 2

local function dist(x, y, e)
	local dx = x - e.x
	local dy = y - e.y
	return math.sqrt(dx * dx + dy * dy)
end

--- Interference row number (for 2 masts):
-- m = round((k·(r0 − r1) − (φ1 − φ0)) / 2π)
-- Jasne tory to full m.
function M.band_index(x, y, emitters, k)
	if #emitters < 2 then
		return 0
	end
	local e0 = emitters[1]
	local e1 = emitters[2]
	local r0 = dist(x, y, e0)
	local r1 = dist(x, y, e1)
	local dphi = (e1.phase or 0) - (e0.phase or 0)
	local m = (k * (r0 - r1) - dphi) / TWO_PI
	return math.floor(m + 0.5)
end

return M
