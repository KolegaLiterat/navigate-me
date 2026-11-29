-- Hull HP, invulnerability, teleport after a hit streak, and healing. Pure logic, no Defold API.

local config = require("game.data.config")

local M = {}

function M.new(opts)
	opts = opts or {}
	local max_hp = opts.max_hp or config.SHIP_HP or 10
	local hp = opts.hp or max_hp
	if hp > max_hp then
		hp = max_hp
	end
	return {
		hp = hp,
		max_hp = max_hp,
		invuln = 0,
		t = 0,
		recent_hits = {}, -- czasy hits (okno TELEPORT_WINDOW)
		hit_marks = {}, -- { segment, x, y, kind }
		tow_flash = 0,
		hud_flash = 0,
	}
end

function M.tick(hull, dt)
	if not hull then
		return
	end
	hull.t = (hull.t or 0) + dt
	if (hull.invuln or 0) > 0 then
		hull.invuln = math.max(0, hull.invuln - dt)
	end
	if (hull.tow_flash or 0) > 0 then
		hull.tow_flash = math.max(0, hull.tow_flash - dt)
	end
	if (hull.hud_flash or 0) > 0 then
		hull.hud_flash = math.max(0, hull.hud_flash - dt)
	end
end

function M.can_damage(hull)
	return hull and (hull.hp or 0) > 0 and (hull.invuln or 0) <= 0
end

local function start_invuln(hull)
	hull.invuln = config.HIT_INVULN or 1.5
	hull.hud_flash = config.UI and config.UI.HIT_FLASH or 0.35
end

--- A hit (−1 HP). Returns { damaged, died, hp, tow }.
function M.apply_hit(hull, x, y, opts)
	opts = opts or {}
	if not hull or (hull.hp or 0) <= 0 then
		return { damaged = false, died = true, hp = 0 }
	end
	if (hull.invuln or 0) > 0 then
		return { damaged = false, died = false, hp = hull.hp }
	end
	hull.hp = hull.hp - 1
	start_invuln(hull)
	local mark = {
		segment = opts.segment or 1,
		x = x,
		y = y,
		kind = opts.cause or "hit",
	}
	hull.hit_marks[#hull.hit_marks + 1] = mark

	-- A burst of hits in a short time (e.g. dead bay) → teleport.
	local now = hull.t or 0
	local window = config.TELEPORT_WINDOW or 5
	local kept = {}
	local hits = hull.recent_hits or {}
	for i = 1, #hits do
		if now - hits[i] <= window then
			kept[#kept + 1] = hits[i]
		end
	end
	kept[#kept + 1] = now
	hull.recent_hits = kept
	local tow = false
	if #kept >= (config.TELEPORT_HITS or 3) then
		tow = true
		hull.recent_hits = {}
	end

	local died = hull.hp <= 0
	return { damaged = true, died = died, hp = hull.hp, tow = tow, mark = mark }
end

--- Teleport to the start of the segment (free). Returns { died, hp }.
function M.apply_tow(hull)
	if not hull then
		return { died = true, hp = 0 }
	end
	hull.tow_flash = 0.45
	hull.recent_hits = {}
	hull.invuln = math.max(hull.invuln or 0, config.TELEPORT_INVULN or 1.0)
	return { died = (hull.hp or 0) <= 0, hp = hull.hp }
end

function M.heal(hull, amount)
	if not hull then
		return 0
	end
	local add = amount or config.PICKUP_HEAL or 2
	local before = hull.hp or 0
	hull.hp = math.min(hull.max_hp or config.SHIP_HP or 10, before + add)
	return hull.hp - before
end

--- Visual damage step (0-4) from the fraction of SHIP_HP lost.
local function frac(hp)
	return (hp or 0) / (config.SHIP_HP or 10)
end

function M.damage_tier(hp)
	local f = frac(hp)
	if f >= 0.95 then
		return 0
	end
	if f >= 0.75 then
		return 1
	end
	if f >= 0.55 then
		return 2
	end
	if f >= 0.35 then
		return 3
	end
	return 4
end

function M.has_flame1(hp)
	return (hp or 0) > 0 and frac(hp) <= 0.6
end

function M.has_flame2(hp)
	return (hp or 0) > 0 and frac(hp) <= 0.3
end

function M.has_smoke(hp)
	return (hp or 0) > 0 and frac(hp) <= 0.3
end

return M
