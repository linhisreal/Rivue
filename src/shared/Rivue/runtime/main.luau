--!strict
--!optimize 2
--!native

--[[
	main.luau
	=========
	
	Public API entrypoint that assembles and exports the complete Rivue API.
	This module aggregates all runtime modules and provides a cohesive interface
	for building reactive UI applications in Roblox.
	
	Public API Surface:
	-------------------
	
	Reactivity API:

		ref(value: any) -> Ref
			Creates a reactive reference. Changes to .value trigger updates.
			
		reactive(obj: table) -> Reactive
			Creates a deeply reactive proxy. All nested objects are automatically reactive.
			
		shallowReactive(obj: table) -> ShallowReactive
			Creates a shallow reactive proxy. Only top-level properties are reactive.
			
		computed(getter: () -> any) -> Computed
			Creates a cached computed value that only re-computes when dependencies change.
			
		watch(source, callback, options?) -> StopHandle
			Watches a reactive source and executes callback on changes.
			Auto-cleanup on component unmount when called during setup().
			
		watchEffect(fn: () -> (), options?) -> StopHandle
			Runs a reactive effect with automatic dependency tracking and immediate execution.
			Simpler alternative to watch() when you don't need old/new value comparison.
			Auto-cleanup on component unmount when called during setup().
			
		effect(fn: () -> any, options?) -> Effect
			Creates a reactive effect that re-runs when dependencies change.
			Auto-cleanup on component unmount when called during setup().
			
		readonly(target: any) -> any
			Creates a readonly reactive proxy that warns on mutation attempts.
			Useful for enforcing one-way data flow (props, injected state, public APIs).
			
		toRef(obj: table, key: string) -> Ref
			Creates a ref linked to a property on a reactive object.
			
		toRefs(obj: table) -> { [string]: Ref }
			Converts all properties of a reactive object to refs.
			
		markRaw(obj: any) -> any
			Marks an object as non-reactive (prevents proxy wrapping).
			
		toRaw(proxy: any) -> any
			Unwraps a proxy to get the original object.
			
		unref(ref: Ref | any) -> any
			Unwraps a ref to get its value, or returns value as-is if not a ref.
			
		isRef(val: any) -> boolean
			Checks if a value is a Ref.
	
	Rendering API:

		h(type, props?, children?) -> VNode
			Creates a virtual DOM node (hyperscript function).
			
		hIf(condition: boolean, vnode: VNode) -> VNode?
			Conditional rendering helper.
			
		hFor(items: table, renderFn: (item, index) -> VNode, keyFn?: (item) -> any) -> { VNode }
			List rendering helper with optional key function.
	
	Component API:

		defineComponent(opts: ComponentOptions) -> ComponentDef
			Defines a component with setup, render, and props schema.
			
		createApp(vnode: VNode, opts?) -> App
			Creates an application instance with mount/unmount capabilities.
			
		mount(componentOrVNode: VNode | ComponentDef, parent: Instance, opts?) -> App
			Convenience function to create and mount an app in one call.
	
	Lifecycle Hooks:

		onMounted(fn: () -> ()) -> ()
			Registers a callback to run after component is mounted.
			Must be called during setup().
			
		onUpdated(fn: () -> ()) -> ()
			Registers a callback to run after component updates.
			Must be called during setup().
			
		onUnmounted(fn: () -> ()) -> ()
			Registers a callback to run before component is unmounted.
			Must be called during setup().
	
	Directives:
	
		vModelText(ref: Ref) -> DirectiveValue
			Creates a v-model directive 'for' text input two-way binding.
			
		vModelProp(ref: Ref, propName: string, eventName?: string) -> DirectiveValue
			Creates a v-model directive 'for' custom property binding.
			
		directives.register(name, hooks) -> ()
			Registers a custom directive with mounted/unmounted hooks.
			
		directives.get(name) -> DirectiveHooks?
			Retrieves a registered directive by name.
	
	Roblox-Specific Utilities:

		attributeRef(instance: Instance, attributeName: string, defaultValue?: T) -> Ref<T>
			Creates a reactive ref synced with an Instance attribute (bidirectional).
			Changes to ref.value update the attribute, attribute changes update ref.value.
			Auto-disconnects on component unmount.
			
		useTag(tagName: string, onAdded: (instance: Instance) -> (() -> ())?) -> ()
			Registers callbacks 'for' CollectionService tagged instances.
			Handles tag addition/removal during component lifecycle.
			Auto-cleanup on component unmount.
			
		onRenderStepped(callback: (deltaTime: number) -> ()) -> ()
			Registers a callback for RunService.RenderStepped.
			Auto-disconnects on component unmount. Must be called during setup().
			
		onHeartbeat(callback: (deltaTime: number) -> ()) -> ()
			Registers a callback for RunService.Heartbeat.
			Auto-disconnects on component unmount. Must be called during setup().
			
		onStepped(callback: (time: number, deltaTime: number) -> ()) -> ()
			Registers a callback for RunService.Stepped.
			Auto-disconnects on component unmount. Must be called during setup().
	
	Utilities:

		utils.debounce(fn, ms) -> DebouncedFn
			Creates a debounced version of a function.
			
		utils.shallowEqual(a, b) -> boolean
			Performs shallow equality comparison.
			
		utils.profiler.mark(name) -> ()
			Marks a performance measurement point.
			
		utils.profiler.measure(name) -> number?
			Measures time between marked points.
	
	Remote Communication:

