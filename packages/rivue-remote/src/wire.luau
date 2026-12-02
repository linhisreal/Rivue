--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local context = require("./context")
local validate = require("./validate")

local devtools = context.devtools
local stopWithScope = context.stopWithScope
local STATE_EVENT = context.STATE_EVENT
local validatePayload = validate.validatePayload
local checkOutgoing = validate.checkOutgoing
local sizeOf = validate.sizeOf

export type RemoteRequest = {
	action: string,
	payload: unknown,
	id: number?,
}

--- `data` comes straight from the network, so check its type before you use it
export type RemoteResponse = {
	id: number,
	ok: boolean,
	data: unknown?,
	error: string?,
}

local wire = {}

const CLIENT_WAIT_TIMEOUT = 5

local function findOrCreate(parent: Instance, className: string, name: string): Instance
	local existing = parent:FindFirstChild(name)
	if existing then
		return existing
	end

	if RunService:IsClient() then
		local replicated = parent:WaitForChild(name, CLIENT_WAIT_TIMEOUT)
		if replicated then
			return replicated
		end
		warn(`[RivueRemote] {name} not found in {parent:GetFullName()}, call Remote.setupServer() on the server`)
	end

	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

local function getFolder(): Folder
	return findOrCreate(ReplicatedStorage, "Folder", "RemoteEvents") :: Folder
end

local function getRequestEvent(): RemoteEvent
	return findOrCreate(getFolder(), "RemoteEvent", "Request") :: RemoteEvent
end

local function getResponseEvent(): RemoteEvent
	return findOrCreate(getFolder(), "RemoteEvent", "Response") :: RemoteEvent
end

local pendingRequests: { [number]: (resp: RemoteResponse) -> () } = {}
local nextRequestId = 0
local responseConn: RBXScriptConnection? = nil

local function listenForResponses()
	if responseConn then
		return
	end
	responseConn = getResponseEvent().OnClientEvent:Connect(function(resp: unknown)
		if type(resp) ~= "table" then
			return
		end
		local id = (resp :: RemoteResponse).id
		local settle = if type(id) == "number" then pendingRequests[id] else nil
		if settle then
			settle(resp :: RemoteResponse)
		end
	end)
end

--- returns the response data unchecked, so refine it before use
local function request(actionName: string, payload: unknown, timeout: number?): (unknown?, string?)
	local outgoingErr = checkOutgoing(actionName, payload)
	if outgoingErr then
		return nil, outgoingErr
	end

	local timeoutValue = timeout or 10
	nextRequestId += 1
	local reqId = nextRequestId
	local reqEv = getRequestEvent()
	listenForResponses()
	local thread = coroutine.running()
	local done = false
	local waiting = false
	local result: RemoteResponse? = nil
	local timeoutThread: thread? = nil

	local function settle(resp: RemoteResponse?, fromTimeout: boolean)
		if done then
			return
		end
		done = true
		result = resp
		pendingRequests[reqId] = nil
		if timeoutThread and not fromTimeout then
			task.cancel(timeoutThread)
		end
		if waiting then
			task.spawn(thread)
		end
	end

	pendingRequests[reqId] = function(resp: RemoteResponse)
		settle(resp, false)
	end
	timeoutThread = task.delay(timeoutValue, settle, nil, true)

	local started = os.clock()
	reqEv:FireServer({ action = actionName, payload = payload, id = reqId })

	if not done then
		waiting = true
		coroutine.yield()
	end

	local tools = devtools()
	if tools then
		local outcome = if result == nil then "timeout" elseif result.ok then "ok" else result.error or "error"
		tools.event("request", actionName, `{outcome} · {sizeOf(payload)} B`, (os.clock() - started) * 1000)
	end

	if result == nil then
		return nil, "timeout"
	end

	if result and result.ok then
		return result.data, nil
	else
		return nil, if result then result.error else "unknown error"
	end
end

--- returns the reason when the payload can't be sent
local function fire(actionName: string, payload: unknown): string?
	local outgoingErr = checkOutgoing(actionName, payload)
	if outgoingErr then
		warn(`[RivueRemote] fire("{actionName}") wasn't sent: {outgoingErr}`)
		return outgoingErr
	end
	getRequestEvent():FireServer({ action = actionName, payload = payload })
	local tools = devtools()
	if tools then
		tools.event("send", actionName, `{sizeOf(payload)} B`)
	end
	return nil
end

local function getEventsEvent(): RemoteEvent
	return findOrCreate(getFolder(), "RemoteEvent", "Events") :: RemoteEvent
end

local function getUnreliableEvent(): UnreliableRemoteEvent
	return findOrCreate(getFolder(), "UnreliableRemoteEvent", "UnreliableEvents") :: UnreliableRemoteEvent
end

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

local function removeFrom<T>(list: { T }, item: T)
	local at = table.find(list, item)
	if at then
		table.remove(list, at)
	end
end

local function addWithRemover<T>(list: { T }, item: T): () -> ()
	table.insert(list, item)
	return function()
		removeFrom(list, item)
	end
end

local function subscribe<T>(registry: { [string]: { T } }, name: string, fn: T): Connection
	local list = registry[name]
	if not list then
		list = {}
		registry[name] = list
	end
	table.insert(list, fn)
	local connection: Connection
	connection = {
		Connected = true,
		Disconnect = function(_self: Connection)
			if connection.Connected then
				connection.Connected = false
				removeFrom(list, fn)
			end
		end,
	}
	stopWithScope(connection)
	return connection
end

local listeners: { [string]: { (payload: any) -> () } } = {}
local eventsConnected = false

local function dispatch(name: unknown, payload: unknown)
	if name ~= STATE_EVENT and type(name) == "string" then
		local tools = devtools()
		if tools then
			tools.event("event", name, `{sizeOf(payload)} B`)
		end
	end
	local list = if type(name) == "string" then listeners[name] else nil
	if list then
		for _, fn in table.clone(list) do
			task.spawn(fn, payload)
		end
	end
end

local function connectEvents()
	if eventsConnected then
		return
	end
	eventsConnected = true
	getEventsEvent().OnClientEvent:Connect(function(batch: unknown)
		if type(batch) ~= "table" then
			return
		end
		for _, entry in batch :: { { unknown } } do
			if type(entry) == "table" then
				dispatch(entry[1], entry[2])
			end
		end
	end)
	getUnreliableEvent().OnClientEvent:Connect(dispatch)
end

local function on(name: string, fn: (payload: any) -> ()): Connection
	connectEvents()
	return subscribe(listeners, name, fn)
end

export type SendOptions = {
	unreliable: boolean?,
}

local outbox: { [Player]: { { unknown } } } = {}
local flushConn: RBXScriptConnection? = nil

local function flush()
	if next(outbox) == nil then
		return
	end
	local pending = outbox
	outbox = {}
	local event = getEventsEvent()
	for player, batch in pending do
		pcall(event.FireClient, event, player, batch)
	end
end

local function enqueue(player: Player, name: string, payload: unknown)
	local batch = outbox[player]
	if not batch then
		batch = {}
		outbox[player] = batch
	end
	table.insert(batch, { name :: unknown, payload })
	if not flushConn then
		flushConn = RunService.Heartbeat:Connect(flush)
		Players.PlayerRemoving:Connect(function(leaving)
			outbox[leaving] = nil
		end)
	end
end

local function checkSend(fnName: string, name: unknown, payload: unknown): string?
	if not RunService:IsServer() then
		error(`[RivueRemote] {fnName}() runs on the server`, 3)
	end
	if type(name) ~= "string" or #name == 0 then
		error(`[RivueRemote] {fnName}() needs an event name`, 3)
	end
	local valid, validErr = validatePayload(payload)
	if not valid then
		warn(`[RivueRemote] {fnName}("{name}") wasn't sent: {validErr}`)
		return validErr
	end
	return nil
end

--- sent at the end of the frame along with the frame's other sends, and returns the reason when
--- the payload can't be sent
local function send(player: Player, name: string, payload: unknown, options: SendOptions?): string?
	local err = checkSend("send", name, payload)
	if err then
		return err
	end
	if options and options.unreliable then
		getUnreliableEvent():FireClient(player, name, payload)
	else
		enqueue(player, name, payload)
	end
	return nil
end

local function sendAll(name: string, payload: unknown, options: SendOptions?): string?
	local err = checkSend("sendAll", name, payload)
	if err then
		return err
	end
	if options and options.unreliable then
		getUnreliableEvent():FireAllClients(name, payload)
	else
		for _, player in Players:GetPlayers() do
			enqueue(player, name, payload)
		end
	end
	return nil
end

local function ignore() end
local listening = false

local function setupServer(): ()
	assert(RunService:IsServer(), "[RivueRemote] Remote.setupServer() runs on the server")
	getRequestEvent()
	if listening then
		return
	end
	listening = true
	-- fires to a remote with no server listener get queued, so exploiters could fill that queue up
	getResponseEvent().OnServerEvent:Connect(ignore)
	getEventsEvent().OnServerEvent:Connect(ignore)
	getUnreliableEvent().OnServerEvent:Connect(ignore)
end

local requestConn: RBXScriptConnection? = nil

--- answers each request with what the processor returns; only the first processor listens
local function listenRequests(processor: (player: Player, req: unknown) -> RemoteResponse?): RBXScriptConnection
	if requestConn then
		return requestConn
	end
	local resEv = getResponseEvent()
	local connection = getRequestEvent().OnServerEvent:Connect(function(player: Player, req: unknown)
		local response = processor(player, req)
		if response then
			resEv:FireClient(player, response)
		end
	end)
	requestConn = connection
	return connection
end

wire.getRequestEvent = getRequestEvent
wire.getResponseEvent = getResponseEvent
wire.getEventsEvent = getEventsEvent
wire.getUnreliableEvent = getUnreliableEvent
wire.setupServer = setupServer
wire.request = request
wire.fire = fire
wire.on = on
wire.send = send
wire.sendAll = sendAll
wire.flush = flush
wire.enqueue = enqueue
wire.subscribe = subscribe
wire.addWithRemover = addWithRemover
wire.listenRequests = listenRequests

return wire
