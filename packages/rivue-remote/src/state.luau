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
local STATE_EVENT = context.STATE_EVENT
local validatePayload = validate.validatePayload
local enqueue = wire.enqueue
local subscribe = wire.subscribe
local register = server.register
local handlers = server.handlers

type Connection = wire.Connection

local state = {}

export type State<T> = {
	set: (value: T) -> string?,
	setFor: (player: Player, value: T?) -> string?,
	get: (player: Player?) -> T,
}

type ServerState = { value: any, perPlayer: { [Player]: any }, version: number }

local serverStates: { [string]: ServerState } = {}

local function effectiveValue(state: ServerState, player: Player): any
	local own = state.perPlayer[player]
	return if own ~= nil then own else state.value
end

local function create<T>(name: string, initial: T): State<T>
	assert(RunService:IsServer(), "[RivueRemote] Remote.state() runs on the server")
	assert(serverStates[name] == nil, `[RivueRemote] There's already a state named '{name}'`)
	local valid, validErr = validatePayload(initial)
	assert(valid, `[RivueRemote] Remote.state('{name}'): {validErr}`)
	local state: ServerState = { value = initial, perPlayer = {}, version = 0 }
	serverStates[name] = state

	if not handlers[STATE_SYNC] then
		register(STATE_SYNC, function(player)
			local snapshot = {}
			for stateName, entry in serverStates do
				snapshot[stateName] = { value = effectiveValue(entry, player), version = entry.version }
			end
			return snapshot
		end, { maxPerSecond = 2 })
		Players.PlayerRemoving:Connect(function(player)
			for _, entry in serverStates do
				entry.perPlayer[player] = nil
			end
		end)
	end

	local function publish(player: Player)
		enqueue(player, STATE_EVENT, { name = name, value = effectiveValue(state, player), version = state.version })
	end

	for _, player in Players:GetPlayers() do
		publish(player)
	end

	local function check(value: unknown): string?
		local ok, err = validatePayload(value)
		if not ok then
			warn(`[RivueRemote] state '{name}' wasn't set: {err}`)
		end
		return err
	end

	return table.freeze({
		set = function(value: T): string?
			local err = check(value)
			if err then
				return err
			end
			state.value = value
			state.version += 1
			for _, player in Players:GetPlayers() do
				if state.perPlayer[player] == nil then
					publish(player)
				end
			end
			return nil
		end,
		setFor = function(player: Player, value: T?): string?
			local err = check(value)
			if err then
				return err
			end
			state.perPlayer[player] = value
			state.version += 1
			publish(player)
			return nil
		end,
		get = function(player: Player?): T
			return if player then effectiveValue(state, player) else state.value
		end,
	}) :: any
end

local clientStates: { [string]: { value: any, version: number } } = {}
local stateListeners: { [string]: { (value: any) -> () } } = {}
local stateSynced = false
local stateLoading: { thread }? = nil
local stateListening = false

local function applyState(name: unknown, value: unknown, version: unknown)
	if type(name) ~= "string" or type(version) ~= "number" then
		return
	end
	local current = clientStates[name]
	if current and current.version >= version then
		return
	end
	clientStates[name] = { value = value, version = version }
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
	if not stateListening then
		stateListening = true
		wire.on(STATE_EVENT, function(entry: any)
			if type(entry) == "table" then
				applyState(entry.name, entry.value, entry.version)
			end
		end)
	end
	local snapshot, err = wire.request(STATE_SYNC, nil)
	if type(snapshot) == "table" then
		stateSynced = true
		for name, entry in snapshot :: { [unknown]: any } do
			if type(entry) == "table" then
				applyState(name, entry.value, entry.version)
			end
		end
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
	local entry = clientStates[name]
	return if entry then entry.value else nil
end

local function onState(name: string, fn: (value: any) -> ()): Connection
	local connection = subscribe(stateListeners, name, fn)
	task.spawn(syncStates)
	return connection
end

local function useState<T>(name: string, default: T?): { value: T }
	local Rivue = requireRivue("useState")
	local entry = clientStates[name]
	local current = if entry then entry.value else nil
	local source = Rivue.shallowRef(if current == nil then default else current)
	onState(name, function(value)
		source.value = if value == nil then default else value
	end)
	return Rivue.computed(function()
		return source.value
	end)
end

state.create = create
state.getState = getState
state.onState = onState
state.useState = useState

return state
