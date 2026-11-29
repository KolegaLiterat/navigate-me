-- step_job: a slice error finishes the job once (ok=false); later calls do not resume.
-- run.tick_gen recovers a playable segment via gen.segment.

local gen3 = require("game.logic.gen3")
local run_logic = require("game.logic.run")

do
	local job = gen3.begin_job(4242, 3, 135, {})
	job._test_error = "injected step_job failure"

	local done, def, meta = gen3.step_job(job)
	assert(done == true, "first step after inject must be done")
	assert(def == nil, "no def on slice error")
	assert(meta and meta.ok == false, "meta.ok must be false")
	assert(job.failed == true, "job marked failed")
	assert(job.co == nil, "dead co dropped")

	local done2, def2, meta2 = gen3.step_job(job)
	assert(done2 == true, "second step must still be done")
	assert(def2 == nil)
	assert(meta2 and meta2.ok == false)
	-- Must not recreate / resume a coroutine after failure.
	assert(job.co == nil, "failed job must not grow a new co")
end
print("step_job error → done ok=false OK")

do
	local run = run_logic.new(1601)
	assert(run.segments[1], "segment 1 exists")
	local entry = run.segments[1].gate_y or 135
	run.gen_job = gen3.begin_job(run.seed, 2, entry, {
		recent = run.motif_recent,
		used = run.motif_used,
	})
	run.gen_job._test_error = "injected step_job failure for run"

	run_logic.tick_gen(run, 1)

	assert(run.gen_job == nil, "gen_job cleared after failed slice")
	assert(run.segments[2] and run.segments[2].def, "sync fallback stored segment 2")
	local def = run.segments[2].def
	assert(def.gate_y and def.land, "playable def with land + gate")
end
print("run.tick_gen recovers after slice error OK")

print("gen3_step_job_test OK")
