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

