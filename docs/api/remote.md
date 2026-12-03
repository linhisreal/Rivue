[Docs](../README.md) › [API](../API.md) › **RivueRemote**

# RivueRemote

**Learn it:** [Guide 8: Sharing state and the server](../guide/08-state-and-server.md)

Talk between client and server without the RemoteEvent boilerplate. RivueRemote does requests,
events and replicated state, with payload checks and per-player limits built in. Put `RivueRemote`
next to `RivueUI` in ReplicatedStorage. Examples assume
`local Remote = require(game.ReplicatedStorage.RivueRemote)`.

> [!WARNING]
> `setupServer`, `handle`, `send`, `sendAll`, `use`, `trap`, `onSuspicious` and `state` only run on
> the server, and error on the client.

---

## Remote.setupServer()

_server_

Creates the remotes in `ReplicatedStorage.RemoteEvents`. Call it once, when the server starts.

```lua signature
function Remote.setupServer()
```

> [!NOTE]
> Clients wait up to 5 seconds for the remotes. If they never show up, the client warns that
> `setupServer()` wasn't called.

### Example

<!-- server -->
```lua
Remote.setupServer()
```

---

## Remote.handle()

_server_

Handles an action on the server. Whatever the handler returns becomes the reply.

```lua signature
function Remote.handle(action: string, handler: (player: Player, payload: unknown) -> unknown, options: HandleOptions?)
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `action` | `string` | | the action name, up to 100 characters; names starting with `__rivue` are reserved |
| `handler` | `(player, payload) -> unknown` | | runs for each call; returns the reply |
| `options.maxPerSecond` | `number` | `30` | calls per player per second; `0` for no limit |
| `options.check` | `(payload) -> boolean` | | anything but `true` refuses the call with `"invalid_payload"`; see [`schema()`](#remoteschema) |
| `options.allow` | `(player) -> boolean` | | runs before the payload is read; anything but `true` refuses with `"rejected"`, for admin and dev actions |
| `options.exclusive` | `boolean` | `false` | a player's second call while the first is running gets `"busy"`; for handlers that yield between reading and writing |

> [!WARNING]
> The client can send anything at all. Check every payload, and check that the player owns any
> Instance in it, since a payload can name any Instance the client can see.

> [!NOTE]
> Calling it again for the same action replaces the handler and its options. A handler error is
> logged at most once every 10 seconds per action, and the client only ever sees
> `"handler_error"`.

### Example

<!-- server -->
```lua
local PRICES = { sword = 100, shield = 75 }

Remote.handle("shop:buy", function(player, payload)
	local price = PRICES[payload.id]
	local coins = player:GetAttribute("Coins") or 0
	if not price or coins < price then
		return false
	end
	player:SetAttribute("Coins", coins - price)
	return true
end, {
	check = Remote.schema({ id = "string 1..32" }),
	exclusive = true,
})
```

---

## Remote.request()

_yields_

Sends an action, and yields until the reply comes back. In components,
[`useRequest()`](#remoteuserequest) is usually simpler.

```lua signature
function Remote.request(action: string, payload: unknown, timeout: number?): (unknown?, string?)
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `action` | `string` | | the action name |
| `payload` | `unknown` | | what to send; see [Payloads and errors](#payloads-and-errors) |
| `timeout` | `number?` | `10` | seconds to wait |

**Returns** `(data, nil)`, or `(nil, err)` with one of the [errors](#payloads-and-errors).

> [!WARNING]
> It yields, so call it from a spawned thread, never from a render function or a computed.

### Example

```lua
task.spawn(function()
	local bought, err = Remote.request("shop:buy", { id = "sword" })
	if err then
		warn("buy failed:", err)
	end
end)
```

---

## Remote.fire()

Sends an action without waiting for anything. The handler's return value is just dropped.

```lua signature
function Remote.fire(action: string, payload: unknown): string?
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `action` | `string` | | the action name |
| `payload` | `unknown` | | what to send |

**Returns** the reason if the payload couldn't be sent, which is also warned.

### Example

```lua
Remote.fire("settings:save", { music = 0.5, sfx = 1 })
```

---

## Remote.on()

Listens on the client for events sent with [`send()` and `sendAll()`](#remotesend-and-remotesendall).

```lua signature
function Remote.on(name: string, callback: (payload: any) -> ()): Connection
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | the event name |
| `callback` | `(payload) -> ()` | | runs for each event |

**Returns** a `Connection`. Called in a component's `setup()`, it disconnects on unmount.

### Example

```lua
local announcement = Rivue.ref("")

Remote.on("Announcement", function(text)
	announcement.value = text
end)
```

---

## Remote.send() and Remote.sendAll()

_server_

Sends an event from the server to one player, or to everyone.

```lua signature
function Remote.send(player: Player, name: string, payload: unknown, options: { unreliable: boolean? }?): string?
function Remote.sendAll(name: string, payload: unknown, options: { unreliable: boolean? }?): string?
function Remote.flush()
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `player` | `Player` | | `send` only: who gets it |
| `name` | `string` | | the event name |
| `payload` | `unknown` | | what to send |
| `options.unreliable` | `boolean` | `false` | send now on an `UnreliableRemoteEvent`; it can drop or arrive out of order |

**Returns** the reason if the payload couldn't be sent.

> [!NOTE]
> Sends wait for the end of the frame. Each player gets one batch, and everything sent with
> `sendAll` goes out once, in a single batch shared by everyone. Clients still see them in the
> order you called them. `Remote.flush()` sends right now. Roblox drops unreliable payloads over
> about 900 bytes.

### Example

<!-- server -->
```lua
game.Players.PlayerAdded:Connect(function(player)
	Remote.send(player, "welcome", "Hi!")
end)
Remote.sendAll("Announcement", "Double coins for 10 minutes!")
Remote.sendAll("round:time", 90, { unreliable = true })
```

---

## Remote.event()

An event from the server to clients that both sides declare in a shared module. Give it a schema
and its payloads are packed into a few bytes instead of being sent as a table. See
[packing](#packing) for what each type costs.

```lua signature
function Remote.event<T>(name: string, schema: any?): Event<T>

type Event<T> = {
	name: string,
	send: (player: Player, value: T) -> string?,
	sendAll: (value: T) -> string?,
	on: (callback: (value: T) -> ()) -> Connection,
}
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | the event name |
| `schema` | `any?` | | a [`Remote.schema()`](#remoteschema) spec; without one, payloads go as plain values |

**Returns** an `Event`. `send` and `sendAll` work like the functions of the same name and run on
the server. `on` runs on the client. Calling `Remote.event` again with the same name gives back
the same event, and a different schema for that name errors.

> [!NOTE]
> Every event and state name gets a small id for the life of the server, so use fixed names like
> `"combat:hit"`, not names built from a player or match id. Put that id in the payload instead.

> [!NOTE]
> A value that doesn't fit its schema isn't sent: `send` returns `"out_of_range"` or `"invalid"`
> and warns. If the server and a client disagree on a schema, that client drops the event and
> warns once.

### Example

```lua
local Hit = Remote.event("combat:hit", {
	target = "integer 1..999",
	damage = "integer 0..500",
	at = "Vector3 -4096..4096 step 0.01",
	critical = "boolean",
})

Hit.on(function(hit)
	print(hit.target, hit.damage, hit.critical)
end)
```

---

## Remote.use()

_server_

Middleware that runs before every handler, after the rate limits and payload checks but before
`check`.

```lua signature
function Remote.use(middleware: (player: Player, action: string, payload: unknown) -> boolean?): () -> ()
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `middleware` | `(player, action, payload) -> boolean?` | | return `false` to refuse the call with `"rejected"` |

**Returns** a function that removes the middleware.

### Example

<!-- server -->
```lua
local loaded: { [Player]: boolean } = {}

Remote.use(function(player, _action, _payload)
	return loaded[player] == true
end)
```

---

## Remote.schema()

Builds a `check` function from a short spec. The spec is compiled once, so a bad spec errors
straight away rather than in the middle of a game.

```lua signature
function Remote.schema(spec: any): (payload: unknown) -> boolean
```

| Field | Type | Default | Description |
|---|---|---|---|
| `"string"`, `"number"`, `"integer"`, `"boolean"`, `"any"` | | | that type; `"any"` is anything but `nil` |
| `"number 0..1"`, `"string 1..32"` | | | a range, or a length for strings; either end can be left out |
| `"number -10..10 step 0.5"` | | | a number in that range, packed to the nearest step |
| `"AK47\|M4\|Pistol"` | | | one of these strings |
| `"Vector3"`, `"CFrame"`, ... | | | that datatype |
| `"Vector3 -100..100 step 0.01"` | | | each axis (a CFrame's position) in that range, packed to the step |
| `"Player"`, `"BasePart"`, ... | | | an Instance that `IsA` that class |
| `"BasePart in Workspace.Map"` | | | an Instance of that class inside that place; the path is a service, then children, looked up on every check |
| `Remote.inside(folder, "BasePart")` | | | the same for a folder you made at runtime; the class can be left out |
| `"string?"` | | | also allows `nil` |
| `{ field = spec }` | | | a table with exactly these fields |
| `{ spec }`, `{ spec, max = 50 }` | | | an array without holes, at most `max` long |
| a function | | | your own check |

### Example

<!-- server -->
```lua
local check = Remote.schema({
	id = "string 1..32",
	amount = "integer 1..99",
	gift = "Player?",
	tags = { "string ..16", max = 8 },
	target = "BasePart in Workspace",
})
```

### Packing

[`Remote.event()`](#remoteevent) and [`Remote.action()`](#remoteaction) pack payloads by their
schema, so they take a few bytes instead of a whole table:

| Spec | Bytes | Comes back |
|---|---|---|
| `"integer a..b"` | 1 to 4, by the size of the range | exactly |
| `"integer"`, `"number"`, `"number a..b"` | 8 | exactly |
| `"number a..b step s"` | 1 to 4, by how many steps fit | within half a step |
| `"boolean"` | 1 bit | exactly |
| `"string a..b"` | 1 (2 past 255 characters) plus the string | exactly |
| `"A\|B\|C"` | 1 | exactly |
| `"Vector3"` | 12 | exactly, since Roblox keeps Vector3 as 32-bit floats |
| `"Vector3 a..b step s"` | 1 to 4 per axis | within half a step |
| `"CFrame"` | 18 | position exactly, rotation within 0.004 degrees |
| `"CFrame a..b step s"` | 3 to 12 for the position, plus 6 | position within half a step |
| Instances | none in the buffer | the Instance, or `nil` if it didn't reach this client |
| other datatypes, `"any"`, functions | sent as plain values next to the packed bytes | as sent |

Booleans, optional fields and CFrames share a few flag bits, rounded up to whole bytes. Every
3 bits left over give one CFrame a finer rotation, within 0.002 degrees instead of 0.004, at no
extra size. `{ cf = "CFrame", hit = "boolean" }` uses 3 of its 8 bits, so `cf` gets the finer one.

> [!WARNING]
> A stepped value is rounded, so send absolute values, never small amounts to add up. A position
> that moves `+0.004` studs a frame rounds to `0` every time and never moves on the client. Send
> where it is instead. Amounts the server counts exactly, like coins or damage, should be
> integers. CFrames come back orthonormalized.

> [!NOTE]
> A value outside its range is refused rather than squeezed in, so `"integer 0..1000"` given
> `1500` doesn't send at all. A required Instance that didn't replicate to a client (with
> StreamingEnabled, say) drops that one event on that client.

---

## Remote.onSuspicious() and Remote.trap()

_server_

* `onSuspicious`: reports players who send things a normal client wouldn't.
* `trap`: registers an action your game never calls. Calling it reports `"trap"` and replies
  `"unknown_action"`, so the exploiter is none the wiser.

```lua signature
function Remote.onSuspicious(listener: (player: Player, reason: string, count: number) -> ()): () -> ()
function Remote.trap(action: string)
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `listener` | `(player, reason, count) -> ()` | | called at most once a second per player and reason; `count` is how many happened since the last call |
| `action` | `string` | | a name no real client sends; one that already has a handler errors |

**Returns** `onSuspicious` returns a function that removes the listener.

> [!NOTE]
> Lag can cause the odd `"rate_limited"`, so act on counts, not single reports. A trap, on the
> other hand, is never hit by accident.

### Example

<!-- server -->
```lua
Remote.trap("admin:giveCoins")

Remote.onSuspicious(function(player, reason, count)
	if reason == "trap" then
		player:Kick()
	end
end)
```

### Details

- Reasons: `"malformed"`, `"unknown_action"`, `"rate_limited"`, `"forbidden"`,
  `"invalid_payload"`, `"trap"`, `"batch_too_large"`, `"schema_mismatch"` and the payload errors.

---

## Remote.action()

A typed action both sides share. Put it in a ModuleScript in ReplicatedStorage, and you get
autocomplete on both ends.

```lua signature
function Remote.action<Req, Res>(name: string, options: { payload: any? }?): Action<Req, Res>

type Action<Req, Res> = {
	name: string,
	request: (payload: Req, timeout: number?) -> (Res?, string?),
	fire: (payload: Req) -> string?,
	handle: (handler: (player: Player, payload: Req) -> Res, options: HandleOptions?) -> (),
}
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | the action name |
| `options.payload` | `any?` | | a [`Remote.schema()`](#remoteschema) spec for the request payload |

**Returns** an `Action` whose `request`, `fire` and `handle` work like the functions of the same
name, typed by `Req` and `Res`. With `options.payload`, the client packs the payload by that
schema, and the server checks it before the handler, on top of any `check` you give `handle`.

> [!NOTE]
> Client-to-server traffic always goes through actions, so it always gets the rate limits,
> `allow`, middleware and checks. If the two sides disagree on the schema, the request fails with
> `"schema_mismatch"`.

### Example

```lua
local Actions = {
	buy = Remote.action("shop:buy", {
		payload = { id = "string 1..32", amount = "integer 1..99" },
	}) :: Remote.Action<{ id: string, amount: number }, boolean>,
}

task.spawn(function()
	local bought, err = Actions.buy.request({ id = "sword", amount = 1 })
end)
```

---

## Remote.state()

_server_

A server value that clients can read, either shared or set per player. Players who join late still
get the current value.

```lua signature
function Remote.state<T>(name: string, initial: T, options: { private: { string }? }?): State<T>

type State<T> = {
	set: (value: T) -> string?,
	setFor: (player: Player, value: T?) -> string?,
	get: (player: Player?) -> T,
	destroy: () -> (),
}
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | unique while the state exists; a second live state with the same name errors |
| `initial` | `T` | | the starting value; checked like a payload |
| `options.private` | `{ string }?` | | top-level keys that stay on the server |

**Returns** a `State<T>`. `set` changes the shared value; `setFor(player, value)` overrides it for
one player, and `nil` removes the override. Both return the reason if the value can't be sent,
and warn. `get` on the server returns the whole value, private keys included. `destroy` removes
the state from every client and frees its name, which suits per-match states.

> [!NOTE]
> For a table, clients only get the keys that changed since the last value they saw. A change
> clients can't see, like one to a private key, sends nothing at all. `set` copies what it sends,
> so changing your table afterwards doesn't leak to clients until you `set` it again.

### Example

<!-- server -->
```lua
local round = Remote.state("round", { phase = "lobby" })
local coins = Remote.state("coins", 0)
local profile = Remote.state("profile", { level = 1, saveToken = "" }, { private = { "saveToken" } })

round.set({ phase = "playing" })
game.Players.PlayerAdded:Connect(function(player)
	coins.setFor(player, 100)
end)
```

---

## Remote.useState(), getState() and onState()

_getState yields · useState needs RivueUI_

Reads a [`Remote.state()`](#remotestate) on the client.

```lua signature
function Remote.useState<T>(name: string, default: T?): { value: T }
function Remote.getState(name: string): any
function Remote.onState(name: string, callback: (value: any) -> ()): Connection
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | the state's name |
| `default` | `T?` | | `useState`: the value until the real one loads |
| `callback` | `(value) -> ()` | | `onState`: runs on each change |

**Returns** `useState` returns a read-only ref. Without a default, every caller gets the same ref
for that state, so a screen full of components reading one state shares one value. `getState`
returns the current value. `onState` returns a `Connection`, which disconnects on unmount when made
in `setup()`. When a state is destroyed they all see `nil`, and a new state with the same name
picks up where it left off.

> [!WARNING]
> `getState` yields the first time, while values load. `useState` needs RivueUI, and errors
> without it.

> [!NOTE]
> When the state is a table with string keys, the ref keeps the same table and only the keys that
> changed get new values. A `render` or `computed` that reads `ref.value.coins` re-runs only when
> `coins` changes. `watch(ref, fn)` doesn't fire on key changes: use `onState`, or
> `watch(ref, fn, { deep = true })`, to hear every change. With `deep`, the new and old values are
> the same table.
>
> `ref.value` is a read-only view, so `next()`, `rawget()` and JSON encoding don't see its keys,
> and sending it through a remote sends `{}`. Use `getState()` or `onState()` for a plain table you
> can copy or send.

### Example

```lua
local CoinsLabel = Rivue.defineComponent({
	name = "CoinsLabel",
	setup = function()
		return { coins = Remote.useState("coins", 0) }
	end,
	render = function(ctx)
		return h("TextLabel", { Text = `{ctx.coins} coins` })
	end,
})
```

---

## Remote.useRequest()

_needs RivueUI_

[`useAsync()`](component.md#useasync) wrapped around [`Remote.request()`](#remoterequest). It sends
the request and keeps the reply, the loading state and the error in refs. Request errors land in
`error`.

```lua signature
function Remote.useRequest(name: string, options: RequestOptions?): AsyncState
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | the action name |
| `options.payload` | `unknown` | | what to send |
| `options.immediate` | `boolean` | `true` | send straight away |
| `options.timeout` | `number` | `10` | seconds to wait |
| `options.initial` | `unknown` | | `data` until the first reply |
| `options.suspense` | `boolean` | `true` | hold a surrounding `Suspense` until the first reply |

**Returns** the same `AsyncState` as `useAsync()`: `data`, `loading` and `error` refs, `run(payload)`
to send again with a new payload, and `refresh()` to repeat the last one. A late reply to an older
request is dropped.

> [!WARNING]
> It needs RivueUI, and errors without it.

### Example

```lua
local Inventory = Rivue.defineComponent({
	name = "Inventory",
	setup = function()
		local items = Remote.useRequest("inventory:list", { initial = {} })
		return { items = items.data, loading = items.loading }
	end,
	render = function(ctx)
		return h("TextLabel", { Text = if ctx.loading then "Loading..." else `{#ctx.items} items` })
	end,
})
```

---

## Remote.configure()

Changes the limits. Call it from a module both sides require, so they agree.

```lua signature
function Remote.configure(config: RemoteConfig)
```

| Parameter | Type | Default | Description |
|---|---|---|---|
| `config.maxPayloadSize` | `number` | `20000` | bytes in one payload |
| `config.maxPayloadDepth` | `number` | `10` | table nesting |
| `config.maxRequestsPerSecond` | `number` | `60` | requests per player per second, all actions |
| `config.maxBytesPerSecond` | `number` | `50000` | payload bytes per player per second, all actions |
| `config.maxConcurrentRequests` | `number` | `10` | a player's handlers running at once; more get `"busy"` |
| `config.maxBatchSize` | `number` | `64` | requests in one batch from a client; a bigger batch is dropped whole |

> [!NOTE]
> `0` turns off `maxRequestsPerSecond`, `maxBytesPerSecond`, `maxConcurrentRequests` and `maxBatchSize`. An unknown
> setting, or a value below 0, errors. Clients send their requests together at most 60 times a
> second and split them to stay under `maxBatchSize` and `maxPayloadSize`, so normal play never
> hits these limits.

### Example

```lua
Remote.configure({ maxPayloadSize = 4000, maxRequestsPerSecond = 40 })
```

---

## Remote.stats()

Counts per action on the server. They keep adding up until `resetStats()`.

```lua signature
function Remote.stats(): { [string]: ActionStats }
function Remote.resetStats()

type ActionStats = { calls: number, failed: number, rejected: number, totalTime: number, maxTime: number }
```

**Returns** a table of action name to its counts. `failed` counts handler and middleware errors;
`rejected` counts calls refused before the handler. Times are in seconds and include yields.

### Example

<!-- server -->
```lua
for action, s in Remote.stats() do
	print(action, s.calls, s.failed, s.rejected, s.maxTime)
end
Remote.resetStats()
```

---

## Payloads and errors

Payloads can hold strings, finite numbers, booleans, tables, Instances, and datatypes like Vector3
and CFrame (finite ones too). Functions and threads are refused before they're ever sent.

> [!NOTE]
> Refused requests get at most 30 replies a second per player, and the rest get none. Refused
> payloads still count toward the byte budget.

Here are the errors `request()` can return:

| Field | Type | Default | Description |
|---|---|---|---|
| `"timeout"` | | | no reply in time |
| `"unknown_action"` | | | no handler for that action |
| `"rate_limited"` | | | over `maxPerSecond` or a per-player budget |
| `"rejected"` | | | refused by `allow` or `use()` |
| `"invalid_payload"` | | | refused by `check` |
| `"busy"` | | | an `exclusive` call is still running, or `maxConcurrentRequests` was reached |
| `"handler_error"` | | | the handler errored |
| `"invalid_action_name"` | | | empty, not a string, or over 100 characters |
| `"payload_bad_number"` | | | NaN or infinity, including inside a datatype |
| `"payload_unsafe_type"` | | | something RemoteEvents can't send |
| `"payload_too_large"`, `"payload_too_deep"` | | | over the size or nesting limit |
| `"out_of_range"`, `"invalid"` | | | a typed payload doesn't fit its schema, so it wasn't sent |
| `"schema_mismatch"` | | | the client and server have different schemas for that action |

---

[← Roblox composables](roblox.md) · [API reference](../API.md) · [RivueRouter →](router.md)
