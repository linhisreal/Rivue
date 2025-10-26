--!strict
--!optimize 2

--[[
	Scheduler
    =========
	
	Job scheduling system for deferred and batched execution.
	
	@module scheduler

	@author Rivue

	@version 1.0.0

	Type Definitions:
    -----------------

		type QueueOptions = {
			mode: "micro" | "render" | "heartbeat"?
		}
		
		type JobHandle = {
			cancel: () -> ()
		}
		
		type Job = {
			fn: () -> (),
			cancelled: boolean
		}
	
	Public API:
    -----------
    
		queueJob(fn: () -> (), options?: QueueOptions) -> JobHandle
			--- Queues a job for execution with different scheduling modes:
			---   "micro" (default): Deferred via task.defer with deduplication
			---   "render": Next RenderStepped frame
			---   "heartbeat": Next Heartbeat frame
]]

type QueueOptions = {
	mode: ("micro" | "render" | "heartbeat")?,
}

type JobHandle = {
	cancel: () -> (),
}

type Job = {
	fn: () -> (),
	cancelled: boolean,
}

local RS = game:GetService("RunService")
local debugModule = require(script.Parent:WaitForChild("debug"))

