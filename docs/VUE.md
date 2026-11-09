[Docs](README.md) › **Rivue for Vue developers**

![Vue / Rivue](assets/diagrams/vue-rivue-banner.webp)

# Rivue for Vue developers

Good news: if you know Vue 3, you already know most of Rivue. It's Vue's runtime (reactivity,
components, the virtual DOM) rewritten in Luau, and we kept Vue's names anywhere the idea carries
over.

The one big thing missing is the template compiler. You write the render function a template would
have compiled to, made of `h()` calls, and Rivue turns it into Roblox Instances instead of DOM
nodes.

```mermaid
flowchart LR
    subgraph vue["Vue"]
        T["template"] --> C["compiler"] --> RF["render function<br/>h() calls"] --> D["DOM"]
    end
    subgraph rivue["Rivue"]
        RF2["render function<br/>h() calls, written by you"] --> I["Roblox Instances"]
    end
```

## Templates to render functions

Think of this table as a phrasebook. Find the template bit you'd normally write on the left, and
the Luau that does the same thing is on the right.

| Vue template | Rivue |
|--------------|-------|
| `<div class="card">` | `h("Frame", { class = "card" })` (classes from `app:styles()` or the `styles` option) |
| `:class="{ active: isActive }"` / `:class="[a, b]"` | `class = { active = isActive }` / `class = { a, b }` |
| `<style scoped>` | the component's `styles = { ... }` option |
| `display: flex; gap: 8px` | `layout = { direction = "horizontal", gap = 8 }`, `flex = "fill"` on children |
| `:size="size"` | `Size = size` |
| `@click="onClick"` | `onClick = onClick` |
| `@update:modelValue` | `["onUpdate:modelValue"] = fn` |
| `v-if="open"` | `Rivue.hIf(open.value, h(...))` or `if open.value then h(...) else nil` |
| `v-else` | `if a then h(A) else h(B)` |
| `v-show="open"` | `vShow = open.value` |
| `v-for="item in items" :key="item.id"` | `Rivue.hFor(items.value, function(item) return h(..., { key = item.id }) end)` |
| `v-model="name"` | `model = name` (TextBox, or a component using `defineModel`), or `model = "name"` in `render(ctx)` |
| `v-model:title="t" v-model:body="b"` | `models = { title = t, body = b }`, with `defineModel({ name = "title" })` and `defineModel({ name = "body" })` in the child |
| `v-model.trim` / `.number` / `.lazy` | `modelModifiers = { trim = true }` (and `number`, `lazy`) |
| `:hover` / `:active` / `:disabled` in CSS | `hover`, `pressed`, `disabled` variants in a style class |
| `@media` queries | `phone`, `tablet`, `desktop`, `console` variants in a style class |
| `v-focus` / custom `v-x` | `vFocus = true` / `vX = value` |
| `v-memo="[a, b]"` | `memo = { a, b }` |
| `v-once` | `vOnce = true` |
| `ref="input"` | `ref = "input"` + `Rivue.useTemplateRef("input")` |
| `<slot name="header" :title="t" />` | `ctx.renderSlot("header", { title = t })` |
| `<template #header="{ title }">` | `header = function(scope) ... end` in the children table |
| `<Teleport to="body">` | `h(Rivue.Teleport, { to = screenGui }, ...)` |
| `<Transition name="fade">` | `h(Rivue.Transition, { tweenInfo = ..., from = { BackgroundTransparency = 1 } }, ...)` |
| `<KeepAlive>` / `<Suspense>` | `Rivue.KeepAlive` / `Rivue.Suspense` |
| `{{ count }}` | `Text = tostring(ctx.count)` in `render(ctx)`, or `` Text = `{count.value}` `` in setup's render function |
| `components: { ItemRow }` | `components = { ItemRow = ItemRow }`, then `h("ItemRow", ...)` |
| `items.push(x)` / `items.splice(i, 1)` | `Rivue.array.push(items, x)` / `Rivue.array.splice(items, i, 1)` |

## script setup to defineComponent

```vue [Vue] tab
<script setup>
const props = defineProps({ start: { type: Number, default: 0 } })
const emit = defineEmits(["change"])
const count = ref(props.start)
const doubled = computed(() => count.value * 2)
onMounted(() => console.log("mounted"))
</script>
```

```lua [Rivue] tab
local Counter = Rivue.defineComponent({
	name = "Counter",
	props = { start = { type = "number", default = 0 } },
	emits = { "change" },
	setup = function(props, ctx)
		local count = Rivue.ref(props.start)
		Rivue.onMounted(function()
			print("mounted")
		end)
		return {
			count = count,
			doubled = Rivue.computed(function()
				return count.value * 2
			end),
			increment = function()
				count.value += 1
				ctx.emit("change", count.value)
			end,
		}
	end,
	render = function(ctx)
		return h("TextButton", { Text = `{ctx.count} ({ctx.doubled})`, onClick = ctx.increment })
	end,
})
```

`setup` returns whatever `render(ctx)` gets to use, the same way `<script setup>` exposes its
bindings to the template. `ctx` even unwraps refs for you, just like a template does.

That's the form these docs use everywhere, but two shorter forms work too:

* `setup` can return the render function itself.
* `Rivue.defineComponent(function(props, ctx) ... end, { name = "Counter" })` takes only a setup
  function.

## Same names, same behaviour

Everything here works the way you'd expect from Vue, so there's nothing new to learn.

| Area | APIs |
|------|------|
| Reactivity | `ref`, `shallowRef`, `reactive`, `shallowReactive`, `readonly`, `shallowReadonly`, `computed` (getter and get/set), `customRef`, `triggerRef`, `toRef`, `toRefs`, `toValue`, `unref`, `toRaw`, `markRaw`, `isRef`, `isReactive`, `isReadonly`, `isProxy`, `isShallow` |
| Watching | `watch` (`immediate`, `deep` incl. a depth number, `flush`, `once`, multiple sources, pause/resume handle), `watchEffect`, `watchPostEffect`, `watchSyncEffect`, `onWatcherCleanup`, `getCurrentWatcher`, `onEffectCleanup` |
| Scopes | `effectScope` (with `pause`/`resume`), `getCurrentScope`, `onScopeDispose` |
| Lifecycle | `onBeforeMount`, `onMounted`, `onBeforeUpdate`, `onUpdated`, `onBeforeUnmount`, `onUnmounted`, `onActivated`, `onDeactivated`, `onErrorCaptured`, `onRenderTracked`, `onRenderTriggered` |
| Components | `defineComponent`, `defineAsyncComponent`, `defineModel`, `useAttrs`, `useSlots`, `useTemplateRef`, `useId`, `getCurrentInstance`, `provide`, `inject`, `hasInjectionContext`, `resolveComponent` |
| Render | `h`, `Fragment`, `mergeProps`, `cloneVNode`, `isVNode`, `nextTick` |
| App | `createApp`, `app.mount/unmount/provide/component/directive/use/onUnmount/runWithContext`, `app.config.errorHandler/warnHandler/globalProperties/performance/idPrefix` |
| Built-ins | `Transition` (with `mode` `"out-in"` and `"in-out"`), `TransitionGroup`, `KeepAlive`, `Teleport` (with `to`, `disabled` and `defer`), `Suspense` (with `pending`, `fallback` and `resolve` events) |

## Differences to know

Here's where Rivue stops being a straight copy. None of these are hard, but they will bite you once
if you don't know about them.

### Proxies and Luau

`.value` and reactive proxies behave just like they do in Vue. Luau has two gaps, though, and they
change how you loop over and edit lists:

> [!WARNING]
> Luau has no `__pairs` or `__ipairs`, so `pairs()`, `ipairs()` and `next()` see an empty table on
> a reactive proxy. Loop with `for k, v in state do` or a numeric loop.

> [!WARNING]
> `table.insert` and `table.remove` sneak around the proxy, so nothing re-renders. Anywhere you'd
> reach for JavaScript's array methods, use [`Rivue.array`](api/array.md) instead (`push`,
> `splice`, `removeWhere`, `sort` and the rest).

### No compiler

Props destructuring, `<style>` blocks and single-file components all need the compiler, so they
aren't here. Instead:

* Each component is a ModuleScript ([Organising a project](guide/10-organising-a-project.md) shows
  a layout).
* The `defineProps` and `defineEmits` macros become the `props` and `emits` options.

Every render builds its vnodes from scratch, and Rivue diffs props shallowly. The static parts
Vue's compiler would hoist for you, you can hoist by hand: build them once outside `render`
([Hoisting static parts](api/render-function.md#hoisting-static-parts)). `memo` and keys cover the
rest.

### Vapor mode

Vue 3.6 adds Vapor mode, where components render once and update the DOM directly. Rivue has an
experimental version of it. A component with `vapor = true` renders once, state reaches Instances
through bindings, and `Rivue.createIf` and `Rivue.createFor` stand in for `v-if` and `v-for`.

The catch is that Vue compiles templates into that form for you, while in Rivue you write the
bindings yourself. See [Vapor mode](api/vapor.md) for the details.

### Instances instead of the DOM

Element types are Roblox ClassNames, and props are Instance properties and events. Styling is just
properties too, grouped into `class` styles, plus a few modifier props like `cornerRadius`,
`padding` and `layout`.

> [!IMPORTANT]
> There's no cascade. A class styles the element it's on and nothing else, so children don't
> inherit text colour or font from their parent's class.

Events follow Roblox. `onClick` connects `Activated`, and `onX` connects the event `X`, or the
changed signal of property `X` when there's no event by that name.

### Transitions are tweens

`from` takes the place of Vue's `*-enter-from` and `*-leave-to` classes, and TweenService does the
actual animating.

### Client only

> [!NOTE]
> There's no SSR and no hydration. Rivue runs on the client, and that's it.

### Vue Router

[RivueRouter](api/router.md) follows Vue Router 4 and ships as its own package, just like Vue's.
`createRouter`, `RouterView`, `RouterLink`, `useRoute`, nested and named views, the guards,
navigation failures and `scrollBehavior` all keep their names and behaviour.

Roblox has no URLs, though, so a few things had to change:

* Routes have names but no paths, and there's no hash.
* `query` is a table.
* Guards yield, where Vue's return Promises.

Those cover most of the [differences from Vue Router](api/router.md#differences-from-vue-router).

### Things Vue doesn't have

Roblox needs a few extras that Vue has no answer for: `VirtualList`, `useTween` and `useSpring`,
`useViewportSize`, `useInputType`, `useSafeArea`, `useSelection`, `useGamepadFocus`, `useAsync`,
`attributeRef`, `useTag`, and the Instance pool.

A few more cover things Vue leaves to other libraries: `Dialog`, `ErrorBoundary`,
`Row`/`Column`/`Spacer`, `Rivue.transitions`, `Rivue.bind` for property bindings, and
`testing.render` in the style of Vue Testing Library.
