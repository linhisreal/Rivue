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

local scopeStack: { EffectScope } = {}
local activeScope: EffectScope? = nil

--- Creates an effect scope for grouping effects and enabling batch cleanup
--- Useful for plugin systems, composable lifecycle management
--- @param detached boolean? -- If true, scope won't be collected by parent scope
--- @return EffectScope -- Effect scope object with run() and stop() methods
local function effectScope(detached: boolean?): EffectScope
	local scope: EffectScope = {
		active = true,
		effects = {},
		cleanups = {},
		scopes = {},
		parent = if detached then nil else activeScope,
		run = nil :: any,
		stop = nil :: any,
	}

	function scope:run<T>(fn: () -> T): T?
		if not self.active then
			debugModule.log("Reactivity", "Cannot run() on inactive effect scope")
			return nil
		end

		-- Push this scope onto the stack
		table.insert(scopeStack, self)
		activeScope = self

		local ok, result = pcall(fn)

		-- Pop the scope
		table.remove(scopeStack)
		activeScope = scopeStack[#scopeStack]

		if not ok then
			debugModule.log("Reactivity", "Error in effect scope", { error = result })
			return nil
		end

		return result
	end

	function scope:stop()
		if not self.active then
			return
		end

		self.active = false

		-- Stop all child scopes first
		for _, childScope in ipairs(self.scopes) do
			childScope:stop()
		end

		-- Stop all effects in this scope
		for _, eff in ipairs(self.effects) do
			eff:stop()
		end

		-- Run all cleanup callbacks
		for _, cleanup in ipairs(self.cleanups) do
			pcall(cleanup)
		end

		-- Clear arrays
		self.effects = {}
		self.cleanups = {}
		self.scopes = {}
	end

	-- Register with parent scope if not detached
	if scope.parent then
		table.insert(scope.parent.scopes, scope)
	end

	return scope
end

--- Returns the currently active effect scope (or nil if none)
--- @return EffectScope? -- Current scope or nil
local function getCurrentScope(): EffectScope?
	return activeScope
end

--- Registers a cleanup callback on the current active effect scope
--- Called when the scope is stopped (e.g., component unmount)
--- @param fn () -> () -- Cleanup callback
--- @param failSilently boolean? -- If true, don't warn when no active scope (default: false)
local function onScopeDispose(fn: () -> (), failSilently: boolean?)
	if not activeScope then
		if not failSilently and RunService and RunService:IsStudio() then
			debugModule.log("Reactivity", "onScopeDispose called without an active effect scope")
		end
		return
	end

	table.insert(activeScope.cleanups, fn)
end

--- Checks if a value is a table
--- @param t any -- Value to check
--- @return boolean -- True if value is a table
local function isTable(t: any): boolean
	return type(t) == "table"
end

--- Checks if a value is a function
--- @param f any -- Value to check
--- @return boolean -- True if value is a function
local function isFunction(f: any): boolean
	return type(f) == "function"
end

-- Reactivity markers (stored with weak keys to avoid memory leaks)
local rawMarker: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local reactiveMarker: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
local readonlyMarker: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any
-- local shallowRefMarker: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

--- Marks an object as raw (non-reactive)
--- Prevents the object from being converted to a reactive proxy
--- @param obj T -- Object to mark as raw
--- @return T -- The same object, now marked as raw
local function markRaw<T>(obj: T): T
	if type(obj) == "table" then
		(rawMarker :: any)[obj] = true
	end
	return obj
end

--- Unwraps a proxy to get the original object
--- Returns the original non-proxy object from reactive/readonly/shallow proxies
--- @param obj T -- Proxy or raw object
--- @return T -- Original object (non-proxy)
local function toRaw<T>(obj: T): T
	-- If it's marked with the original object reference, return that
	local original = (reactiveMarker :: any)[obj]
	if original then
		return original
	end
	-- Otherwise return as-is (already raw or primitive)
	return obj
end

--- Checks if a value is a reactive proxy (created by reactive or shallowReactive)
--- @param value any -- Value to check
--- @return boolean -- True if value is a reactive proxy
local function isReactive(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	return (reactiveMarker :: any)[value] ~= nil
end

--- Checks if a value is a readonly proxy
--- @param value any -- Value to check
--- @return boolean -- True if value is readonly
local function isReadonly(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	return (readonlyMarker :: any)[value] == true
end

--- Checks if a value is a proxy (reactive or readonly)
--- @param value any -- Value to check
--- @return boolean -- True if value is any kind of proxy
local function isProxy(value: any): boolean
	return isReactive(value) or isReadonly(value)
end

--- Creates a reactive effect that tracks dependencies and re-runs on changes
--- @param fn (...any) -> ...any -- Effect function to execute
--- @param opts EffectOptions? -- Optional scheduler and lazy execution settings
--- @return Effect -- Effect object with run and stop methods
local function createEffect(fn: (...any) -> ...any, opts: EffectOptions?): Effect
	local options: EffectOptions = opts or {}
	local effect: Effect = {
		fn = fn,
		scheduler = options.scheduler,
		deps = {},
		active = true,
		run = nil :: any,
		stop = nil :: any,
	}
	local function run(...: any): ...any
		if not effect.active then
			return fn(...)
		end

		-- Profile effect execution for performance monitoring
		local effectName = "effect_" .. tostring(effect)
		if utils.profiler.active then
			utils.profiler:start(effectName)
		end

		-- This ensures fresh dependency tracking on each execution (Vue 3 pattern)
		for _, dep in ipairs(effect.deps) do
			(dep :: any)[effect] = nil
		end
		effect.deps = {}

		table.insert(effectStack, effect)
		activeEffect = effect
		local ok, res = pcall(fn, ...)
		table.remove(effectStack)
		activeEffect = effectStack[#effectStack]

		if utils.profiler.active then
			utils.profiler:stop(effectName)
		end

		if not ok then
			debugModule.log("Reactivity", "Reactive effect error", { error = res })
		end
		return res
	end
	function effect:stop()
		if not self.active then
			return
		end
		self.active = false
		for _, dep in ipairs(self.deps) do
			(dep :: any)[self] = nil
		end
		self.deps = {}
	end
	effect.run = run

	-- Register effect with current scope (if any)
	if activeScope then
		table.insert(activeScope.effects, effect)
	end

	if not options.lazy then
		if effect.scheduler then
			effect.scheduler(effect.run)
		else
			(scheduler :: any).queueJob(effect.run)
		end
	end
	return effect
end

--- Tracks access to a property for reactive dependency collection
--- @param target any -- Object being accessed
--- @param key any -- Property key being accessed
local function track(target: any, key: any)
	if not activeEffect then
		return
	end
	local deps = depMap[target]
	if not deps then
		deps = {}
		depMap[target] = deps
	end
	local dep = deps[key]
	if not dep then
		dep = {} :: any
		deps[key] = dep
	end
	if not dep[activeEffect :: any] then
		dep[activeEffect :: any] = true
		table.insert((activeEffect :: Effect).deps, dep)
	end
end

--- Triggers all effects that depend on a property
--- @param target any -- Object that changed
--- @param key any -- Property key that changed
local function trigger(target: any, key: any)
	local deps = depMap[target]
	if not deps then
		return
	end
	local dep = deps[key]
	if not dep then
		return
	end
	for eff: any, _ in pairs(dep) do
		if eff.scheduler then
			eff.scheduler(eff.run)
		else
			(scheduler :: any).queueJob(eff.run)
		end
	end
end

