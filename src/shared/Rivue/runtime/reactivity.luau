--!strict
--!optimize 2

--[[
	Reactivity.luau
    ===============
	
	Provides reactive state management with automatic dependency tracking.
	Implements a Vue 3-inspired reactivity system for Roblox.
	
	@module reactivity

	@author Rivue

	@version 1.0.0
]]

-- Type definitions
type EffectScheduler = (fn: () -> ()) -> ()

type EffectOptions = {
	scheduler: EffectScheduler?,
	lazy: boolean?,
}

type Dep = { [Effect]: boolean }

type Effect = {
	fn: (...any) -> ...any,
	scheduler: EffectScheduler?,
	deps: { Dep },
	active: boolean,
	run: (...any) -> ...any,
	stop: (self: Effect) -> (),
}

type Ref<T> = {
	_is_ref: boolean,
	value: T,
}

type ComputedRef<T> = {
	get: () -> T,
	value: T,
}

type WatchCallback = (newValue: any, oldValue: any, onCleanup: (fn: () -> ()) -> ()) -> ()

type WatchOptions = {
	immediate: boolean?,
	deep: boolean?,
	flush: ("pre" | "post" | "sync")?, -- Flush timing: "pre" (before render), "post" (after render), "sync" (immediate)
}

type WatchStopHandle = () -> ()

-- Module imports
local scheduler = require(script.Parent:WaitForChild("scheduler")) :: any
local debugModule = require(script.Parent:WaitForChild("debug"))
local utils = require(script.Parent:WaitForChild("utils"))
local RunService = game:GetService("RunService")

-- CRITICAL: Do NOT use weak keys for depMap - the raw table must stay in memory
-- or trigger() won't find dependencies after garbage collection
-- CRITICAL: Do NOT use weak keys for depMap - the raw table must stay in memory
-- or trigger() won't find dependencies after garbage collection
local depMap: { [any]: { [any]: Dep } } = {}
local effectStack: { Effect } = {}
local activeEffect: Effect? = nil

-- Effect scope management for grouping effects and batch cleanup
type EffectScope = {
	active: boolean,
	effects: { Effect },
	cleanups: { () -> () },
	scopes: { EffectScope },
	parent: EffectScope?,
	run: <T>(self: EffectScope, fn: () -> T) -> T?,
	stop: (self: EffectScope) -> (),
}

