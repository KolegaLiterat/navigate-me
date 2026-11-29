-- Bridge to audio#script.
local M = {}

function M.post(message_id, data)
	msg.post("audio#script", message_id, data or {})
end

function M.play(name, data)
	local payload = data or {}
	payload.name = name
	M.post("play", payload)
end

function M.duck_world()
	M.post("beacons_stop")
	M.post("ambient_stop")
end

function M.restore_world()
	M.post("beacons_start")
	M.post("ambient_run")
end

return M
