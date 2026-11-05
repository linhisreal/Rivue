--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local Types = require("./types")

type QueueOptions = Types.QueueOptions
type JobHandle = Types.JobHandle

type Job = {
	fn: () -> (),
	cancelled: boolean,
	holders: number,
}

local RunService = game:GetService("RunService")
local debugModule = require("./debug")

local scheduler = {}

const MAX_JOB_RUNS = 100
-- Roblox errors once deferred threads defer more than 80 levels deep, so we stop short and
-- hand the rest to the next Heartbeat, which starts again from zero (the re-entrancy limit in
-- https://create.roblox.com/docs/scripting/events/deferred)
const MAX_DEFER_DEPTH = 60

local deferDepth = 0
local overflow: { thread | () -> () } = {}

local function runOverflow(): ()
	local items = overflow
	overflow = {}
	for _, item in items do
		task.spawn(item)
	end
end

local function defer(item: thread | () -> ()): ()
	local depth = deferDepth + 1
	if depth > MAX_DEFER_DEPTH then
		table.insert(overflow, item)
		if #overflow == 1 then
			RunService.Heartbeat:Once(runOverflow)
		end
		return
	end
	task.defer(function()
		local previous = deferDepth
		deferDepth = depth
		if type(item) == "function" or coroutine.status(item) == "suspended" then
			task.spawn(item)
		end
		deferDepth = previous
	end)
end

-- callers that queued the same fn share one job, and it's only cancelled once every holder lets go
local function holdJob(job: Job, queued: { [() -> ()]: Job }): JobHandle
	local released = false
	return {
		cancel = function()
			if released then
				return
			end
			released = true
			job.holders -= 1
			if job.holders > 0 then
				return
			end
			job.cancelled = true
			if queued[job.fn] == job then
				queued[job.fn] = nil
			end
		end,
	}
end

local function enqueue(fn: () -> (), queue: { Job }, queued: { [() -> ()]: Job }): (Job, boolean)
	local existing = queued[fn]
	if existing then
		existing.holders += 1
		return existing, false
	end
	local job: Job = { fn = fn, cancelled = false, holders = 1 }
	queued[fn] = job
	table.insert(queue, job)
	return job, true
end

-- jobs reuse one idle coroutine instead of spawning a thread each, like GoodSignal's free runner;
-- a job that yields keeps its runner, and the next job gets a fresh one
local freeRunner: thread? = nil

local function runOnRunner(label: string, fn: () -> ()): ()
	local runner = freeRunner
	freeRunner = nil
	debugModule.safeCall(label, fn :: () -> ...unknown)
	freeRunner = runner
end

local function runnerLoop(label: string, fn: () -> ()): ()
	runOnRunner(label, fn)
	while true do
		runOnRunner(coroutine.yield())
	end
end

local function runJob(label: string, fn: () -> ()): ()
	local runner = freeRunner
	if not runner then
		runner = coroutine.create(runnerLoop)
		freeRunner = runner
	end
	task.spawn(runner :: thread, label, fn)
end

type FrameMode = "render" | "heartbeat"
local frameQueues: { [FrameMode]: { Job } } = { render = {}, heartbeat = {} }
local frameQueued: { [FrameMode]: { [() -> ()]: Job } } = { render = {}, heartbeat = {} }
local frameScheduled: { [FrameMode]: boolean } = { render = false, heartbeat = false }

local function flushFrame(mode: FrameMode): ()
	frameScheduled[mode] = false
	local q = frameQueues[mode]
	frameQueues[mode] = {}
	table.clear(frameQueued[mode])

	for _, job in q do
		if not job.cancelled then
			debugModule.safeCall(`{mode} job`, job.fn :: () -> ...unknown)
		end
	end
end

local function queueFrameJob(mode: FrameMode, fn: () -> ()): JobHandle
	local queued = frameQueued[mode]
	local job = enqueue(fn, frameQueues[mode], queued)
	if not frameScheduled[mode] then
		frameScheduled[mode] = true
		-- PreRender never fires on a server
		local event = if mode == "render" and RunService:IsClient() then RunService.PreRender else RunService.Heartbeat
		event:Once(function()
			flushFrame(mode)
		end)
	end
	return holdJob(job, queued)
end

export type UpdateJob = {
	id: number,
	run: () -> (),
}

local microQueue: { Job } = {}
-- a queue and its spare swap on every run, so jobs queued while one runs land in the other table
-- and neither gets reallocated
local microSpare: { Job } = {}
local microQueued: { [() -> ()]: Job } = {}
local updateQueue: { UpdateJob } = {}
local updateSpare: { UpdateJob } = {}
local updateQueued: { [UpdateJob]: true } = {}
local tickQueue: { thread | () -> () } = {}
local flushScheduled = false
local isFlushing = false
local flushThread: thread? = nil
local runCounts: { [unknown]: number } = {}

local function byId(a: UpdateJob, b: UpdateJob): boolean
	return a.id < b.id
end

local function withinRunLimit(key: unknown): boolean
	local count = (runCounts[key] or 0) + 1
	runCounts[key] = count
	if count == MAX_JOB_RUNS + 1 then
		warn(
			"[Rivue] An effect or update kept re-queuing itself, so the scheduler stopped it. Check for state that two effects write back and forth."
		)
	end
	return count <= MAX_JOB_RUNS
end

local function runMicroJobs(): ()
	local q = microQueue
	microQueue = microSpare
	microSpare = q
	table.clear(microQueued)
	for _, job in q do
		if not job.cancelled and withinRunLimit(job.fn) then
			runJob("queued job", job.fn)
		end
	end
	table.clear(q)
end

local function runUpdates(): ()
	local q = updateQueue
	updateQueue = updateSpare
	updateSpare = q
	-- ids grow from parent to child, so parents render first, as in Vue's flushJobs
	-- (https://github.com/vuejs/core/blob/main/packages/runtime-core/src/scheduler.ts)
	table.sort(q, byId)
	for _, job in q do
		updateQueued[job] = nil
		if withinRunLimit(job) then
			debugModule.safeCall("component update", job.run :: () -> ...unknown)
		end
	end
	table.clear(q)
end

-- one flush:
--   1. run queued effects and jobs until none are left
--   2. render the queued component updates in id order, then go back to 1 for what they queued
--   3. once both queues are empty, resume nextTick callbacks and waiting threads
local function flush(): ()
	flushScheduled = false
	isFlushing = true
	flushThread = coroutine.running()
	while #microQueue > 0 or #updateQueue > 0 do
		if #microQueue > 0 then
			runMicroJobs()
		else
			runUpdates()
		end
	end
	isFlushing = false
	flushThread = nil
	-- the re-queue limit counts per flush
	table.clear(runCounts)

	local ticks = tickQueue
	tickQueue = {}
	for _, item in ticks do
		if type(item) == "function" or coroutine.status(item) == "suspended" then
			task.spawn(item)
		end
	end
end

local function scheduleFlush(): ()
	if not flushScheduled and not isFlushing then
		flushScheduled = true
		defer(flush)
	end
end

local function queueMicro(fn: () -> ()): Job
	local job, added = enqueue(fn, microQueue, microQueued)
	if added then
		scheduleFlush()
	end
	return job
end

function scheduler.queueJob(fn: () -> (), opts: QueueOptions?): JobHandle
	local mode = if opts and opts.mode then opts.mode else "micro"
	if debugModule.enabled then
		debugModule.log("Scheduler", "Queueing job", { mode = mode })
	end
	if mode == "render" or mode == "heartbeat" then
		return queueFrameJob(mode, fn)
	end
	return holdJob(queueMicro(fn), microQueued)
end

function scheduler.queueEffect(fn: () -> ()): ()
	queueMicro(fn)
end

--- queues a component re-render; updates are batched and run parents first, so a child its parent
--- re-renders in the same flush renders once
function scheduler.queueUpdate(job: UpdateJob): ()
	if updateQueued[job] then
		return
	end
	updateQueued[job] = true
	table.insert(updateQueue, job)
	scheduleFlush()
end

--- runs fn once pending effects and updates are done, or without fn, yields until then
--- (effects and updates those queue run first too)
function scheduler.nextTick(fn: (() -> ())?): ()
	if fn then
		table.insert(tickQueue, fn)
		scheduleFlush()
		return
	end
	local thread = coroutine.running()
	-- a component update calling nextTick() runs on the flush thread itself, and the tick queue only
	-- drains when this flush ends, so waiting there would never resume
	if thread == flushThread then
		defer(thread)
	else
		table.insert(tickQueue, thread)
		scheduleFlush()
	end
	coroutine.yield()
end

return scheduler
