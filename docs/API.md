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

## Example: Defensive Utility Function

```lua
local function incrementCount(obj)
    if isReactive(obj) then
        obj.count = obj.count + 1 -- Direct mutation works
    else
        warn("Object is not reactive!")
    end
end
```

---

### `isReadonly(value: any): boolean`

Checks if a value is a readonly proxy created by `readonly()`.

```lua
local state = reactive({ count = 0 })
local readonlyState = readonly(state)

print(isReadonly(state)) -- false
print(isReadonly(readonlyState)) -- true
```

**Type Definition:**

```lua
function isReadonly(value: any): boolean
```

**Use Cases:**

- Verify props are readonly before passing to children
- Debugging why mutations aren't working
- Conditional logic for read/write access
- Type guards in generic utilities

#### Example: Prevent Accidental Mutations

```lua
local function updateConfig(config)
    if isReadonly(config) then
        error("Cannot modify readonly config! Use updateConfig action.")
    end
    
    config.theme = "dark"
end
```

---

### `isProxy(value: any): boolean`

Checks if a value is **any** kind of reactive proxy (reactive, readonly, or both).

```lua
local state = reactive({ count = 0 })
local readonlyState = readonly(state)
local plainObj = { count = 0 }

print(isProxy(state)) -- true
print(isProxy(readonlyState)) -- true
print(isProxy(plainObj)) -- false
```

**Type Definition:**

```lua
function isProxy(value: any): boolean
```

**Equivalent to:**

```lua
function isProxy(value)
    return isReactive(value) or isReadonly(value)
end
```

**Use Cases:**

- Check if value is tracked by reactivity system
- Distinguish proxies from plain objects
- Optimization: skip processing for non-reactive values
- Validation for functions that require reactive input

#### Example: Optimization Pattern

```lua
-- Skip expensive deep cloning for proxies
local function deepClone(obj)
    if isProxy(obj) then
        return toRaw(obj) -- Get original first
    end
    
    -- ... deep clone logic ...
end
```

---

### `markRaw<T>(object: T): T`

Marks an object so it will **never** be made reactive, even when nested inside a reactive object.

```lua
local instance = workspace.Part
local rawData = markRaw({ 
    robloxInstance = instance,
    largeDataset = {} -- thousands of entries
})

local state = reactive({
    raw = rawData,        -- Won't be reactive
    normal = { value = 10 } -- Will be reactive
})

-- Accessing rawData doesn't trigger reactivity
print(state.raw.robloxInstance) -- No tracking

-- Normal data is still reactive
state.normal.value = 20 -- Triggers reactivity
```

**Type Definition:**

```lua
function markRaw<T>(object: T): T
```

**Why it's needed:**

- **Roblox Instances:** Instances shouldn't be made reactive (use refs for specific properties instead)
- **Performance:** Large datasets with thousands of entries would be slow to make reactive
- **Third-party libraries:** Objects from external code that manage their own state
- **Immutable data:** Static configuration or constants that never change

**Use Cases in Roblox:**

1. **Storing Roblox Instances:**

```lua
local state = reactive({
    playerInstances = markRaw({
        Player1 = game.Players.Player1,
        Player2 = game.Players.Player2
    }),
    playerData = {
        Player1 = { score = 0 },
        Player2 = { score = 0 }
    }
})

-- Instances won't be made reactive (correct)
-- playerData will be reactive (correct)
```

**Large Static Data:**

```lua
local itemDatabase = markRaw({
    [1001] = { name = "Sword", damage = 50 },
    [1002] = { name = "Shield", defense = 30 },
    -- ... 10,000 more items
})

local inventory = reactive({
    items = itemDatabase, -- Not reactive (fast!)
    equipped = { weapon = 1001, armor = 1002 } -- Reactive (needed)
})
```

1. **CollectionService Tags:**

```lua
local CollectionService = game:GetService("CollectionService")

local state = reactive({
    taggedParts = markRaw(
        CollectionService:GetTagged("Interactable")
    )
})
```

**Note:** Only works on tables. Primitives (numbers, strings) can't be marked raw.

---

### `toRaw<T>(proxy: T): T`

Returns the original, non-reactive object from a reactive proxy.

```lua
local original = { count = 0, nested = { value = 10 } }
local state = reactive(original)

print(state == original) -- false (state is a proxy)

local raw = toRaw(state)
print(raw == original) -- true (gets the original back)
```

**Type Definition:**

```lua
function toRaw<T>(proxy: T): T
```

**Use Cases:**

1. **Pass to External Libraries:**

```lua
local state = reactive({ players = {} })

-- External library expects plain object
local function saveToDataStore(data)
    -- data must be serializable (proxies aren't)
    DataStoreService:SetAsync("key", data)
end

saveToDataStore(toRaw(state.players)) -- ✅ Works
-- saveToDataStore(state.players) -- ❌ Would fail
```

**Comparison with `==`:**

```lua
local obj1 = { count = 0 }
local obj2 = { count = 0 }
local state = reactive(obj1)

print(state == obj1) -- false (proxy ~= original)
print(toRaw(state) == obj1) -- true
print(toRaw(state) == obj2) -- false (different objects)
```

1. **Performance Optimization:**

```lua
-- Temporarily bypass reactivity for bulk updates
local state = reactive({ items = {} })

local function bulkAdd(items)
    local raw = toRaw(state)
    
    -- No reactivity overhead during loop
    for i, item in ipairs(items) do
        table.insert(raw.items, item)
    end
    
    -- Trigger single update at end
    state.items = raw.items
end
```

**Debugging:**

```lua
local state = reactive({ user = { name = "Alice" } })

-- Inspect original object structure
print("Original:", toRaw(state))
print("Proxy:", state)
```

**Note:** Returns the value as-is if it's not a proxy. Safe to call on any value.

---

### `triggerRef(ref: Ref<any>)`

Manually triggers dependency updates for a `shallowRef()`. Useful when you've mutated a shallowRef's internal data without replacing the entire value.

```lua
local state = shallowRef({ count = 0, items = {} })

-- Mutating doesn't trigger updates (shallow ref)
state.value.count = 10 -- No update triggered
table.insert(state.value.items, "new") -- No update triggered

-- Manually trigger update
triggerRef(state) -- Now all watchers/effects re-run

-- Alternative: Replace entire value (auto-triggers)
state.value = { count = 10, items = {"new"} } -- Triggers automatically
```

**Type Definition:**

```lua
function triggerRef(ref: Ref<any>)
```

**Use Cases:**

1. **Optimized Bulk Updates:**

```lua
local largeList = shallowRef({})

local function addManyItems(items)
    -- Batch mutations without triggering each time
    for _, item in ipairs(items) do
        table.insert(largeList.value, item)
    end
    
    -- Single update at the end
    triggerRef(largeList)
end
```

**External State Integration:**

```lua
-- Integrate with CollectionService
local CollectionService = game:GetService("CollectionService")
local taggedParts = shallowRef(CollectionService:GetTagged("Coin"))

CollectionService:GetInstanceAddedSignal("Coin"):Connect(function(part)
    table.insert(taggedParts.value, part)
    triggerRef(taggedParts) -- Notify UI to update
end)

CollectionService:GetInstanceRemovedSignal("Coin"):Connect(function(part)
    local index = table.find(taggedParts.value, part)
    if index then
        table.remove(taggedParts.value, index)
        triggerRef(taggedParts)
    end
end)
```

1. **Manual Invalidation:**

```lua
local cache = shallowRef({ data = nil, timestamp = 0 })

local function invalidateCache()
    cache.value.data = nil
    cache.value.timestamp = 0
    triggerRef(cache) -- Force UI to show loading state
end
```

**Comparison:**

```lua
-- Regular ref: Deep tracking
local deepRef = ref({ count = 0 })
deepRef.value.count = 5 -- Auto-triggers

-- Shallow ref: Manual trigger needed
local shallowRef = shallowRef({ count = 0 })
shallowRef.value.count = 5 -- Does NOT trigger
triggerRef(shallowRef) -- Now triggers
```

---

### `customRef<T>(factory: (track: () -> (), trigger: () -> ()) -> { get: () -> T, set: (value: T) -> () }): Ref<T>`

Creates a ref with **custom control** over dependency tracking and triggering. Enables advanced patterns like debouncing, validation, lazy loading, and custom state synchronization.

**Factory Pattern:**
The factory function receives two callbacks:

- `track()` - Call when the value is accessed (dependency tracking)
- `trigger()` - Call when the value changes (notify dependents)

And must return:

- `get()` - Custom getter logic
- `set(value)` - Custom setter logic

**Type Definition:**

```lua
type CustomRefFactory<T> = (
    track: () -> (),
    trigger: () -> ()
) -> {
    get: () -> T,
    set: (value: T) -> ()
}

function customRef<T>(factory: CustomRefFactory<T>): Ref<T>
```

#### Example 1: Debounced Ref (Common Use Case)

```lua
-- Useful for search inputs, auto-save, etc.
local function useDebouncedRef(value, delay)
    local actualValue = value
    local timer = nil
    
    return customRef(function(track, trigger)
        return {
            get = function()
                track() -- Track dependency
                return actualValue
            end,
            
            set = function(newValue)
                -- Cancel previous timer
                if timer then
                    timer:Cancel()
                end
                
                -- Delay the update
                timer = task.delay(delay, function()
                    actualValue = newValue
                    trigger() -- Notify dependents
                    timer = nil
                end)
            end
        }
    end)
end

-- Usage in search component
local searchQuery = useDebouncedRef("", 0.3) -- 300ms debounce

watchEffect(function()
    print("Search for:", searchQuery.value)
    -- API call happens only after 300ms of no typing
    searchAPI(searchQuery.value)
end)

-- User types fast
searchQuery.value = "h"
searchQuery.value = "he"
searchQuery.value = "hel"
searchQuery.value = "hello"
-- Only triggers once after 300ms with "hello"
```

#### Example 2: Validation Ref

```lua
local function useValidatedRef(initialValue, validator)
    local value = initialValue
    
    return customRef(function(track, trigger)
        return {
            get = function()
                track()
                return value
            end,
            
            set = function(newValue)
                if validator(newValue) then
                    value = newValue
                    trigger()
                else
                    warn("Validation failed for value:", newValue)
                end
            end
        }
    end)
end

-- Usage: Age must be between 0-120
local age = useValidatedRef(25, function(val)
    return type(val) == "number" and val >= 0 and val <= 120
end)

age.value = 30 -- ✅ Valid, triggers update
age.value = 150 -- ❌ Invalid, warns, doesn't update
```

#### Example 3: Lazy Ref (Compute on First Access)

```lua
local function useLazyRef(factory)
    local value = nil
    local computed = false
    
    return customRef(function(track, trigger)
        return {
            get = function()
                if not computed then
                    value = factory()
                    computed = true
                end
                track()
                return value
            end,
            
            set = function(newValue)
                value = newValue
                computed = true
                trigger()
            end
        }
    end)
end

-- Usage: Expensive computation only when needed
local expensiveData = useLazyRef(function()
    print("Computing...")
    task.wait(2)
    return { result = "expensive" }
end)

-- Not computed yet
print("Created ref")

-- First access triggers computation
print(expensiveData.value) -- Prints "Computing..." then result
print(expensiveData.value) -- Uses cached value
```

#### Example 4: Roblox DataStore Sync

```lua
local DataStoreService = game:GetService("DataStoreService")
local playerStore = DataStoreService:GetDataStore("PlayerData")

local function useDataStoreRef(player, key, defaultValue)
    local value = defaultValue
    
    -- Load initial value
    task.spawn(function()
        local success, data = pcall(function()
            return playerStore:GetAsync(player.UserId .. "_" .. key)
        end)
        
        if success and data ~= nil then
            value = data
        end
    end)
    
    return customRef(function(track, trigger)
        return {
            get = function()
                track()
                return value
            end,
            
            set = function(newValue)
                value = newValue
                trigger()
                
                -- Auto-save to DataStore (debounced in production)
                task.spawn(function()
                    pcall(function()
                        playerStore:SetAsync(
                            player.UserId .. "_" .. key, 
                            newValue
                        )
                    end)
                end)
            end
        }
    end)
end

-- Usage
local playerGold = useDataStoreRef(player, "gold", 0)

playerGold.value = 100 -- Auto-saves to DataStore
```

#### Example 5: Readonly Computed Re

```lua
local function useReadonlyComputed(getter)
    return customRef(function(track, trigger)
        return {
            get = function()
                track()
                return getter()
            end,
            
            set = function()
                warn("Cannot set readonly computed ref!")
            end
        }
    end)
end

local count = ref(0)
local double = useReadonlyComputed(function()
    return count.value * 2
end)

print(double.value) -- 0
count.value = 5
print(double.value) -- 10
double.value = 20 -- ⚠️ Warning: Cannot set
```

**Advanced Patterns:**

- **Throttling:** Like debounce, but ensures minimum interval between updates
- **Rate Limiting:** Limit number of updates per time window
- **Conditional Updates:** Only trigger on specific conditions (e.g., value changed by > 10%)
- **Sync to External State:** Two-way sync with external systems
- **Undo/Redo:** Track history in set(), provide undo() method
- **Logging:** Log all get/set operations for debugging

---

### `effectScope(detached?: boolean): EffectScope`

Creates a scope to collect and manage effects created within it. Enables batch cleanup, nested scopes, and plugin-like architectures. Essential for managing complex reactive logic that isn't tied to component lifecycles.

**Type Definition:**

```lua
type EffectScope = {
    active: boolean,           -- Is scope currently active
    effects: { Effect },       -- Effects created in this scope
    cleanups: { () -> () },    -- Cleanup callbacks registered
    scopes: { EffectScope },   -- Child scopes
    parent: EffectScope?,      -- Parent scope (if nested)
    
    -- Methods
    run: <T>(fn: () -> T) -> T,  -- Run function in scope context
    stop: () -> ()                -- Stop scope and all children
}

function effectScope(detached: boolean?): EffectScope
```

**Basic Usage:**

```lua
-- Create a scope
local scope = effectScope()

-- Run code inside the scope
scope:run(function()
    -- All effects created here are tracked by the scope
    local count = ref(0)
    
    watchEffect(function()
        print("Count:", count.value)
    end)
    
    effect(function()
        print("Effect running")
    end)
end)

-- Stop all effects at once
scope:stop() -- Cleans up both watchEffect and effect
```

#### Example 1: Plugin System

```lua
-- Composable plugin pattern
local function createPlugin()
    local scope = effectScope()
    local isActive = ref(false)
    
    return {
        activate = function()
            scope:run(function()
                isActive.value = true
                
                -- Register event handlers
                watchEffect(function()
                    if isActive.value then
                        print("Plugin active!")
                    end
                end)
                
                -- Setup timers
                local timer = setInterval(function()
                    print("Plugin tick")
                end, 1)
                
                -- Cleanup when scope stops
                onScopeDispose(function()
                    clearInterval(timer)
                    print("Plugin deactivated!")
                end)
            end)
        end,
        
        deactivate = function()
            scope:stop() -- Cleans up ALL effects and timers
            isActive.value = false
        end
    }
end

-- Usage
local plugin = createPlugin()
plugin.activate()   -- Starts plugin
plugin.deactivate() -- Cleans up everything
```

#### Example 2: Nested Scopes

```lua
local parentScope = effectScope()

parentScope:run(function()
    local count = ref(0)
    
    watchEffect(function()
        print("Parent:", count.value)
    end)
    
    -- Create child scope (non-detached by default)
    local childScope = effectScope()
    
    childScope:run(function()
        watchEffect(function()
            print("Child:", count.value * 2)
        end)
    end)
    
    -- Stopping parent also stops child
    task.delay(2, function()
        parentScope:stop() -- Both parent and child effects stop
    end)
end)
```

#### Example 3: Detached Scopes

```lua
local parentScope = effectScope()

parentScope:run(function()
    -- Detached scope is NOT linked to parent
    local detachedScope = effectScope(true) -- detached = true
    
    detachedScope:run(function()
        watchEffect(function()
            print("Detached effect")
        end)
    end)
    
    -- Stopping parent does NOT stop detached child
    parentScope:stop() -- Only parent effects stop
    
    -- Must manually stop detached scope
    detachedScope:stop()
end)
```

#### Example 4: Roblox Service Manager

```lua
local ServiceManager = {}
ServiceManager.scopes = {}

function ServiceManager.startService(name, setup)
    if ServiceManager.scopes[name] then
        warn("Service already running:", name)
        return
    end
    
    local scope = effectScope()
    ServiceManager.scopes[name] = scope
    
    scope:run(function()
        setup() -- Run service setup (creates effects, watches, etc.)
        
        onScopeDispose(function()
            print("Service stopped:", name)
        end)
    end)
    
    print("Service started:", name)
end

function ServiceManager.stopService(name)
    local scope = ServiceManager.scopes[name]
    if scope then
        scope:stop()
        ServiceManager.scopes[name] = nil
    end
end

function ServiceManager.stopAllServices()
    for name, scope in pairs(ServiceManager.scopes) do
        scope:stop()
    end
    ServiceManager.scopes = {}
end

-- Usage
ServiceManager.startService("Analytics", function()
    local events = ref(0)
    
    watchEffect(function()
        print("Total events:", events.value)
    end)
    
    game.Players.PlayerAdded:Connect(function()
        events.value = events.value + 1
    end)
end)

ServiceManager.startService("Chat", function()
    -- Chat service setup...
end)

-- Later: Stop specific service
ServiceManager.stopService("Analytics")

-- Or stop all
ServiceManager.stopAllServices()
```

#### Example 5: Temporary Scope for Testing

```lua
-- Create isolated scope for testing
local function withScope(fn)
    local scope = effectScope()
    
    local result = scope:run(function()
        return fn()
    end)
    
    -- Auto-cleanup after test
    scope:stop()
    
    return result
end

-- Usage in tests
withScope(function()
    local count = ref(0)
    
    watchEffect(function()
        print(count.value)
    end)
    
    count.value = 5
    -- Effects auto-clean up when function returns
end)
```

**Use Cases:**

- **Plugin Systems:** Enable/disable plugins with full cleanup
- **Service Managers:** Start/stop services dynamically
- **Feature Flags:** Conditionally activate reactive features
- **Testing:** Isolated reactive environments for unit tests
- **Dynamic Modules:** Load/unload modules with reactive logic
- **State Machines:** Manage state-specific reactive behavior

**Comparison with Components:**

- Components auto-cleanup on unmount
- Scopes allow cleanup outside component lifecycle
- Scopes enable shared reactive logic across components

---

### `getCurrentScope(): EffectScope?`

Returns the currently active effect scope, or `nil` if no scope is active.

```lua
local scope = effectScope()

scope:run(function()
    local currentScope = getCurrentScope()
    print(currentScope == scope) -- true
    
    watchEffect(function()
        print("Running in scope:", getCurrentScope())
    end)
end)

-- Outside scope
print(getCurrentScope()) -- nil
```

**Type Definition:**

```lua
function getCurrentScope(): EffectScope?
```

**Use Cases:**

1. **Conditional Scope Registration:**

```lua
local function createManagedEffect(fn)
    local scope = getCurrentScope()
    
    if scope then
        -- Register with current scope
        return effect(fn)
    else
        -- Create standalone effect
        local eff = effect(fn)
        
        -- Manual cleanup
        return {
            stop = function()
                eff:stop()
            end
        }
    end
end
```

**Scope-Aware Utilities:**

```lua
local function registerCleanup(fn)
    local scope = getCurrentScope()
    
    if scope then
        onScopeDispose(fn)
    else
        warn("No active scope - cleanup won't be registered!")
    end
end

-- Usage
effectScope():run(function()
    local connection = someEvent:Connect(function() end)
    
    registerCleanup(function()
        connection:Disconnect()
    end)
end)
```

1. **Debugging:**

```lua
local function debugScope()
    local scope = getCurrentScope()
    
    if scope then
        print("Active scope:", scope)
        print("Effects in scope:", #scope.effects)
        print("Cleanups registered:", #scope.cleanups)
    else
        print("No active scope")
    end
end
```

---

### `onScopeDispose(fn: () -> (), failSilently?: boolean)`

Registers a cleanup callback to run when the current effect scope stops. Must be called inside an active scope (inside `effectScope():run()`).

```lua
local scope = effectScope()

scope:run(function()
    local connection = someEvent:Connect(function()
        print("Event fired!")
    end)
    
    -- Register cleanup
    onScopeDispose(function()
        connection:Disconnect()
        print("Scope disposed, connection cleaned up!")
    end)
end)

-- Later: triggers cleanup
scope:stop() -- Prints: "Scope disposed, connection cleaned up!"
```

**Type Definition:**

```lua
function onScopeDispose(fn: () -> (), failSilently: boolean?)
```

#### Example 1: Resource Cleanup

```lua
local scope = effectScope()

scope:run(function()
    -- Create resources
    local part = Instance.new("Part")
    part.Parent = workspace
    
    local heartbeatConnection = game:GetService("RunService").Heartbeat:Connect(function()
        part.CFrame = part.CFrame * CFrame.Angles(0, math.rad(1), 0)
    end)
    
    -- Register cleanup for ALL resources
    onScopeDispose(function()
        heartbeatConnection:Disconnect()
        part:Destroy()
        print("Cleanup complete!")
    end)
end)

scope:stop() -- Cleans up part and connection
```

#### Example 2: Multiple Cleanup Callbacks

```lua
local scope = effectScope()

scope:run(function()
    -- Each cleanup is independent
    onScopeDispose(function()
        print("Cleanup 1")
    end)
    
    onScopeDispose(function()
        print("Cleanup 2")
    end)
    
    onScopeDispose(function()
        print("Cleanup 3")
    end)
end)

scope:stop()
-- Prints:
-- "Cleanup 1"
-- "Cleanup 2"
-- "Cleanup 3"
```

### Example 3: Fail Silently (Advanced)

```lua
-- By default, warns if called outside scope
onScopeDispose(function()
    print("Cleanup")
end)
-- ⚠️ Warning: onScopeDispose called without active scope

-- Suppress warning with failSilently = true
onScopeDispose(function()
    print("Cleanup")
end, true) -- No warning
```

**Use Cases:**

- **Event Listener Cleanup:** Disconnect all event connections
- **Instance Cleanup:** Destroy created Instances
- **Timer Cleanup:** Cancel timers and intervals
- **External API Cleanup:** Close HTTP connections, stop streams
- **State Restoration:** Restore original state on scope disposal

**Execution Order:**

- Cleanups run in **registration order** (first registered, first executed)
- All cleanups execute when scope:stop() is called
- Child scope cleanups run before parent scope cleanups

**Comparison with Component Lifecycle:**

```lua
-- Component: Use onUnmounted
setup = function()
    onUnmounted(function()
        print("Component unmounting")
    end)
end

-- Effect Scope: Use onScopeDispose
effectScope():run(function()
    onScopeDispose(function()
        print("Scope stopping")
    end)
end)w
```

---

## Component API

### `defineComponent(options): ComponentDefinition`

Defines a component with setup, render, and props.

```lua
local MyComponent = defineComponent({
    -- Component name (for debugging)
    name = "MyComponent",
    
    -- Props schema (optional, validated in dev mode)
    props = {
        title = { type = "string", required = true },
        count = { type = "number", required = false }
    },
    
    -- Setup function
    setup = function(props, context)
        local count = ref(props.count or 0)
        
        local increment = function()
            count.value = count.value + 1
        end
        
        -- Return render function
        return function()
            return h("Frame", {}, {
                h("TextLabel", { Text = props.title }),
                h("TextButton", { 
                    Text = "Count: " .. count.value,
                    onClick = increment
                })
            })
        end
    end
})
```

**Type Definition:**

```lua
type PropSpec = {
    type: "string" | "number" | "boolean" | "table" | "function",
    required: boolean?,
    default: any?,  -- Default value (primitive or factory function)
    validator: ((value: any) -> boolean)?  -- Custom validation function
}

type PropSchema = { [string]: PropSpec }

type ComponentContext = {
    emit: (eventName: string, ...any) -> (),
    provide: (key: any, value: any) -> (),
    inject: (key: any, default: any?) -> any,
    slots: { VNode },
    attrs: { [string]: any },  -- Non-declared props
    expose: (exposed: { [string]: any }?) -> (),  -- Expose public API
    onUnmounted: (fn: () -> ()) -> ()
}

type ComponentOptions = {
    name: string?,
    props: PropSchema?,
    inheritAttrs: boolean?,  -- Whether to auto-apply attrs to root element
    setup: ((props: table, context: ComponentContext) -> (() -> VNode))?,
    render: ((props: table) -> VNode)?
}
```

**Prop Features:**

#### Default Values

Props can have default values (primitive or factory functions):

```lua
local MyComponent = defineComponent({
    props = {
        -- Primitive default
        count = {
            type = "number",
            default = 0
        },
        
        -- Factory function default (for objects/tables)
        config = {
            type = "table",
            default = function()
                return { enabled = true, timeout = 5000 }
            end
        },
        
        -- String default
        message = {
            type = "string",
            default = "Hello World"
        }
    },
    
    setup = function(props)
        -- props.count is 0 if not provided
        -- props.config is { enabled = true, timeout = 5000 } if not provided
        -- Each component instance gets its own config table
    end
})
```

**Why factory functions?** Factory functions create new instances for each component, preventing shared references:

```lua
-- BAD: All instances share the same table
default = { items = {} }

-- GOOD: Each instance gets its own table
default = function() return { items = {} } end
```

#### Prop Validators

Custom validation functions provide runtime type safety:

```lua
local UserProfile = defineComponent({
    props = {
        age = {
            type = "number",
            validator = function(val)
                return val >= 0 and val <= 120
            end
        },
        
        email = {
            type = "string",
            validator = function(val)
                return string.match(val, ".+@.+%.%w+") ~= nil
            end
        },
        
        role = {
            type = "string",
            validator = function(val)
                local validRoles = { "admin", "user", "guest" }
                for _, role in ipairs(validRoles) do
                    if val == role then return true end
                end
                return false
            end
        }
    }
})
```

**Validation behavior:**

- Only runs in Studio mode (dev mode)
- Warnings are logged to console
- Component continues to render even if validation fails

**Context Methods:**

#### `context.attrs: { [string]: any }`

Non-declared props are automatically separated into `attrs`. Useful for wrapper components and passing through attributes.

```lua
local Wrapper = defineComponent({
    props = {
        title = { type = "string" }  -- Only 'title' is declared
    },
    
    setup = function(props, context)
        -- context.attrs contains all non-declared props
        print("Title:", props.title)
        print("Attrs:", context.attrs)
        
        return function()
            -- Pass attrs to child
            return h("Frame", context.attrs, {
                h("TextLabel", { Text = props.title })
            })
        end
    end
})

-- Usage
h(Wrapper, {
    title = "My Title",  -- Goes to props
    id = "container",    -- Goes to attrs
    class = "main",      -- Goes to attrs
    Size = UDim2.new(1, 0, 1, 0)  -- Goes to attrs
})
```

#### `context.expose(exposed: { [string]: any }?)`

Exposes specific methods/values to parent components via template refs. Only exposed members are accessible.

```lua
local Counter = defineComponent({
    setup = function(props, context)
        local count = ref(0)
        local history = ref({})
        
        local function increment()
            count.value = count.value + 1
            table.insert(history.value, count.value)
        end
        
        local function reset()
            count.value = 0
            history.value = {}
        end
        
        -- Only expose specific public API
        context.expose({
            increment = increment,
            reset = reset,
            count = count,  -- Expose reactive ref
            -- history is NOT exposed - stays private
        })
        
        return function()
            return h("TextButton", {
                Text = tostring(count.value),
                onClick = increment
            })
        end
    end
})

-- Parent component accessing exposed API
local Parent = defineComponent({
    setup = function()
        local counterRef = ref(nil)
        
        onMounted(function()
            -- Access exposed API via template ref
            if counterRef.value then
                counterRef.value.increment()
                print("Count:", counterRef.value.count.value)
                counterRef.value.reset()
            end
        end)
        
        return function()
            return h(Counter, {
                ref = counterRef  -- Template ref
            })
        end
    end
})
```

**Benefits:**

- **Encapsulation**: Only expose what's needed
- **Type safety**: Clear contract between parent/child
- **Maintainability**: Easy to see public API at a glance

**Without expose():** If no expose() is called, the template ref gets the entire component instance.

#### `context.emit(eventName: string, ...args)`

Emits an event to parent component.

```lua
setup = function(props, context)
    local handleClick = function()
        context.emit("buttonClicked", "some data")
    end
    
    return function()
        return h("TextButton", { onClick = handleClick })
    end
end

-- Parent component
h(ChildComponent, {
    onButtonClicked = function(data)
        print("Button clicked with:", data)
    end
})
```

#### `context.provide(key: any, value: any)`

Provides a value to descendant components.

```lua
setup = function(props, context)
    context.provide("theme", { color = Color3.fromRGB(255, 0, 0) })
end
```

#### `context.inject(key: any, default: any?): any`

Injects a value provided by an ancestor component.

```lua
setup = function(props, context)
    local theme = context.inject("theme", { color = Color3.fromRGB(0, 0, 0) })
    print(theme.color)
end
```

#### `context.slots: { VNode }`

Access to child content passed to the component.

```lua
setup = function(props, context)
    return function()
        return h("Frame", {}, context.slots) -- Render children
    end
end
```

---

## Rendering API

### `h(type, props?, children?): VNode`

Creates a virtual node (VNode). The hyperscript function for creating UI elements.

```lua
-- Simple element
h("TextLabel", {
    Size = UDim2.fromOffset(200, 50),
    Text = "Hello"
})

-- With children
h("Frame", {
    Size = UDim2.fromOffset(300, 200),
    BackgroundColor3 = Color3.fromRGB(50, 50, 50)
}, {
    h("TextLabel", { Text = "Child 1" }),
    h("TextLabel", { Text = "Child 2" })
})

-- Component
h(MyComponent, { title = "Hello", count = 5 })

-- Functional component
h(function(props)
    return h("TextLabel", { Text = props.message })
end, { message = "Hi!" })
```

**Type Definition:**

```lua
type ElementType = string | ComponentDefinition | (props: table) -> VNode

function h(
    type: ElementType,
    props: { [string]: any }?,
    children: { VNode | string | (() -> VNode) }?
): VNode
```

**Props:**

- Any Roblox Instance property (Size, Position, Text, etc.)
- Event handlers prefixed with `on` (onClick, onActivated, etc.)
- Special props: `key`, `transition`, `__directives`

**Children:**

- Can be VNodes, strings, functions, or nested arrays
- Strings are rendered as TextLabels (or set as Text for text elements)

---

### `hIf(condition: boolean, vnode: VNode): VNode?`

Conditional rendering helper.

```lua
local showLabel = ref(true)

return function()
    return h("Frame", {}, {
        hIf(showLabel.value, h("TextLabel", { Text = "Visible" })),
        h("TextButton", {
            Text = "Toggle",
            onClick = function()
                showLabel.value = not showLabel.value
            end
        })
    })
end
```

---

### `hFor<T>(list: { T }, mapper: (item: T, index: number) -> VNode?): { VNode }`

List rendering helper.

```lua
local items = ref({
    { id = 1, name = "Apple" },
    { id = 2, name = "Banana" },
    { id = 3, name = "Cherry" }
})

return function()
    return h("Frame", {}, 
        hFor(items.value, function(item, index)
            return h("TextLabel", {
                key = item.id, -- Important for efficient updates
                Text = item.name,
                LayoutOrder = index
            })
        end)
    )
end
```

---

### `hForParallel<T>(list: { T }, mapper: (item: T, index: number) -> VNode?, keyFn?: (item: T) -> any): { VNode }`

Parallel list rendering helper for large lists (1000+ items). Uses Parallel Luau for CPU-intensive rendering.

```lua
local largeDataset = ref({})
for i = 1, 5000 do
    table.insert(largeDataset.value, { id = i, name = "Item " .. i })
end

return function()
    return h("ScrollingFrame", {}, 
        hForParallel(
            largeDataset.value, 
            function(item, index)
                return h("TextLabel", {
                    key = item.id,
                    Text = item.name,
                    LayoutOrder = index
                })
            end,
            function(item) return item.id end -- Optional key function
        )
    )
end
```

**Performance Benefits:**

- Automatically uses Parallel Luau for lists with 500+ items
- Splits rendering work across multiple threads
- Reduces frame drops during initial render
- Falls back to regular rendering for small lists (<500 items)

**When to use:**

- Rendering 1000+ list items
- CPU-intensive VNode creation (complex calculations per item)
- Large data grids or tables
- Initial render performance is critical

**Note:** For smaller lists (< 500 items), use regular `hFor` to avoid parallel overhead.

---

### `createApp(rootVNode: VNode, options?): App`

Creates an application instance.

```lua
local app = Rivue.createApp(h(RootComponent), {
    usePool = true -- Enable object pooling for performance
})

-- Mount to a container
app:mount(playerGui)

-- Or mount to player's PlayerGui
app:mountToPlayerGui(player)

-- Unmount
app:unmount()

-- Re-render with new root
app:rerender(h(NewRootComponent))

-- Swap root component
app:swapRoot(h(DifferentComponent))
```

**Type Definition:**

```lua
type AppOptions = {
    usePool: boolean? -- Enable Instance pooling
}

type App = {
    mount: (container: Instance) -> (),
    unmount: () -> (),
    rerender: (newRoot: VNode?) -> (),
    swapRoot: (newRoot: VNode) -> (),
    mountToPlayerGui: (player: Player) -> ()
}

function createApp(rootVNode: VNode, options: AppOptions?): App
```

---

### `Rivue.mount(componentOrVNode, parent, options?)`

Convenience method to create and mount an app in one call.

```lua
Rivue.mount(h(App), playerGui, { usePool = true })
```

---

