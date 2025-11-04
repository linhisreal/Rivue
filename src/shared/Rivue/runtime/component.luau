--!strict
--!optimize 2
--!native

--[[
	component.luau
	==============
	
	Component instance lifecycle management with prop schema validation, dependency injection,
	and lifecycle hook registration for Vue.js-inspired component architecture.

    @module directives

	@author Rivue

	@version 1.0.0
	
	
	Type Definitions:
	-----------------
	
	type PropSchema = {
		[string]: {
			type: string?,          -- Expected type: "string" | "number" | "boolean" | "function" | "table"
			required: boolean?      -- Whether prop is required
		}
	}
	
	type ComponentDef = {
		__is_component: boolean,
		setup: ((props: any, ctx: ComponentContext) -> any)?,
		render: ((props: any) -> VNode)?,
		props: PropSchema?,
		__name: string?
	}
	
	type ComponentInstance = {
		vnode: VNode,
		type: ComponentDef,
		props: { [string]: any },
		parent: ComponentInstance?,
		provides: { [string]: any },
		isMounted: boolean,
		subTree: VNode?,
		el: Instance?,
		cleanupCbs: { () -> () },
		mountedCbs: { () -> () },
		updatedCbs: { () -> () },
		unmountedCbs: { () -> () },
		slots: { VNode },
		pendingJobs: { any },
		setupComponent: (self: ComponentInstance) -> (),
		runMounted: (self: ComponentInstance) -> (),
		runUpdated: (self: ComponentInstance) -> (),
		runUnmounted: (self: ComponentInstance) -> ()
	}
	
	type ComponentContext = {
		emit: (eventName: string, ...any) -> (),
		provide: (key: string, value: any) -> (),
		inject: (key: string, default: any?) -> any?,
		slots: { VNode },
		onUnmounted: (fn: () -> ()) -> ()
	}
	
	Public API:
	-----------
	
	createComponentInstance(vnode: VNode, parent: ComponentInstance?) -> (ComponentInstance, ComponentContext)
		Creates a new component instance with lifecycle hooks and dependency injection.
		Validates props in Studio mode if schema is provided.
	
	onMounted(fn: () -> ()) -> ()
		Registers a callback to run after component is mounted to DOM.
		Must be called during setup() phase.
	
	onUpdated(fn: () -> ()) -> ()
		Registers a callback to run after component updates and re-renders.
		Must be called during setup() phase.
	
	onUnmounted(fn: () -> ()) -> ()
		Registers a callback to run before component is unmounted.
		Must be called during setup() phase.
	
	setCurrentInstance(instance: ComponentInstance?) -> ()
		Sets the active component instance for lifecycle hook registration.
		Internal API - used by renderer during setup phase.
	
	getCurrentInstance() -> ComponentInstance?
		Returns the currently active component instance.
		Used by lifecycle hooks to register callbacks.
	
	Usage Example:
	--------------
	
	local MyButton = {
		__is_component = true,
		props = {
			label = { type = "string", required = true },
			onClick = { type = "function" }
		},
		setup = function(props, ctx)
			onMounted(function()
				print("Button mounted!")
			end)
			
			ctx.onUnmounted(function()
				print("Button unmounted!")
			end)
			
			return function()
				return h("TextButton", {
					Text = props.label,
					onClick = props.onClick
				})
			end
		end
	}
	
	Implementation Notes:
	---------------------
	
	- Component instances maintain parent-child hierarchy for provide/inject
	- Prop validation only runs in Studio mode (dev mode)
	- Lifecycle hooks execute in registration order
	- All lifecycle callbacks are pcall-wrapped for error safety
	- Current instance tracking enables hook registration during setup
	- Context object provides scoped utilities: emit, provide/inject, slots
]]

type PropSpec = {
	type: string?,
	required: boolean?,
	default: any?,
	validator: ((value: any) -> boolean)?,
}

type PropSchema = { [string]: PropSpec }

type ComponentDef = {
	__is_component: boolean,
	setup: ((props: any, ctx: any) -> any)?,
	render: ((props: any) -> any)?,
	props: PropSchema?,
	__name: string?,
	inheritAttrs: boolean?,
}

type VNode = {
	type: any,
	props: { [string]: any }?,
	children: { any },
	key: any?,
}

type ComponentInstance = {
	vnode: VNode,
	type: ComponentDef | any,
	props: { [string]: any },
	attrs: { [string]: any },
	parent: ComponentInstance?,
	provides: { [string]: any },
	isMounted: boolean,
	subTree: any,
	el: Instance?,
	cleanupCbs: { () -> () },
	beforeMountCbs: { () -> () },
	mountedCbs: { () -> () },
	beforeUpdateCbs: { () -> () },
	updatedCbs: { () -> () },
	beforeUnmountCbs: { () -> () },
	unmountedCbs: { () -> () },
	slots: { any },
	pendingJobs: { any },
	render: ((any) -> any)?,
	setupState: any,
	exposed: { [string]: any }?,
	setupComponent: (self: ComponentInstance) -> (),
	runBeforeMount: (self: ComponentInstance) -> (),
	runMounted: (self: ComponentInstance) -> (),
	runBeforeUpdate: (self: ComponentInstance) -> (),
	runUpdated: (self: ComponentInstance) -> (),
	runBeforeUnmount: (self: ComponentInstance) -> (),
	runUnmounted: (self: ComponentInstance) -> (),
}

type ComponentContext = {
	emit: (eventName: string, ...any) -> (),
	provide: (key: string, value: any) -> (),
	inject: (key: string, default: any?) -> any?,
	slots: { any },
	attrs: { [string]: any },
	expose: (exposed: { [string]: any }?) -> (),
	onUnmounted: (fn: () -> ()) -> (),
}

local _reactivity = require(script.Parent:WaitForChild("reactivity"))
local RunService = game:GetService("RunService")
local debugModule = require(script.Parent:WaitForChild("debug"))

