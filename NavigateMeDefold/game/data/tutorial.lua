-- Three tutorial lessons on gen3 (fixed seeds, opts.tutorial). Started only from the menu.

local M = {}

-- Seeds chosen by script (can_clear + human_trials ≥ 16/20); filled in after the search.
M.lessons = {
	-- Seeds: script tools/find_tutorial_seeds.lua (can_clear + human ≥16/20).
	-- seed=1 for each: different entry_y / opts.tutorial → different motifs and forces.
	{
		id = 1,
		seed = 1,
		entry_y = 80, -- low → gate higher (|dy|≥40); open water, human 20/20
		gen_n = 1,
	},
	{
		id = 2,
		seed = 1,
		entry_y = 135, -- 3 loose rocks + heart; human 20/20
		gen_n = 1,
	},
	{
		id = 3,
		seed = 1, -- whirl whole on water (R=48, land_hits=0), current further along; human 20/20
		entry_y = 135,
		gen_n = 1,
	},
}

function M.count()
	return #M.lessons
end

function M.lesson(n)
	return M.lessons[n]
end

return M
