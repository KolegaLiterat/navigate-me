-- Optional frame/section timing when boot_level.PERF is set.
-- Prints PERF lines to the engine log; does not affect gameplay.

local M = {}

local function now()
	if socket and socket.gettime then
		return socket.gettime()
	end
	return os.clock()
end

function M.begin_frame(self)
	if not (self.boot and self.boot.PERF) then
		return
	end
	self._perf = self._perf or {
		n = 0,
		sum = 0,
		max = 0,
		gc_sum = 0,
		gc_max = 0,
		sections = {},
	}
	self._perf_t0 = now()
	self._perf_gc0 = collectgarbage("count")
	self._perf_marks = {}
end

function M.mark(self, name)
	if not self._perf_t0 then
		return
	end
	self._perf_marks[name] = now()
end

function M.end_frame(self, tag)
	if not self._perf_t0 then
		return
	end
	local t1 = now()
	local ms = (t1 - self._perf_t0) * 1000
	local gc1 = collectgarbage("count")
	local dgc = gc1 - (self._perf_gc0 or gc1)
	local p = self._perf
	p.n = p.n + 1
	p.sum = p.sum + ms
	if ms > p.max then
		p.max = ms
	end
	p.gc_sum = p.gc_sum + dgc
	if dgc > p.gc_max then
		p.gc_max = dgc
	end
	local marks = self._perf_marks or {}
	local prev = self._perf_t0
	local order = { "run", "storm", "path", "shader", "hud" }
	local slow = ms > 40 and {} or nil
	for i = 1, #order do
		local name = order[i]
		local t = marks[name]
		if t then
			local sec = p.sections[name] or { sum = 0, max = 0, n = 0 }
			local dms = (t - prev) * 1000
			if slow then
				slow[#slow + 1] = string.format("%s=%.0f", name, dms)
			end
			sec.sum = sec.sum + dms
			sec.n = sec.n + 1
			if dms > sec.max then
				sec.max = dms
			end
			p.sections[name] = sec
			prev = t
		end
	end
	self._perf_t0 = nil
	if slow then
		print(string.format("PERF_SLOW tag=%s %.0fms gcΔ=%.0fKB %s", tostring(tag or "?"), ms, dgc, table.concat(slow, " ")))
	end
	-- Emit a rolling summary every 60 frames.
	if p.n % 60 == 0 then
		local avg = p.sum / p.n
		local parts = {
			string.format(
				"PERF tag=%s n=%d avg=%.2fms max=%.2fms gcΔavg=%.1fKB gcΔmax=%.1fKB",
				tostring(tag or "?"),
				p.n,
				avg,
				p.max,
				p.gc_sum / p.n,
				p.gc_max
			),
		}
		for name, sec in pairs(p.sections) do
			parts[#parts + 1] = string.format(
				"%s:avg=%.2f/max=%.2f",
				name,
				sec.sum / math.max(1, sec.n),
				sec.max
			)
		end
		print(table.concat(parts, " "))
		-- Reset window so later scenarios get fresh stats.
		p.n, p.sum, p.max, p.gc_sum, p.gc_max = 0, 0, 0, 0, 0
		p.sections = {}
	end
end

return M
