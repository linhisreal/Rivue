--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local context = require("./context")
local validate = require("./validate")
local wire = require("./wire")
local server = require("./server")

local requireRivue = context.requireRivue
local devtools = context.devtools
local describe = context.describe
local STATE_SYNC = context.STATE_SYNC
local validatePayload = validate.validatePayload
local subscribe = wire.subscribe
local register = server.register
local handlers = server.handlers

type Connection = wire.Connection

const KIND_FULL = 5
const KIND_DELTA = 6
const KIND_REMOVED = 7
const RESYNC_RETRY = 1

local state = {}

export type StateOptions = {
	private: { string }?,
}

export type State<T> = {
	set: (value: T) -> string?,
	setFor: (player: Player, value: T?) -> string?,
	get: (player: Player?) -> T,
	destroy: () -> (),
}

type Sent = { value: any, version: number }

type ServerState = {
	value: any,
	perPlayer: { [Player]: any },
	version: number,
	privateKeys: { [string]: true }?,
	shared: Sent,
	sentTo: { [Player]: Sent },
	sizes: { [string]: number }?,
	destroyed: boolean,
}

local serverStates: { [string]: ServerState } = {}

local function effectiveValue(entry: ServerState, player: Player): any
	local own = entry.perPlayer[player]
	return if own ~= nil then own else entry.value
end

local function copyDeep(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in value do
		copy[key] = copyDeep(item)
	end
	return copy
end

local function deepEqual(a: any, b: any): boolean
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, item in a do
		if not deepEqual(item, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

--- what clients may see: a copy taken at write time, so later changes to the caller's table don't leak
local function publicView(entry: ServerState, value: any): any
	local privateKeys = entry.privateKeys
	if not privateKeys or type(value) ~= "table" then
		return copyDeep(value)
	end
	local view = {}
	for key, item in value do
		if not privateKeys[key] then
			view[key] = copyDeep(item)
		end
	end
	return view
end

--- top-level keys that changed or disappeared, or nil when nothing did; remotes drop sparse number
--- keys, so a change to anything but a string key is sent as the full value instead
local function diff(old: { [any]: any }, new: { [any]: any }): any
	local changed, removed = {}, {}
	local any = false
	for key, item in new do
		if type(key) ~= "string" and not deepEqual(old[key], item) then
			return nil
		end
		if not deepEqual(old[key], item) then
			changed[key] = item
			any = true
		end
	end
	for key in old do
		if new[key] == nil then
			if type(key) ~= "string" then
				return nil
			end
			table.insert(removed, key)
			any = true
		end
	end
	if not any then
		return nil
	end
	return { changed = changed, removed = if #removed > 0 then removed else false }
end

local function isStringKeyed(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	for key in value do
		if type(key) ~= "string" then
			return false
		end
	end
	return true
end

--- what each top-level key adds to the payload size, so a later set only measures the keys it changes
local function sizesOf(view: any): { [string]: number }?
	if not isStringKeyed(view) then
		return nil
	end
	local sizes = {}
	for key, item in view do
		local _, _, size = validatePayload(item, 1)
		sizes[key] = size + #key + 2
	end
	return sizes
end

--- sends only what the audience hasn't seen, and nothing at all when its public view didn't change
local function publish(entry: ServerState, name: string, player: Player?, value: any)
	local view = publicView(entry, value)
	if player == nil and next(entry.sentTo) ~= nil then
		local unchanged = deepEqual(entry.shared.value, view)
		for _, sent in entry.sentTo do
			unchanged = unchanged and deepEqual(sent.value, view)
		end
		if unchanged then
			return
		end
		entry.version += 1
		table.clear(entry.sentTo)
		entry.shared = { value = view, version = entry.version }
		entry.sizes = sizesOf(view)
		wire.queueState(nil, KIND_FULL, name, entry.version, 0, view)
		return
	end
	local previous = if player then entry.sentTo[player] or entry.shared else entry.shared
	if deepEqual(previous.value, view) then
		return
	end
	entry.version += 1
	local sent = { value = view, version = entry.version }
	if player then
		entry.sentTo[player] = sent
	else
		entry.shared = sent
		entry.sizes = sizesOf(view)
	end
	local delta = if type(previous.value) == "table" and type(view) == "table" then diff(previous.value, view) else nil
	if delta then
		wire.queueState(player, KIND_DELTA, name, entry.version, previous.version, delta)
	else
		wire.queueState(player, KIND_FULL, name, entry.version, 0, view)
	end
end

--- one pass over a keyed value: unchanged keys keep their copy and size, changed keys alone are copied and
--- sent, to everyone or only to `followers`; private keys are checked each time but never copied or sent,
--- and nothing is sent or kept when a key is refused
local function publishKeys(
	entry: ServerState,
	name: string,
	value: { [string]: any },
	followers: { Player }?
): (string?, boolean)
	local view = entry.shared.value
	local sizes = entry.sizes :: { [string]: number }
	local privateKeys = entry.privateKeys
	local maxSize = context.settings.maxPayloadSize
	local changed: { [string]: any } = {}
	local changedSizes: { [string]: number } = {}
	local anyChange = false
	local total = 2
	for key, item in value do
		if privateKeys and privateKeys[key] then
			local ok, err, size = validatePayload(item, 1)
			if not ok then
				return err, false
			end
			total += size + #key + 2
			if total > maxSize then
				return "payload_too_large", false
			end
			continue
		end
		local old = view[key]
		if old ~= nil and deepEqual(item, old) then
			total += sizes[key]
		else
			local ok, err, size = validatePayload(item, 1)
			if not ok then
				return err, false
			end
			changed[key] = copyDeep(item)
			changedSizes[key] = size + #key + 2
			total += changedSizes[key]
			anyChange = true
		end
		if total > maxSize then
			return "payload_too_large", false
		end
	end
	local removed: { string } = {}
	for key in view do
		if value[key] == nil then
			table.insert(removed, key)
		end
	end
	if not anyChange and #removed == 0 then
		return nil, false
	end
	local nextView = table.clone(view)
	for key, item in changed do
		nextView[key] = item
		sizes[key] = changedSizes[key]
	end
	for _, key in removed do
		nextView[key] = nil
		sizes[key] = nil
	end
	local base = entry.shared.version
	entry.version += 1
	entry.shared = { value = nextView, version = entry.version }
	local delta = { changed = changed, removed = if #removed > 0 then removed else false }
	if followers then
		for _, player in followers do
			wire.queueState(player, KIND_DELTA, name, entry.version, base, delta)
		end
	else
		wire.queueState(nil, KIND_DELTA, name, entry.version, base, delta)
	end
	return nil, true
end

--- a player sent their own value moves back onto the shared one with a delta from what they have
local function rejoinShared(entry: ServerState, name: string, player: Player)
	local sent = entry.sentTo[player]
	entry.sentTo[player] = nil
	local view = entry.shared.value
	local delta = diff(sent.value, view) or { changed = {}, removed = false }
	wire.queueState(player, KIND_DELTA, name, entry.shared.version, sent.version, delta)
end

--- keyed values go through the one-pass path; players with an override are left alone, and anyone
--- holding their own copy rejoins the shared value once it moves past them
local function setKeyed(entry: ServerState, name: string, value: { [string]: any }): string?
	if next(entry.perPlayer) == nil and next(entry.sentTo) == nil then
		return (publishKeys(entry, name, value))
	end
	local followers: { Player } = {}
	local rejoining: { Player } = {}
	for _, player in Players:GetPlayers() do
		if entry.perPlayer[player] == nil then
			table.insert(if entry.sentTo[player] then rejoining else followers, player)
		end
	end
	local err, moved = publishKeys(entry, name, value, followers)
	if err then
		return err
	end
	for _, player in rejoining do
		if moved and isStringKeyed(entry.sentTo[player].value) then
			rejoinShared(entry, name, player)
		else
			publish(entry, name, player, value)
		end
	end
	return nil
end

local syncRegistered = false

--- a player who sees the shared value keeps following the shared deltas; anyone else is recorded
--- with what they were sent, so their next delta starts from it
local function registerSync()
	if syncRegistered or handlers[STATE_SYNC] then
		return
	end
	syncRegistered = true
	register(STATE_SYNC, function(player)
		local snapshot = {}
		for stateName, entry in serverStates do
			local view = publicView(entry, effectiveValue(entry, player))
			if
				entry.perPlayer[player] == nil
				and entry.sentTo[player] == nil
				and deepEqual(view, entry.shared.value)
			then
				snapshot[stateName] = { value = view, version = entry.shared.version }
			else
				entry.sentTo[player] = { value = view, version = entry.version }
				snapshot[stateName] = { value = view, version = entry.version }
			end
		end
		return snapshot
	end, { maxPerSecond = 2 })
	Players.PlayerRemoving:Connect(function(player)
		for _, entry in serverStates do
			entry.perPlayer[player] = nil
			entry.sentTo[player] = nil
		end
	end)
end

local function create<T>(name: string, initial: T, options: StateOptions?): State<T>
	assert(RunService:IsServer(), "[RivueRemote] Remote.state() runs on the server")
	assert(serverStates[name] == nil, `[RivueRemote] There's already a state named '{name}'`)
	local valid, validErr = validatePayload(initial)
	assert(valid, `[RivueRemote] Remote.state('{name}'): {validErr}`)
	local privateKeys: { [string]: true }? = nil
	if options and options.private then
		local keys: { [string]: true } = {}
		for _, key in options.private do
			keys[key] = true
		end
		privateKeys = keys
	end
	local entry: ServerState = {
		value = initial,
		perPlayer = {},
		version = 0,
		privateKeys = privateKeys,
		shared = { value = nil, version = 0 },
		sentTo = {},
		destroyed = false,
	}
	serverStates[name] = entry
	registerSync()
	publish(entry, name, nil, initial)

	local function check(value: unknown): string?
		assert(not entry.destroyed, `[RivueRemote] state '{name}' was destroyed`)
		local ok, err = validatePayload(value)
		if not ok then
			warn(`[RivueRemote] state '{name}' wasn't set: {err}`)
		end
		return err
	end

	return table.freeze({
		set = function(value: T): string?
			if isStringKeyed(value) and entry.sizes then
				assert(not entry.destroyed, `[RivueRemote] state '{name}' was destroyed`)
				local err = setKeyed(entry, name, value :: any)
				if err then
					warn(`[RivueRemote] state '{name}' wasn't set: {err}`)
					return err
				end
				entry.value = value
				return nil
			end
			local err = check(value)
			if err then
				return err
			end
			entry.value = value
			if next(entry.perPlayer) == nil then
				publish(entry, name, nil, value)
				return nil
			end
			for _, player in Players:GetPlayers() do
				if entry.perPlayer[player] == nil then
					publish(entry, name, player, value)
				end
			end
			return nil
		end,
		setFor = function(player: Player, value: T?): string?
			local err = check(value)
			if err then
				return err
			end
			if not table.find(Players:GetPlayers(), player) then
				return nil
			end
			entry.perPlayer[player] = value
			publish(entry, name, player, effectiveValue(entry, player))
			return nil
		end,
		get = function(player: Player?): T
			return if player then effectiveValue(entry, player) else entry.value
		end,
		destroy = function()
			if entry.destroyed then
				return
			end
			entry.destroyed = true
			serverStates[name] = nil
			wire.queueState(nil, KIND_REMOVED, name, 0, 0, nil)
		end,
	}) :: any
end

type Cell = { value: any, version: number }

local cells: { [string]: Cell } = {}
local refs: { [string]: any } = setmetatable({}, { __mode = "v" }) :: any
local readonlyRefs: { [string]: any } = setmetatable({}, { __mode = "v" }) :: any
local stateListeners: { [string]: { (value: any) -> () } } = {}
local stateSynced = false
local stateLoading: { thread }? = nil
local resyncing: { [string]: true } = {}
local resyncRunning = false
local handlerSet = false

type Mirror = { writable: { [string]: any }, view: any }
type Delta = { changed: { [string]: any }?, removed: { string }? }

local mirrors: { [any]: Mirror } = setmetatable({}, { __mode = "k" }) :: any

--- writes only keys whose value differs, so UI reading the other keys doesn't re-run
local function patchMirror(writable: { [string]: any }, value: { [string]: any }, delta: Delta?)
	if delta then
		local changed, removed = delta.changed, delta.removed
		if changed then
			for key, item in changed do
				writable[key] = item
			end
		end
		if removed then
			for _, key in removed do
				writable[key] = nil
			end
		end
		return
	end
	local raw = requireRivue("useState").toRaw(writable)
	for key, item in value do
		local old = raw[key]
		if old ~= item and not (type(old) == "table" and type(item) == "table" and deepEqual(old, item)) then
			writable[key] = item
		end
	end
	for key in raw do
		if value[key] == nil then
			writable[key] = nil
		end
	end
end

--- a keyed table keeps one read-only mirror per ref, updated key by key; anything else replaces the value
local function updateRef(ref: any, value: any, delta: Delta?)
	local mirror = mirrors[ref]
	if not isStringKeyed(value) then
		mirrors[ref] = nil
		ref.value = value
		return
	end
	if mirror then
		patchMirror(mirror.writable, value, delta)
		return
	end
	local Rivue = requireRivue("useState")
	local writable = Rivue.shallowReactive(table.clone(value))
	local view = Rivue.shallowReadonly(writable)
	mirrors[ref] = { writable = writable, view = view }
	ref.value = view
end

local function notify(name: string, value: any, version: number, delta: Delta?)
	local ref = refs[name]
	if ref then
		updateRef(ref, value, delta)
	end
	local tools = devtools()
	if tools then
		tools.event("state", name, `v{version} = {describe(value)}`)
	end
	local list = stateListeners[name]
	if list then
		for _, fn in table.clone(list) do
			task.spawn(fn, value)
		end
	end
end

local function setCell(name: string, value: any, version: number, delta: Delta?)
	cells[name] = { value = value, version = version }
	notify(name, value, version, delta)
end

local function applySnapshot(snapshot: unknown)
	if type(snapshot) ~= "table" then
		return
	end
	for name, item in snapshot :: { [unknown]: any } do
		local current = if type(name) == "string" then cells[name] else nil
		if type(name) == "string" and type(item) == "table" and type(item.version) == "number" then
			if not current or current.version < item.version or not deepEqual(current.value, item.value) then
				setCell(name, item.value, item.version)
			end
		end
	end
end

--- one reload at a time; a refused one is tried again a moment later
local function resync()
	if resyncRunning then
		return
	end
	resyncRunning = true
	local snapshot = wire.request(STATE_SYNC, nil)
	resyncRunning = false
	if type(snapshot) == "table" then
		table.clear(resyncing)
		applySnapshot(snapshot)
	else
		task.delay(RESYNC_RETRY, resync)
	end
end

--- a delta only applies on top of the exact version it was made from; anything else reloads the state
local function applyDelta(name: string, version: number, base: number, delta: any)
	if resyncing[name] then
		return
	end
	local current = cells[name]
	if current and current.version >= version then
		return
	end
	if not current or current.version ~= base or type(current.value) ~= "table" or type(delta) ~= "table" then
		resyncing[name] = true
		task.spawn(resync)
		return
	end
	local value = table.clone(current.value)
	local changed = if type(delta.changed) == "table" then delta.changed else nil
	local removed = if type(delta.removed) == "table" then delta.removed else nil
	if changed then
		for key, item in changed do
			value[key] = item
		end
	end
	if removed then
		for _, key in removed do
			value[key] = nil
		end
	end
	setCell(name, value, version, { changed = changed, removed = removed })
end

local function onEntry(kind: number, name: string, version: number, base: number, value: unknown)
	if kind == KIND_FULL then
		local current = cells[name]
		if not current or current.version < version then
			resyncing[name] = nil
			setCell(name, value, version)
		end
	elseif kind == KIND_DELTA then
		applyDelta(name, version, base, value)
	elseif kind == KIND_REMOVED then
		cells[name] = nil
		resyncing[name] = nil
		notify(name, nil, 0)
	end
end

local function listenForEntries()
	if not handlerSet then
		handlerSet = true
		wire.onStateEntry(onEntry)
	end
end

local function syncStates()
	if stateSynced then
		return
	end
	if stateLoading then
		table.insert(stateLoading, coroutine.running())
		coroutine.yield()
		return
	end
	local waiting: { thread } = {}
	stateLoading = waiting
	listenForEntries()
	local snapshot, err = wire.request(STATE_SYNC, nil)
	if type(snapshot) == "table" then
		stateSynced = true
		applySnapshot(snapshot)
	else
		warn(`[RivueRemote] Couldn't load state from the server: {err}`)
	end
	stateLoading = nil
	for _, thread in waiting do
		task.spawn(thread)
	end
end

local function getState(name: string): any
	syncStates()
	local entry = cells[name]
	return if entry then entry.value else nil
end

local function onState(name: string, fn: (value: any) -> ()): Connection
	local connection = subscribe(stateListeners, name, fn)
	task.spawn(syncStates)
	return connection
end

--- without a default every caller shares one read-only ref; with one, each gets its own computed
local function useState<T>(name: string, default: T?): { value: T }
	local Rivue = requireRivue("useState")
	task.spawn(syncStates)
	local ref = refs[name]
	if not ref then
		local cell = cells[name]
		ref = Rivue.shallowRef(nil)
		refs[name] = ref
		if cell then
			updateRef(ref, cell.value)
		end
	end
	if default == nil then
		local shared = readonlyRefs[name]
		if not shared then
			shared = Rivue.shallowReadonly(ref)
			readonlyRefs[name] = shared
		end
		return shared
	end
	return Rivue.computed(function()
		local value = ref.value
		return if value == nil then default else value
	end)
end

state.create = create
state.getState = getState
state.onState = onState
state.useState = useState

return state
