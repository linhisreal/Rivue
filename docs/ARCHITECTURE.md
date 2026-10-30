[Docs](README.md) › **Architecture**

# Architecture

How Rivue works under the hood: where each piece lives, how state changes reach the screen, and
the odd engine limits we had to work around along the way.

> [!NOTE]
> This page is for people changing Rivue itself. If you just want to use it, the
> [API reference](API.md) is what you're after.

## Packages

Four packages, and only one of them depends on another.

| Package | Source | Depends on |
|---|---|---|
| RivueUI | `packages/rivue-ui/src` | nothing |
| RivueRemote | `packages/rivue-remote/src/init.luau` | nothing |
| RivueRouter | `packages/rivue-router/src/init.luau` | the game's RivueUI |
| RivueDevTools | `packages/rivue-devtools/src` | attributes RivueUI writes |

## Modules

`src/init.luau` returns `runtime/main`:

```
main.luau           public API; ties watch/effect to their component
types.luau          exported types
reactivity.luau     proxies, refs, computed, effects, watch, scopes
scheduler.luau      micro queue, frame queues, component update queue
array.luau          Rivue.array
h.luau              vnodes, slots, hFor/hIf, Fragment
component.luau      instances, props/attrs, emits, hooks, provide/inject, errors
renderer.luau       mount/patch/unmount, events, props, transitions, KeepAlive, Teleport, createApp
builtins.luau       Suspense, KeepAlive, Transition, TransitionGroup, VirtualList, ViewportModel
ui.luau             ErrorBoundary, Dialog, Row, Column, Spacer
transitions.luau    fade, slide and pop presets
directives.luau     directives and model helpers
composables.luau    useAttrs, useSlots, defineModel, useTheme, useStyles, useAsync
roblox.luau         attributeRef, useTag, RunService hooks, viewport/input/selection/tween/spring
pool.luau           Instance pool
testing.luau        Rivue.testing
utils.luau          debounce, throttle, helpers
debug.luau          logging, inspect, invariants
```

Requires only ever go one way. Arrows point from a module to the ones that require it (`debug`,
`types` and implied edges are left out so the graph stays readable).

![RivueUI's modules and which ones require which](assets/diagrams/module-graph.webp)

> [!NOTE]
> `builtins` never requires `renderer`. KeepAlive unmounts through `_keepAliveRenderer`, which the
> renderer stores on the instance.

## Reactivity

`reactive(t)` returns an empty proxy whose metatable forwards to the raw table. From there:

* `__index`: tracks the read.
* `__newindex`: triggers whatever read it.
* `__iter` and `__len`: track the table's shape.

Raw tables and proxies are cached in weak-keyed maps, so there's only ever one proxy per table.

Dependencies live in `depMap[target][key]`:

```mermaid
sequenceDiagram
    participant E as running effect
    participant P as proxy
    participant D as depMap[target][key]
    E->>P: read state.coins
    P->>D: track: add E
    Note over E,D: later
    P->>D: write state.coins = 5
    D-->>E: trigger: run E, or hand it to its scheduler
```

- Adding or removing a key triggers `ITERATE_KEY`; array length changes trigger `LENGTH_KEY`.
- A `ref` has its own dep set, like Vue's `RefImpl`.
- Effects re-collect deps every run and don't re-trigger themselves, except render effects
  (`allowRecurse`), since a child can change parent state while mounting.
- Without a scheduler an effect is queued once on the micro queue. `effect.job` skips stopped
  effects.
- Computeds are lazy: a trigger marks them dirty and the getter runs on the next read.
- `watch` flushes by `"pre"` (micro queue), `"post"` (Heartbeat) or `"sync"`. Sync callback errors
  are caught. Paused watchers replay once on resume.
- Each component's `setup` runs in its own detached scope, stopped on unmount or if `setup` errors.

> [!WARNING]
> Computed getters only run in `pcall` up to 16 computeds deep. Luau's limit of about 200 nested C
> calls broke long chains (trust us, we found out the hard way), so keep that guard if you touch
> `computed`.

## Errors

When something throws, `handleError` walks up the parents calling `onErrorCaptured` until one
returns `false`. If nobody handles it, `app.config.errorHandler` gets a turn, and if that's missing
too, it warns.

![Where render, event handler and watcher errors go](assets/diagrams/error-flow.webp)

Event handlers remember the component that patched them, and watchers remember the component whose
`setup` created them. Reactivity can't require `component.luau`, so `component.luau` hands
`reactivity.luau` a reporter instead. Watchers outside any component just warn.

## Scheduler

Three queues, each with its own job:

- **Micro queue:** `queueJob`/`queueEffect`, deduped, for `"pre"` watchers and effects.
- **Update queue:** `queueUpdate({ id, run })`, deduped and sorted by uid so parents render first.
- **Frame queues:** `"render"` (PreRender, Heartbeat on the server) and `"heartbeat"`, deduped,
  each waiting on one `:Once()` connection while non-empty.

One flush on `task.defer` drains the micro and update queues in turn, micro jobs first, until both
are empty. That means work a watcher queues still runs in the same flush.

After 100 passes it warns and drops both queues, which is what stops two effects writing back and
forth until long past the heat death of the universe. `nextTick` callbacks run once the flush ends.

```mermaid
flowchart LR
    W["state changes"] --> S["sync watchers<br/>right away"]
    W --> M["micro queue<br/>pre watchers, effects"]
    M --> U["update queue<br/>components, parents first"]
    U --> N["nextTick resumes"]
    U -.-> H["next Heartbeat<br/>post watchers, frame jobs"]
```

> [!WARNING]
> Roblox silently drops `task.defer` past 80 nested levels, and `pcall` can't catch it. The
> scheduler counts its own depth and moves work to the next Heartbeat past 60, so any new deferred
> work should go through the scheduler, never `task.defer` directly.

## Rendering

### Vnodes

```lua
{ type, props, children, slots?, key, _uid, _owner? }
```

While a vnode is mounted, the renderer adds a few fields of its own, and moves them to the new
vnode on every patch:

| Field | Holds |
|-------|-------|
| `el` | the Instance |
| `_instance` | the component instance |
| `_conns`, `_handlers` | event connections and current handlers |
| `_bindings` | properties bound to a ref or `Rivue.bind()` |
| `_dirs` | directive state |
| `_touched` | props written, for pool resets |
| `_sugar` | generated UICorner etc. |
| `_tween` | running enter tween |
| `_fnTree` | function component output |
| `_teleportTarget` | Teleport target |
| `_keepAlive`, `_kept` | KeepAlive bookkeeping |
| `_transition` | transition config |

### patch(old, new, container)

```mermaid
flowchart TD
    A{"new is nil?"} -- yes --> X["unmount old"]
    A -- no --> R["swap a registered name<br/>for its component"]
    R --> B{"old is nil?"}
    B -- yes --> MT["mount: Fragment, Teleport,<br/>KeepAlive child, component,<br/>function component or element"]
    B -- no --> C{"same type and key?"}
    C -- no --> RM["unmount old, mount new"]
    C -- yes --> UP["update in place"]
```

- `h()` resolves local `components`; `patch` resolves `app:component()` names.
- Elements get props and children while detached and `Parent` last, so layout runs once.
  `onMounted`, directive `mounted`, template refs, `onActivated` and enter tweens wait for the
  outermost `patch`, children first.

### Elements

`setProp` tries each of these in order, and stops at the first one that fits:

1. `__directives`
2. `on*`: alias (`onClick`), event, then property changed signal. Cached per ClassName.
3. `SUGAR_PROPS` (`cornerRadius`, `padding`, `stroke`, `layout`, `flex`, ...), each owning one
   generated child.
4. Properties, exact then PascalCase, cached per ClassName.
5. Otherwise a Studio warning.

- Events connect once and call `vnode._handlers`, so new closures are a table write.
- `class` merges component then app styles under the element's props before the shallow diff.
- `patchElement` skips on matching `memo`, resets removed props with `Pool.restoreDefaults`, and
  leaves a TextBox's typed text unless `Text` changes.
- `patchKeyedChildren` matches keys against old vnodes only, never the parent Instance, since
  another list may share it. Unkeyed children match by position.

![Removing the middle row of a keyed list keeps the other rows' Instances](assets/diagrams/keyed-list.webp)

#### LayoutOrder

After children patch under a `layout` prop or a UI*Layout, `syncLayoutOrder` keeps the longest
increasing run and slots the rest into the gaps. Values start 64 apart and only renumber when a gap
runs out, so moving one item usually writes just one value.

![Removing B and inserting X after C writes one LayoutOrder value](assets/diagrams/layout-order.webp)

> [!IMPORTANT]
> Engine calls cost far more than plain Luau, so the renderer avoids Instance reads, writes and
> `IsA` wherever it can. `tests/offline/Performance.test.luau` fails the moment the engine call
> count goes up.

### Unmounting

- Components stop their render effect, run unmount hooks, then unmount the subtree. If a live
  KeepAlive caches them they're deactivated instead.
- Elements clear connections and directives. Without the pool, children unmount with
  `doRemove = false` and go with the root's `Destroy()`; with the pool each Instance is released.
  Leave transitions keep the Instance until the tween ends.

### Components

- `setup` runs in the instance's scope. With a `render` option, its table becomes setup state and
  `render` gets a context proxy: setup state (via `proxyRefs`), then props, then the setup context.
- The render effect is lazy and schedules an update job by uid. Deactivated components only mark
  dirty and catch up on activation.
- Props and attrs are `shallowReactive`. `propsUnchanged` compares shallowly first (new listener
  closures count as unchanged), and only changes are written through.
- Slots aren't reactive, so the renderer queues a re-render when slot content exists.

## RivueRemote

Requests are `{ action, id, payload }` on one RemoteEvent, and replies go back to that player on
another. `fire()` doesn't expect a reply, so it has no id.

![The checks a request goes through on the server, and the error each one returns](assets/diagrams/remote-request.webp)

- `send`/`sendAll` share one reliable and one unreliable RemoteEvent; a frame's sends to a player
  go as one message.
- `Remote.state` uses the same batches. Each state has a version, so clients keep the newest value
  whatever order the snapshot and updates arrive in. The snapshot is a reserved request.
- RivueUI is found lazily, the way the router does it, and is optional.

## RivueRouter

> [!WARNING]
> RivueRouter requires the game's RivueUI. A second copy would track state separately, so routes
> and components would stop seeing each other's changes.

![The navigation guards in order, and what each return value does](assets/diagrams/router-guard.webp)

- `redirect` resolves before guards.
- Each navigation takes a number; an older one returns `cancelled` when its guard resumes.
- A redirect during `back()`/`go()` becomes a push, since history hasn't moved yet.
- After guards: history, `currentRoute`, `afterEach`, scroll restore.
- Lazy components load between `beforeEnter` and `beforeResolve` and replace their marker.

## DevTools channel

With `app.config.devtools` on, `app:mount()` adds a `RivueDevTools` Configuration tagged
`RivueDevToolsChannel`. From there:

* `Rivue._devtools.event()`: appends to its `RivueTimeline` attribute (the last 50, with sequence
  numbers).
* `Rivue._devtools.route()`: sets `RivueRoute`.

> [!NOTE]
> Both return straight away when no app has devtools on, so call sites don't need a check of their
> own.

## Tests

| Where | How |
|---|---|
| Studio | `dev/client/TestRunner.client.luau` |
| Lune | `lune run test` |
| Roblox server | `lune run cloud-test` ([setup](RELEASING.md#run-the-tests-in-roblox)) |

Lune bundles each suite with `tests/offline/prelude.luau`, which is basically a tiny fake Roblox:
stub Instances, a virtual clock, service stand-ins, and even the 80-level `task.defer` limit.
Extend it whenever a test needs more. Suites share their assertions through
`tests/support/TestSupport.luau`.

> [!TIP]
> Start every bug fix with a test that fails, then make it pass. Future you will be grateful.
