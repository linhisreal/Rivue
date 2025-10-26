--!strict
--!optimize 2

--[[
	Utilities
    =========
	
	Common utility functions for async operations, profiling, and text filtering.
	
	@module utils

	@author Rivue

	@version 1.0.0
	
	Type Definitions:
    -----------------

		type RafHandle = { stop: () -> () }
		type DebouncedHandle = { cancel: () -> () }
		type Profiler = {
			active: boolean,
			records: { [string]: number },
			start: (name: string) -> (),
			stop: (name: string) -> number?
		}
	
	Public API:
    -----------

		debounce(fn: (...any) -> (), ms: number) -> (...any) -> DebouncedHandle
			'Creates a debounced function that delays execution'
			
		throttle(fn: (...any) -> (), ms: number) -> (...any) -> ()
			'Creates a throttled function that executes at most once per interval'
			
		nextTick(fn: () -> ())
			'Defers execution to next micro-task'
			
		nextFrame(fn: () -> ())
			'Defers execution to next Heartbeat frame'
			
		useRaf(fn: (dt: number) -> ()) -> RafHandle
			'Runs a function every RenderStepped frame'
			
		filterForClient(player: Player, str: string) -> string
			'Filters text using TextService for chat/display'
			
		profiler: Profiler
			'Simple performance profiler'
			
		iterArray<T>(array: { T }) -> () -> (number?, T?)
			'Iterator for reactive arrays with ipairs-like syntax'
]]

type RafHandle = { stop: () -> () }
type DebouncedHandle = { cancel: () -> () }
type Profiler = {
	active: boolean,
	records: { [string]: number },
	start: (self: Profiler, name: string) -> (),
	stop: (self: Profiler, name: string) -> number?,
}

local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local debugModule = require(script.Parent:WaitForChild("debug"))

