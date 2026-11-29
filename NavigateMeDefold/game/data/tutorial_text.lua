-- Tutorial card copy. Each card is at most two short sentences.
-- Edit the lines here; the flow module only shows them.

local M = {}

-- Shown in order at the start of the lesson, before the ship moves.
-- Lesson 1 is the beam (the phase) and how to aim it.
-- Lesson 2 is rocks, then the heart. Lesson 3 is a whirl, then a current.
M.lessons = {
	[1] = {
		{
			id = "beam",
			lines = {
				"The ship follows the beam.",
				"Keep it over open water.",
			},
		},
		{
			id = "steer",
			lines = {
				"A, D or scroll moves it.",
				"The gate is not ahead.",
			},
		},
	},
	[2] = {
		{
			id = "rock",
			lines = {
				"Rocks take hull points.",
				"Steer around them.",
			},
		},
		{
			id = "heart",
			lines = {
				"A heart restores hull.",
				"Sail through it to heal.",
			},
		},
	},
	[3] = {
		{
			id = "whirl",
			lines = {
				"Whirlpools pull you in.",
				"Give them a wide berth.",
			},
		},
		{
			id = "current",
			lines = {
				"Currents push the ship.",
				"Use them or steer out.",
			},
		},
	},
}

M.done = {
	id = "done",
	lines = {
		"You can start the game!",
		"Choose START in the menu.",
	},
}

M.press_any = "PRESS ANY KEY"

function M.lesson(n)
	return M.lessons[n]
end

return M
