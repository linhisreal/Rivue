# Rivue API Documentation

A Vue.js-inspired reactive UI Rivue for Roblox, built with Luau.

## Table of Contents

- [Rivue API Documentation](#rivue-api-documentation)
  - [Table of Contents](#table-of-contents)
  - [Installation \& Setup](#installation--setup)
    - [Basic Usage](#basic-usage)
    - [Creating an Application](#creating-an-application)
  - [Core Concepts](#core-concepts)
    - [Virtual DOM (VNode)](#virtual-dom-vnode)
    - [Components](#components)
  - [Reactivity API](#reactivity-api)
    - [`ref<T>(initialValue: T): Ref<T>`](#reftinitialvalue-t-reft)
    - [`shallowRef<T>(initialValue: T): Ref<T>`](#shallowreftinitialvalue-t-reft)
    - [`reactive(target: table): table`](#reactivetarget-table-table)
    - [`shallowReactive(target: table): table`](#shallowreactivetarget-table-table)
    - [`computed<T>(getter: () -> T): ComputedRef<T>`](#computedtgetter----t-computedreft)
    - [`watch(source, callback, options?)`](#watchsource-callback-options)
    - [`watchEffect(fn: () -> ()): StopHandle`](#watcheffectfn-----stophandle)
    - [`effect(fn: () -> (), options?): Effect`](#effectfn-----options-effect)
    - [`readonly<T>(target: T): T`](#readonlyttarget-t-t)
    - [`toRef(object: table, key: string): Ref<any>`](#torefobject-table-key-string-refany)
    - [`toRefs(object: table): { [string]: Ref<any> }`](#torefsobject-table--string-refany-)
    - [`isRef(value: any): boolean`](#isrefvalue-any-boolean)
    - [`unref<T>(value: T | Ref<T>): T`](#unreftvalue-t--reft-t)
    - [`isReactive(value: any): boolean`](#isreactivevalue-any-boolean)
  - [Example: Defensive Utility Function](#example-defensive-utility-function)
    - [`isReadonly(value: any): boolean`](#isreadonlyvalue-any-boolean)
      - [Example: Prevent Accidental Mutations](#example-prevent-accidental-mutations)
    - [`isProxy(value: any): boolean`](#isproxyvalue-any-boolean)
      - [Example: Optimization Pattern](#example-optimization-pattern)
    - [`markRaw<T>(object: T): T`](#markrawtobject-t-t)
    - [`toRaw<T>(proxy: T): T`](#torawtproxy-t-t)
    - [`triggerRef(ref: Ref<any>)`](#triggerrefref-refany)
    - [`customRef<T>(factory: (track: () -> (), trigger: () -> ()) -> { get: () -> T, set: (value: T) -> () }): Ref<T>`](#customreftfactory-track-----trigger--------get----t-set-value-t-----reft)
      - [Example 1: Debounced Ref (Common Use Case)](#example-1-debounced-ref-common-use-case)
      - [Example 2: Validation Ref](#example-2-validation-ref)
      - [Example 3: Lazy Ref (Compute on First Access)](#example-3-lazy-ref-compute-on-first-access)
      - [Example 4: Roblox DataStore Sync](#example-4-roblox-datastore-sync)
      - [Example 5: Readonly Computed Re](#example-5-readonly-computed-re)
    - [`effectScope(detached?: boolean): EffectScope`](#effectscopedetached-boolean-effectscope)
      - [Example 1: Plugin System](#example-1-plugin-system)
      - [Example 2: Nested Scopes](#example-2-nested-scopes)
      - [Example 3: Detached Scopes](#example-3-detached-scopes)
      - [Example 4: Roblox Service Manager](#example-4-roblox-service-manager)
      - [Example 5: Temporary Scope for Testing](#example-5-temporary-scope-for-testing)
    - [`getCurrentScope(): EffectScope?`](#getcurrentscope-effectscope)
    - [`onScopeDispose(fn: () -> (), failSilently?: boolean)`](#onscopedisposefn-----failsilently-boolean)
      - [Example 1: Resource Cleanup](#example-1-resource-cleanup)
      - [Example 2: Multiple Cleanup Callbacks](#example-2-multiple-cleanup-callbacks)
    - [Example 3: Fail Silently (Advanced)](#example-3-fail-silently-advanced)
  - [Component API](#component-api)
    - [`defineComponent(options): ComponentDefinition`](#definecomponentoptions-componentdefinition)
      - [Default Values](#default-values)
      - [Prop Validators](#prop-validators)
      - [`context.attrs: { [string]: any }`](#contextattrs--string-any-)
      - [`context.expose(exposed: { [string]: any }?)`](#contextexposeexposed--string-any-)
      - [`context.emit(eventName: string, ...args)`](#contextemiteventname-string-args)
      - [`context.provide(key: any, value: any)`](#contextprovidekey-any-value-any)
      - [`context.inject(key: any, default: any?): any`](#contextinjectkey-any-default-any-any)
      - [`context.slots: { VNode }`](#contextslots--vnode-)
  - [Rendering API](#rendering-api)
    - [`h(type, props?, children?): VNode`](#htype-props-children-vnode)
    - [`hIf(condition: boolean, vnode: VNode): VNode?`](#hifcondition-boolean-vnode-vnode-vnode)
    - [`hFor<T>(list: { T }, mapper: (item: T, index: number) -> VNode?): { VNode }`](#hfortlist--t--mapper-item-t-index-number---vnode--vnode-)
    - [`hForParallel<T>(list: { T }, mapper: (item: T, index: number) -> VNode?, keyFn?: (item: T) -> any): { VNode }`](#hforparalleltlist--t--mapper-item-t-index-number---vnode-keyfn-item-t---any--vnode-)
    - [`createApp(rootVNode: VNode, options?): App`](#createapprootvnode-vnode-options-app)
    - [`Rivue.mount(componentOrVNode, parent, options?)`](#rivuemountcomponentorvnode-parent-options)
  - [Lifecycle Hooks](#lifecycle-hooks)
    - [`onBeforeMount(callback: () -> ())`](#onbeforemountcallback----)
    - [`onMounted(callback: () -> ())`](#onmountedcallback----)
    - [`onBeforeUpdate(callback: () -> ())`](#onbeforeupdatecallback----)
    - [`onUpdated(callback: () -> ())`](#onupdatedcallback----)
    - [`onBeforeUnmount(callback: () -> ())`](#onbeforeunmountcallback----)
    - [`onUnmounted(callback: () -> ())`](#onunmountedcallback----)
    - [`onErrorCaptured(callback: (err: string, instance: ComponentInstance, info: string) -> boolean?)`](#onerrorcapturedcallback-err-string-instance-componentinstance-info-string---boolean)
    - [`onTransition(name: string, callback: (el: Instance) -> ())`](#ontransitionname-string-callback-el-instance---)
  - [Directives](#directives)
    - [Built-in Directives](#built-in-directives)
      - [`v-focus`](#v-focus)
      - [`v-click-outside`](#v-click-outside)
      - [`v-drag`](#v-drag)
      - [`v-fade-in`](#v-fade-in)
      - [`v-show`](#v-show)
      - [`v-preload`](#v-preload)
      - [`v-memo`](#v-memo)
      - [`v-once`](#v-once)
    - [v-model Helpers](#v-model-helpers)
      - [`vModelText(ref: Ref<string>, options?: { debounce: number? }): { Text: string, onTextChanged: function }`](#vmodeltextref-refstring-options--debounce-number---text-string-ontextchanged-function-)
      - [`vModelProp(ref: Ref<any>, propName: string, eventName?: string)`](#vmodelpropref-refany-propname-string-eventname-string)
    - [Custom Directives](#custom-directives)
  - [Utilities](#utilities)
    - [Async Utilities](#async-utilities)
      - [`utils.debounce(fn: function, ms: number): function`](#utilsdebouncefn-function-ms-number-function)
      - [`utils.throttle(fn: function, ms: number): function`](#utilsthrottlefn-function-ms-number-function)
      - [`utils.nextTick(fn: () -> ())`](#utilsnexttickfn----)
      - [`utils.nextFrame(fn: () -> ())`](#utilsnextframefn----)
      - [`utils.useRaf(fn: (deltaTime: number) -> ()): { stop: () -> () }`](#utilsuseraffn-deltatime-number-----stop-----)
    - [Other Utilities](#other-utilities)
      - [`utils.filterForClient(player: Player, text: string): string`](#utilsfilterforclientplayer-player-text-string-string)
      - [`utils.profiler`](#utilsprofiler)
      - [`utils.shallowEqual(a: any, b: any): boolean`](#utilsshallowequala-any-b-any-boolean)
      - [`iterArray<T>(array: { T }): () -> (number?, T?)`](#iterarraytarray--t-----number-t)
    - [Scheduler](#scheduler)
      - [`scheduler.queueJob(fn: () -> (), mode?: "micro" | "render" | "heartbeat"): () -> ()`](#schedulerqueuejobfn-----mode-micro--render--heartbeat----)
  - [Luau \& Roblox Quirks](#luau--roblox-quirks)
    - [Reactive Proxies and `pairs()`](#reactive-proxies-and-pairs)
    - [Reactive Arrays and `ipairs()`](#reactive-arrays-and-ipairs)
    - [Operator on Reactive Arrays](#operator-on-reactive-arrays)
    - [Property Access on Reactive Objects](#property-access-on-reactive-objects)
    - [Time Units: Milliseconds vs Seconds](#time-units-milliseconds-vs-seconds)
    - [Instance Property Reactivity](#instance-property-reactivity)
    - [Table Mutation Detection](#table-mutation-detection)
  - [Rivue Configuration](#rivue-configuration)
    - [`Rivue.dev: boolean`](#rivuedev-boolean)
    - [`Rivue.debug: boolean`](#rivuedebug-boolean)
    - [`Rivue.log(level: string, message: string, data: any?)`](#rivueloglevel-string-message-string-data-any)
  - [Remote Communication](#remote-communication)
    - [`Remote.request(actionName: string, payload: any, timeout?: number): (data: any?, error: string?)`](#remoterequestactionname-string-payload-any-timeout-number-data-any-error-string)
    - [`Remote.fire(actionName: string, payload: any)`](#remotefireactionname-string-payload-any)
    - [`Remote.on(eventName: string, callback: function): RBXScriptConnection`](#remoteoneventname-string-callback-function-rbxscriptconnection)
  - [Advanced Features](#advanced-features)
    - [Keyed Children](#keyed-children)
    - [Transitions](#transitions)
    - [Object Pooling](#object-pooling)
    - [Teleport (Portal)](#teleport-portal)
      - [Example: Modal System](#example-modal-system)
    - [Suspense](#suspense)
    - [KeepAlive](#keepalive)
      - [Example: Tab System with State Preservation](#example-tab-system-with-state-preservation)
    - [defineAsyncComponent](#defineasynccomponent)
      - [Example: Lazy-Loded Settings Panel](#example-lazy-loded-settings-panel)
    - [Composition API Helpers](#composition-api-helpers)
      - [`useAttrs(): { [string]: any }`](#useattrs--string-any-)
      - [`useSlots(): { VNode }`](#useslots--vnode-)
      - [`defineModel(options?: { name: string?, event: string? }): (props, context) -> ComputedRef`](#definemodeloptions--name-string-event-string--props-context---computedref)
      - [`useTheme(): any?`](#usetheme-any)
      - [`useStyles(factory: (theme: any) -> table): ComputedRef<table>`](#usestylesfactory-theme-any---table-computedreftable)
    - [Scheduler API](#scheduler-api)
      - [Example: Batched State Updates](#example-batched-state-updates)
      - [Auto-Cleanup](#auto-cleanup)
    - [Roblox Integration Utilities](#roblox-integration-utilities)
      - [`attributeRef(instance: Instance, attributeName: string, defaultValue?: T, options?: { throttle: number? }): Ref<T>`](#attributerefinstance-instance-attributename-string-defaultvalue-t-options--throttle-number--reft)
      - [`useTag(tagName: string, onAdded: (instance: Instance) -> (() -> ())?)`](#usetagtagname-string-onadded-instance-instance------)
      - [`onRenderStepped(callback: (deltaTime: number) -> ())`](#onrendersteppedcallback-deltatime-number---)
      - [`onHeartbeat(callback: (deltaTime: number) -> ())`](#onheartbeatcallback-deltatime-number---)
      - [`onStepped(callback: (time: number, deltaTime: number) -> ())`](#onsteppedcallback-time-number-deltatime-number---)
    - [Error Boundaries \& Suspense](#error-boundaries--suspense)
    - [Async Components](#async-components)
  - [Performance Tips](#performance-tips)
  - [Type Definitions Summary](#type-definitions-summary)
  - [Examples](#examples)
  - [License \& Credits](#license--credits)

---

## Installation & Setup

### Basic Usage

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rivue = require(ReplicatedStorage:WaitForChild("Rivue"))

-- Rivue is now ready to use
local h = Rivue.h
local defineComponent = Rivue.defineComponent
local ref = Rivue.ref
-- ... other APIs
```

### Creating an Application

```lua
local App = defineComponent({
    setup = function()
        return function()
            return h("ScreenGui", { ResetOnSpawn = false }, {
                h("TextLabel", {
                    Size = UDim2.fromOffset(200, 50),
                    Text = "Hello, Rivue!"
                })
            })
        end
    end
})

-- Create and mount the app
local app = Rivue.createApp(h(App), { usePool = true })
app:mount(playerGui) -- or any Roblox Instance container
```

---

## Core Concepts

### Virtual DOM (VNode)

Rivue uses a virtual DOM to efficiently render and update UI elements. VNodes are plain Luau tables representing UI elements.

```lua
-- VNode structure
type VNode = {
    type: string | table | function,
    props: { [string]: any }?,
    children: { VNode | string }?,
    key: any?,
    el: Instance?,
    _uid: {}
}
```

### Components

Components are reusable, self-contained pieces of UI. They can have reactive state, props, and lifecycle hooks.

```lua
type ComponentDefinition = {
    setup: ((props: table, context: ComponentContext) -> (() -> VNode))?,
    render: ((props: table) -> VNode)?,
    props: PropSchema?,
    __name: string?
}
```

---

## Reactivity API

The reactivity system powers Rivue's automatic UI updates.

### `ref<T>(initialValue: T): Ref<T>`

Creates a reactive reference to a value. Access/modify the value via `.value`.

```lua
local count = ref(0)
print(count.value) -- 0

count.value = 5 -- Triggers reactivity
print(count.value) -- 5

-- With complex types
local user = ref({ name = "Alice", age = 25 })
user.value = { name = "Bob", age = 30 } -- Triggers update
```

**Type Definition:**

```lua
type Ref<T> = {
    value: T,
    _is_ref: true
}
```

**When to use:**

- For primitive values (numbers, strings, booleans)
- When you need to track a single value
- When you want explicit reactivity through `.value`

---

### `shallowRef<T>(initialValue: T): Ref<T>`

Creates a shallow reactive reference. Unlike `ref()`, it doesn't automatically wrap objects in `reactive()`.

```lua
local state = shallowRef({ count: 0, nested: { value: 10 } })

-- Changing the entire object triggers reactivity
state.value = { count: 5, nested: { value: 20 } } -- Triggers update

-- Modifying nested properties does NOT trigger reactivity
state.value.count = 10 -- Does NOT trigger update
state.value.nested.value = 30 -- Does NOT trigger update
```

**When to use:**

- For large objects where deep reactivity is expensive
- When you only need to detect complete replacements
- For performance optimization with complex data structures
- When integrating with external libraries that manage their own state

**Comparison:**

```lua
-- ref: Auto-wraps objects in reactive()
local deepRef = ref({ nested: { value: 1 } })
deepRef.value.nested.value = 2 -- Triggers reactivity

-- shallowRef: No auto-wrapping, only top-level changes tracked
local shallowRef = shallowRef({ nested: { value: 1 } })
shallowRef.value.nested.value = 2 -- Does NOT trigger
shallowRef.value = { nested: { value: 2 } } -- Triggers reactivity
```

---

### `reactive(target: table): table`

Creates a deeply reactive proxy of an object. All nested properties become reactive.

```lua
local state = reactive({
    count: 0,
    user: {
        name: "Alice",
        profile: {
            age: 25
        }
    }
})

state.count = 5 -- Triggers reactivity
state.user.name = "Bob" -- Triggers reactivity (deep)
state.user.profile.age = 30 -- Triggers reactivity (deep)
```

**Type Definition:**

```lua
type ReactiveProxy<T> = T -- Proxy with reactive tracking
```

**When to use:**

- For objects with multiple properties
- When you need deep reactivity
- When you want object-like syntax without `.value`

**Note:** Reactivity is deep - nested objects are automatically reactive.

---

### `shallowReactive(target: table): table`

Creates a reactive proxy that only tracks top-level properties (shallow).

```lua
local state = shallowReactive({
    count: 0,
    nested: { value: 10 }
})

state.count = 5 -- Triggers reactivity
state.nested.value = 20 -- Does NOT trigger reactivity
state.nested = { value: 30 } -- Triggers reactivity (replacing whole object)
```

**When to use:**

- For large objects where deep tracking is expensive
- When only top-level changes matter
- For performance optimization

---

### `computed<T>(getter: () -> T): ComputedRef<T>`

Creates a computed value that automatically updates when its dependencies change.

```lua
local count = ref(10)
local double = computed(function()
    return count.value * 2
end)

print(double.value) -- 20
count.value = 15
print(double.value) -- 30 (automatically updated)
```

**Type Definition:**

```lua
type ComputedRef<T> = {
    value: T, -- Read-only
    get: () -> T
}
```

**Features:**

- Lazy evaluation (only computes when accessed)
- Automatically tracks dependencies
- Cached until dependencies change

---

### `watch(source, callback, options?)`

Watches a reactive source and runs a callback when it changes.

```lua
-- Watch a ref
local count = ref(0)
local stop = watch(
    function() return count.value end,
    function(newVal, oldVal)
        print("count changed from", oldVal, "to", newVal)
    end
)

count.value = 5 -- Logs: "count changed from 0 to 5"

-- Stop watching
stop()

-- Watch with options
watch(
    function() return state.user end,
    function(newVal, oldVal)
        print("user changed")
    end,
    {
        immediate = true, -- Run callback immediately
        deep = true -- Deep watch for nested changes
    }
)
```

**Type Definition:**

```lua
type WatchSource = () -> any | Ref<any>
type WatchCallback = (newValue: any, oldValue: any, onCleanup: (fn: () -> ()) -> ()) -> ()
type WatchOptions = {
    immediate: boolean?, -- Run callback immediately
    deep: boolean?, -- Deep watch nested properties
    flush: "pre" | "post" | "sync"? -- Timing relative to component updates (default: "post")
}
type WatchStopHandle = () -> ()

function watch(
    source: WatchSource,
    callback: WatchCallback,
    options: WatchOptions?
): WatchStopHandle
```

**Cleanup Function:**

```lua
watch(
    function() return count.value end,
    function(newVal, oldVal, onCleanup)
        local connection = someEvent:Connect(function() end)
        
        -- Cleanup when watcher re-runs or stops
        onCleanup(function()
            connection:Disconnect()
        end)
    end
)
```

---

### `watchEffect(fn: () -> ()): StopHandle`

Runs a reactive effect with automatic dependency tracking and immediate execution. Simpler alternative to `watch()` when you don't need to explicitly specify the source or compare old/new values.

```lua
local count = ref(0)
local name = ref("Alice")

-- Automatically tracks both count and name
local stop = watchEffect(function()
    print("Count:", count.value, "Name:", name.value)
end)
-- Immediately prints: "Count: 0 Name: Alice"

count.value = 5 -- Prints: "Count: 5 Name: Alice"
name.value = "Bob" -- Prints: "Count: 5 Name: Bob"

-- Stop watching
stop()
```

**Comparison with watch():**

```lua
-- watch: Requires explicit source and callback
watch(
    function() return count.value end,
    function(newVal, oldVal)
        print("Count changed from", oldVal, "to", newVal)
    end
)

-- watchEffect: Automatically tracks all dependencies
watchEffect(function()
    print("Count is:", count.value) -- Auto-tracked
end)
```

**Type Definition:**

```lua
type WatchStopHandle = () -> ()

function watchEffect(fn: () -> ()): WatchStopHandle
```

**When to use:**

- Side effects that depend on multiple reactive sources
- You don't need old/new value comparison
- Immediate execution is desired
- Simpler syntax for common reactive patterns

**Auto-cleanup:** Like `watch()` and `effect()`, `watchEffect()` automatically stops when the component unmounts if called during `setup()`.

---

### `effect(fn: () -> (), options?): Effect`

Runs a function and automatically tracks its reactive dependencies. Re-runs when dependencies change.

```lua
local count = ref(0)
local name = ref("Alice")

local eff = effect(function()
    print("Count:", count.value, "Name:", name.value)
end)

count.value = 5 -- Re-runs effect: "Count: 5 Name: Alice"
name.value = "Bob" -- Re-runs effect: "Count: 5 Name: Bob"

-- Stop the effect
eff:stop()
```

**Type Definition:**

```lua
type Effect = {
    run: () -> (),
    stop: () -> (),
    active: boolean,
    deps: { any },
    fn: () -> (),
    scheduler: ((fn: () -> ()) -> ())?
}

type EffectOptions = {
    lazy: boolean?, -- Don't run immediately
    scheduler: ((fn: () -> ()) -> ())? -- Custom scheduler
}

function effect(fn: () -> (), options: EffectOptions?): Effect
```

---

### `readonly<T>(target: T): T`

Creates a readonly reactive proxy that prevents mutations. Useful for enforcing one-way data flow, protecting props, or creating immutable public APIs.

```lua
local state = reactive({ count: 0, user: { name: "Alice" } })
local readonlyState = readonly(state)

-- Reading works normally
print(readonlyState.count) -- 0
print(readonlyState.user.name) -- "Alice"

-- Mutations are blocked (warns in Studio)
readonlyState.count = 10 -- ⚠️ Warning: Cannot mutate readonly reactive object
readonlyState.user.name = "Bob" -- ⚠️ Warning: Cannot mutate readonly reactive object

-- Original state can still be mutated
state.count = 10 -- Works
print(readonlyState.count) -- 10 (reflects original state)
```

**Type Definition:**

```lua
function readonly<T>(target: T): T
```

**Use Cases:**

1. **Protect Props in Child Components:**

```lua
local ChildComponent = defineComponent({
    setup = function(props)
        -- Prevent accidental prop mutations
        local safeProps = readonly(props)
        
        -- This would warn instead of silently mutating parent's data
        -- safeProps.title = "Changed" -- ⚠️ Warning
        
        return function()
            return h("TextLabel", { Text = safeProps.title })
        end
    end
})
```

1. **Enforce One-Way Data Flow in Provide/Inject:**

```lua
-- Provider component
setup = function()
    local theme = reactive({ primaryColor: Color3.fromRGB(255, 0, 0) })
    
    -- Provide readonly version to prevent child mutations
    context.provide("theme", readonly(theme))
    
    -- Only this component can mutate theme
    local updateTheme = function()
        theme.primaryColor = Color3.fromRGB(0, 255, 0)
    end
end

-- Consumer component
setup = function(props, context)
    local theme = context.inject("theme")
    -- theme.primaryColor = Color3.new(0, 0, 1) -- ⚠️ Warning
end
```

**Public Store APIs:**

```lua
local store = reactive({ user: nil, items: {} })

-- Public API - readonly
return {
    state: readonly(store),
    
    -- Only allow mutations through actions
    setUser: function(user)
        store.user = user
    end,
    
    addItem: function(item)
        table.insert(store.items, item)
    end
}
```

**Features:**

- Deep readonly - nested objects are also readonly
- Maintains reactivity - reads still trigger dependency tracking
- Dev-mode warnings - attempts to mutate warn in Studio
- Works with refs, reactive, and plain objects

**Note:** In production (published games), mutation warnings are disabled for performance, but mutations still won't affect the original object.

---

### `toRef(object: table, key: string): Ref<any>`

Creates a ref that's linked to a property of a reactive object.

```lua
local state = reactive({ count: 0, name: "Alice" })
local countRef = toRef(state, "count")

print(countRef.value) -- 0
countRef.value = 10
print(state.count) -- 10 (state is updated)

state.count = 20
print(countRef.value) -- 20 (ref reflects state)
```

**Use case:** When you need to pass a single property from a reactive object as a ref to a child component.

---

### `toRefs(object: table): { [string]: Ref<any> }`

Converts all properties of a reactive object to refs.

```lua
local state = reactive({
    count: 0,
    name: "Alice",
    age: 25
})

local refs = toRefs(state)
-- refs.count, refs.name, refs.age are all Refs

refs.count.value = 10
print(state.count) -- 10
```

**Use case:** When destructuring reactive state for use in templates or child components.

---

### `isRef(value: any): boolean`

Checks if a value is a ref.

```lua
local count = ref(0)
local obj = { value: 10 }

print(isRef(count)) -- true
print(isRef(obj)) -- false
```

---

### `unref<T>(value: T | Ref<T>): T`

Returns the inner value if it's a ref, otherwise returns the value as-is.

```lua
local count = ref(10)
local num = 20

print(unref(count)) -- 10
print(unref(num)) -- 20
```

**Use case:** When you have a value that might or might not be a ref.

---

### `isReactive(value: any): boolean`

Checks if a value is a reactive proxy created by `reactive()` or `shallowReactive()`.

```lua
local state = reactive({ count = 0 })
local plainObj = { count = 0 }
local refVal = ref(0)

print(isReactive(state)) -- true
print(isReactive(plainObj)) -- false
print(isReactive(refVal)) -- false (refs are not proxies)
print(isReactive(refVal.value)) -- false
```

**Type Definition:**

```lua
function isReactive(value: any): boolean
```

**Use Cases:**

- Type guards for conditional logic
- Debugging reactive state issues
- Validation in utility functions
- Library code that accepts mixed input types

