--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local RunService = game:GetService("RunService")
local Types = require("./types")
local componentModule = require("./component")
local reactivity = require("./reactivity")

type Props = Types.Props
type Child = Types.Child
type Ref<T> = Types.Ref<T>
type ComputedRef<T> = Types.ComputedRef<T>
type SetupContext = Types.SetupContext

export type ModelOptions = {
	--- the prop holding the value ("modelValue" by default)
	name: string?,
	--- the event emitted on write ("update:<name>" by default)
	event: string?,
}

local composables = {}

function composables.useAttrs(): Props
	local instance = componentModule.getCurrentInstance()
	if not instance then
		error("[Rivue] useAttrs() must be called in setup()", 2)
	end
	return instance.attrs
end

function composables.useSlots(): { Child }
	local instance = componentModule.getCurrentInstance()
	if not instance then
		error("[Rivue] useSlots() must be called in setup()", 2)
	end
	return instance.slots
end

function composables.defineModel<T>(options: ModelOptions?): (props: Props, context: SetupContext) -> Ref<T>
	local opts: ModelOptions = options or {}
	local propName = opts.name or "modelValue"
	local eventName = opts.event or `update:{propName}`

	return function(props: Props, context: SetupContext): Ref<T>
		local localValue: T? = nil
		return reactivity.customRef(function(track, trigger)
			return {
				get = function(): T
					track()
					local passed = props[propName]
					if passed ~= nil then
						return passed
					end
					return localValue :: T
				end,
				set = function(value: T)
					localValue = value
					context.emit(eventName, value)
					trigger()
				end,
			}
		end)
	end
end

function composables.useModel<T>(props: Props, context: SetupContext, name: string?): Ref<T>
	local options: ModelOptions = { name = name }
	return composables.defineModel(options)(props, context)
end

function composables.useTheme<T>(): T?
	local current = componentModule.getCurrentInstance()

	while current do
		local theme = current.provides.theme
		if theme ~= nil then
			return theme :: T
		end
		current = current.parent
	end

	return nil
end

--- styleFactory gets an empty table when no theme is provided
function composables.useStyles<Theme, Styles>(styleFactory: (theme: Theme) -> Styles): ComputedRef<Styles>
	local provided = composables.useTheme() :: unknown

	return reactivity.computed(function(): Styles
		local theme = reactivity.unref(provided :: any) :: Theme?
		return styleFactory(theme or ({} :: any))
	end)
end

export type AsyncOptions<T> = {
	--- run once straight away with `args` (on by default)
	immediate: boolean?,
	args: { any }?,
	--- what `data` holds before the first result arrives
	initial: T?,
	--- hold a surrounding Suspense on its fallback while loading (on by default)
	suspense: boolean?,
	silent: boolean?,
}

export type AsyncState<T> = {
	data: Ref<T?>,
	loading: Ref<boolean>,
	error: Ref<any>,
	run: (...any) -> (),
	refresh: () -> (),
}

function composables.useAsync<T>(fn: (...any) -> T, options: AsyncOptions<T>?): AsyncState<T>
	local opts: AsyncOptions<T> = options or {}
	local data = reactivity.shallowRef(opts.initial :: T?)
	local loading = reactivity.ref(false)
	local err = reactivity.shallowRef(nil :: any)
	local latest = 0
	local lastArgs = table.pack(table.unpack(opts.args or {}))
	local disposed = false

	local suspense: Types.SuspenseContext? = nil
	if opts.suspense ~= false and componentModule.getCurrentInstance() then
		suspense = componentModule.inject("suspense") :: Types.SuspenseContext?
	end
	local holdingSuspense = false
	local function releaseSuspense()
		if holdingSuspense and suspense then
			holdingSuspense = false
			suspense.resolve()
		end
	end

	local function run(...: any)
		latest += 1
		local id = latest
		lastArgs = table.pack(...)
		loading.value = true
		err.value = nil
		if suspense and not holdingSuspense then
			holdingSuspense = true
			suspense.register()
		end
		task.spawn(function(...: any)
			local ok, result = pcall(fn, ...)
			-- a later call or an unmount made this result stale
			if disposed or id ~= latest then
				return
			end
			if ok then
				data.value = result
			else
				err.value = if result == nil then "[Rivue] useAsync failed without an error message" else result
				if not opts.silent and RunService:IsStudio() then
					warn(`[Rivue] useAsync failed: {result}`)
				end
			end
			loading.value = false
			releaseSuspense()
		end, ...)
	end

	reactivity.onScopeDispose(function()
		disposed = true
		releaseSuspense()
	end, true)

	if opts.immediate ~= false then
		run(table.unpack(lastArgs, 1, lastArgs.n))
	end

	return {
		data = data,
		loading = loading,
		error = err,
		run = run,
		refresh = function()
			run(table.unpack(lastArgs, 1, lastArgs.n))
		end,
	}
end

return composables
