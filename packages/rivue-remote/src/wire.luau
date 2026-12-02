--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local context = require("./context")
local validate = require("./validate")
local codec = require("./codec")

local devtools = context.devtools
local stopWithScope = context.stopWithScope
local settings = context.settings
local STATE_EVENT = context.STATE_EVENT
local validatePayload = validate.validatePayload
local checkOutgoing = validate.checkOutgoing
local sizeOf = validate.sizeOf

type Writer = codec.Writer
type Reader = codec.Reader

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
const HEADER_SIZE = 3
const FLUSH_INTERVAL = 1 / 60
const KIND_EVENT = 2
const KIND_REQUEST = 3
const KIND_RESPONSE = 4
const KIND_MARKER = 8
const KIND_NAMED_EVENT = 9
const FLAG_BROADCAST = 1
const HOLD_TIMEOUT = 5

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

local function getEventsEvent(): RemoteEvent
	return findOrCreate(getFolder(), "RemoteEvent", "Events") :: RemoteEvent
end

local function getUnreliableEvent(): UnreliableRemoteEvent
	return findOrCreate(getFolder(), "UnreliableRemoteEvent", "UnreliableEvents") :: UnreliableRemoteEvent
end

--- a batch starts with room for its frame number and flags, filled in when it's sent
local function newBatch(): Writer
	local w = codec.writer()
	w:reserve(HEADER_SIZE)
	return w
end

--- side arrays are only sent when they hold something, since every argument costs bytes
local function fireBatch(w: Writer, fire: (...any) -> ())
	local buf = w:finish()
	if #w.instances > 0 then
		fire(buf, if #w.values > 0 then w.values else false, w.instances)
	elseif #w.values > 0 then
		fire(buf, w.values)
	else
		fire(buf)
	end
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

local clientBatch: Writer? = nil
local clientEntries = 0
local clientValueBytes = 0
local readyBatches: { Writer } = {}
local sinceClientFlush = math.huge
local tickConn: RBXScriptConnection? = nil
local flushServer: () -> ()

local function closeClientBatch()
	if clientBatch then
		table.insert(readyBatches, clientBatch)
		clientBatch = nil
	end
end

local function flushClient()
	closeClientBatch()
	if #readyBatches == 0 then
		return
	end
	local event = getRequestEvent()
	local batches = readyBatches
	readyBatches = {}
	for _, w in batches do
		fireBatch(w, function(...)
			event:FireServer(...)
		end)
	end
end

--- the client sends at most once per 1/60 s, since firing faster can stall the server's network
local function clientTick(dt: number)
	sinceClientFlush += dt
	if sinceClientFlush >= FLUSH_INTERVAL - 1e-9 and (clientBatch or #readyBatches > 0) then
		sinceClientFlush = 0
		flushClient()
	end
end

local function ensureTicking()
	if not tickConn then
		tickConn = RunService.Heartbeat:Connect(function(dt: number)
			clientTick(dt)
			flushServer()
		end)
	end
end

--- a batch is closed before it passes maxBatchSize entries or maxPayloadSize bytes
local function clientEntry(valueBytes: number): Writer
	local w = clientBatch
	if
		w
		and (clientEntries >= settings.maxBatchSize or w.len + clientValueBytes + valueBytes > settings.maxPayloadSize)
	then
		closeClientBatch()
		w = nil
	end
	if not w then
		w = newBatch()
		clientBatch = w
		clientEntries = 0
		clientValueBytes = 0
	end
	clientEntries += 1
	clientValueBytes += valueBytes
	ensureTicking()
	return w :: Writer
end

type IdEntry = { name: string, hash: number }

local knownActions: { [string]: { id: number, hash: number } } = {}
local knownNames: { [number]: IdEntry } = {}
local idsLoaded = false
local drain: () -> ()

--- "a12" = "shop:buy#0": the name is in the value because attribute names can't hold ":"
local function parseId(attribute: string, value: unknown): (number?, IdEntry?)
	local id = tonumber(string.sub(attribute, 2))
	if not id or type(value) ~= "string" then
		return nil, nil
	end
	local name, hash = string.match(value :: string, "^(.*)#(%d+)$")
	if not name then
		return nil, nil
	end
	return id, { name = name, hash = tonumber(hash) :: number }
end

local function learnId(attribute: string, value: unknown)
	local id, entry = parseId(attribute, value)
	if not id or not entry then
		return
	end
	local prefix = string.sub(attribute, 1, 1)
	if prefix == "a" then
		knownActions[entry.name] = { id = id, hash = entry.hash }
	elseif prefix == "e" then
		knownNames[id] = entry
	end
end

--- ids come from attributes on the remotes, which replicate before any fire that uses them
local function loadIds()
	if idsLoaded then
		return
	end
	idsLoaded = true
	for _, event in { getRequestEvent(), getEventsEvent() } do
		for attribute, value in event:GetAttributes() do
			learnId(attribute, value)
		end
		event.AttributeChanged:Connect(function(attribute: string)
			learnId(attribute, event:GetAttribute(attribute))
			drain()
		end)
	end
end

local function writeRequest(actionName: string, reqId: number, payload: unknown)
	loadIds()
	local known = knownActions[actionName]
	local w = clientEntry(#actionName + sizeOf(payload))
	w:u8(KIND_REQUEST)
	if known then
		w:varint(known.id)
	else
		w:varint(0)
		table.insert(w.values, actionName)
	end
	w:varint(reqId)
	w:u8(0)
	w:valueSlot(payload)
end

local listeners: { [string]: { (payload: any) -> () } } = {}
local pendingRequests: { [number]: (ok: boolean, value: unknown) -> () } = {}
local nextRequestId = 0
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

type InboundBatch = { reader: Reader, frame: number, broadcast: boolean, applied: number }

local inbound: { InboundBatch } = {}
local applyEntries: (batch: InboundBatch, limit: number) -> boolean
local waitingOnId: number? = nil
local holdTimer: thread? = nil
local warnedIds: { [number]: true } = {}

local function broadcastFor(frameNumber: number): InboundBatch?
	for i = 2, #inbound do
		local batch = inbound[i]
		if batch.broadcast and batch.frame == frameNumber then
			return batch
		end
	end
	return nil
end

--- false when the entry can't be applied yet; the caller rewinds to try it again later
local function applyEntry(batch: InboundBatch, r: Reader): boolean
	local kind = r:u8()
	if kind == KIND_MARKER then
		local upTo = r:varint()
		local shared = if batch.broadcast then nil else broadcastFor(batch.frame)
		if batch.broadcast then
			error(codec.MALFORMED, 0)
		end
		return shared ~= nil and applyEntries(shared, upTo)
	elseif kind == KIND_RESPONSE then
		local reqId = r:varint()
		local ok = r:u8() == 1
		local value = r:valueSlot()
		local settle = pendingRequests[reqId]
		if settle then
			settle(ok, value)
		end
	elseif kind == KIND_EVENT then
		local id = r:varint()
		local known = knownNames[id]
		if not known then
			waitingOnId = id
			return false
		end
		dispatch(known.name, r:valueSlot())
	elseif kind == KIND_NAMED_EVENT then
		local name = r:nextValue()
		dispatch(name, r:valueSlot())
	else
		error(codec.MALFORMED, 0)
	end
	return true
end

--- applies entries until the batch ends or `limit` have been applied in total
applyEntries = function(batch: InboundBatch, limit: number): boolean
	local r = batch.reader
	while not r:done() and batch.applied < limit do
		local at, valueAt, instanceAt = r.at, r.valueAt, r.instanceAt
		if not applyEntry(batch, r) then
			r.at, r.valueAt, r.instanceAt = at, valueAt, instanceAt
			return false
		end
		batch.applied += 1
	end
	return true
end

local function applyBatch(batch: InboundBatch): boolean
	return applyEntries(batch, math.huge)
end

--- a batch waiting on an id that never shows up is dropped, so one bad entry can't stall the client
local function holdFor(batch: InboundBatch, id: number)
	if holdTimer then
		return
	end
	holdTimer = task.delay(HOLD_TIMEOUT, function()
		holdTimer = nil
		if inbound[1] == batch then
			if not warnedIds[id] then
				warnedIds[id] = true
				warn(`[RivueRemote] dropped events waiting for id {id}`)
			end
			table.remove(inbound, 1)
			drain()
		end
	end)
end

--- batches apply strictly in arrival order, so one that has to wait holds back everything after it
drain = function()
	while inbound[1] do
		waitingOnId = nil
		local ok, finished = pcall(applyBatch, inbound[1])
		if not ok then
			warn(`[RivueRemote] dropped a malformed batch from the server: {finished}`)
		elseif not finished then
			local held = waitingOnId
			if held then
				holdFor(inbound[1], held)
			end
			return
		end
		table.remove(inbound, 1)
		local timer = holdTimer
		if timer then
			task.cancel(timer)
			holdTimer = nil
		end
	end
end

local function receive(buf: unknown, values: unknown, instances: unknown)
	if typeof(buf) ~= "buffer" or buffer.len(buf :: buffer) < HEADER_SIZE then
		return
	end
	local r = codec.reader(
		buf :: buffer,
		if type(values) == "table" then values :: { any } else nil,
		if type(instances) == "table" then instances :: { any } else nil
	)
	r.at = HEADER_SIZE
	table.insert(inbound, {
		reader = r,
		frame = buffer.readu16(buf :: buffer, 0),
		broadcast = bit32.band(buffer.readu8(buf :: buffer, 2), FLAG_BROADCAST) ~= 0,
		applied = 0,
	})
	drain()
end

local function connectEvents()
	if eventsConnected then
		return
	end
	eventsConnected = true
	loadIds()
	getEventsEvent().OnClientEvent:Connect(receive)
	getUnreliableEvent().OnClientEvent:Connect(dispatch)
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
	connectEvents()
	local thread = coroutine.running()
	local done = false
	local waiting = false
	local timedOut = false
	local resultOk = false
	local resultValue: unknown = nil
	local timeoutThread: thread? = nil

	local function settle(ok: boolean, value: unknown, fromTimeout: boolean)
		if done then
			return
		end
		done = true
		timedOut = fromTimeout
		resultOk = ok
		resultValue = value
		pendingRequests[reqId] = nil
		if timeoutThread and not fromTimeout then
			task.cancel(timeoutThread)
		end
		if waiting then
			task.spawn(thread)
		end
	end

	pendingRequests[reqId] = function(ok: boolean, value: unknown)
		settle(ok, value, false)
	end
	timeoutThread = task.delay(timeoutValue, settle, false, nil, true)

	local started = os.clock()
	writeRequest(actionName, reqId, payload)

	if not done then
		waiting = true
		coroutine.yield()
	end

	local tools = devtools()
	if tools then
		local outcome = if timedOut then "timeout" elseif resultOk then "ok" else tostring(resultValue or "error")
		tools.event("request", actionName, `{outcome} · {sizeOf(payload)} B`, (os.clock() - started) * 1000)
	end

	if timedOut then
		return nil, "timeout"
	elseif resultOk then
		return resultValue, nil
	end
	return nil, if type(resultValue) == "string" then resultValue else "unknown error"
end

--- returns the reason when the payload can't be sent
local function fire(actionName: string, payload: unknown): string?
	local outgoingErr = checkOutgoing(actionName, payload)
	if outgoingErr then
		warn(`[RivueRemote] fire("{actionName}") wasn't sent: {outgoingErr}`)
		return outgoingErr
	end
	writeRequest(actionName, 0, payload)
	local tools = devtools()
	if tools then
		tools.event("send", actionName, `{sizeOf(payload)} B`)
	end
	return nil
end

local function on(name: string, fn: (payload: any) -> ()): Connection
	connectEvents()
	return subscribe(listeners, name, fn)
end

export type SendOptions = {
	unreliable: boolean?,
}

local outbox: { [Player]: Writer } = {}
local broadcastBatch: Writer? = nil
local broadcastCount = 0
local markedUpTo: { [Player]: number } = {}
local frame = 0
local actionIds: { [string]: number } = {}
local actionsById: { [number]: IdEntry } = {}
local nameIds: { [string]: number } = {}
local nextActionId = 0
local nextNameId = 0

--- the id is published before any fire that uses it, so clients can always resolve it
local function actionId(name: string, hash: number): number
	local id = actionIds[name]
	if id and actionsById[id].hash == hash then
		return id
	end
	if not id then
		nextActionId += 1
		id = nextActionId
		actionIds[name] = id
	end
	local assigned = id :: number
	actionsById[assigned] = { name = name, hash = hash }
	getRequestEvent():SetAttribute(`a{assigned}`, `{name}#{hash}`)
	return assigned
end

local function nameId(name: string, hash: number): number
	local id = nameIds[name]
	if id then
		return id
	end
	nextNameId += 1
	nameIds[name] = nextNameId
	getEventsEvent():SetAttribute(`e{nextNameId}`, `{name}#{hash}`)
	return nextNameId
end

local function resolveAction(id: number): (string?, number?)
	local entry = actionsById[id]
	if entry then
		return entry.name, entry.hash
	end
	return nil, nil
end
local leavingConn: RBXScriptConnection? = nil

--- per-player batches go first, so a client reaches each marker before the broadcast it points into
flushServer = function()
	if next(outbox) == nil and not broadcastBatch then
		return
	end
	frame = (frame + 1) % 65536
	local pending = outbox
	local shared = broadcastBatch
	outbox = {}
	broadcastBatch = nil
	broadcastCount = 0
	table.clear(markedUpTo)
	local event = getEventsEvent()
	for player, w in pending do
		buffer.writeu16(w.buf, 0, frame)
		buffer.writeu8(w.buf, 2, 0)
		fireBatch(w, function(...)
			pcall(event.FireClient, event, player, ...)
		end)
	end
	if shared then
		buffer.writeu16(shared.buf, 0, frame)
		buffer.writeu8(shared.buf, 2, FLAG_BROADCAST)
		fireBatch(shared, function(...)
			event:FireAllClients(...)
		end)
	end
end

local function flush()
	flushClient()
	flushServer()
end

--- a marker records how much of this frame's broadcast the player must see before what follows
local function outboxFor(player: Player): Writer
	local w = outbox[player]
	if not w then
		w = newBatch()
		outbox[player] = w
	end
	if broadcastCount > (markedUpTo[player] or 0) then
		w:u8(KIND_MARKER)
		w:varint(broadcastCount)
		markedUpTo[player] = broadcastCount
	end
	ensureTicking()
	if not leavingConn then
		leavingConn = Players.PlayerRemoving:Connect(function(leaving)
			outbox[leaving] = nil
			markedUpTo[leaving] = nil
		end)
	end
	return w
end

local function broadcastEntry(): Writer
	local w = broadcastBatch
	if not w then
		w = newBatch()
		broadcastBatch = w
	end
	broadcastCount += 1
	ensureTicking()
	return w :: Writer
end

local function enqueue(player: Player, name: string, payload: unknown)
	local id = nameId(name, 0)
	local w = outboxFor(player)
	w:u8(KIND_EVENT)
	w:varint(id)
	w:valueSlot(payload)
end

local function queueResponse(player: Player, reqId: number, ok: boolean, value: unknown)
	local w = outboxFor(player)
	w:u8(KIND_RESPONSE)
	w:varint(reqId)
	w:u8(if ok then 1 else 0)
	w:valueSlot(value)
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
		local id = nameId(name, 0)
		local w = broadcastEntry()
		w:u8(KIND_EVENT)
		w:varint(id)
		w:valueSlot(payload)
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
	getEventsEvent().OnServerEvent:Connect(ignore)
	getUnreliableEvent().OnServerEvent:Connect(ignore)
end

type InboundRequest = { action: unknown, reqId: number, payload: unknown }

local function isSideArray(value: unknown): boolean
	return value == nil or value == false or type(value) == "table"
end

--- reads a whole client batch up front, so a bad entry anywhere drops the batch before anything runs
local function decodeRequests(buf: unknown, values: unknown, instances: unknown): ({ InboundRequest }?, string?)
	if typeof(buf) ~= "buffer" or not isSideArray(values) or not isSideArray(instances) then
		return nil, "malformed"
	end
	local data = buf :: buffer
	if buffer.len(data) > settings.maxPayloadSize then
		return nil, "batch_too_large"
	end
	if buffer.len(data) < HEADER_SIZE then
		return nil, "malformed"
	end
	local r = codec.reader(
		data,
		if type(values) == "table" then values :: { any } else nil,
		if type(instances) == "table" then instances :: { any } else nil
	)
	r.at = HEADER_SIZE
	local entries: { InboundRequest } = {}
	local ok, err = pcall(function()
		while not r:done() do
			if #entries >= settings.maxBatchSize then
				error("batch_too_large", 0)
			end
			if r:u8() ~= KIND_REQUEST then
				error(codec.MALFORMED, 0)
			end
			local id = r:varint()
			local action = if id == 0 then r:nextValue() else resolveAction(id) or `#{id}`
			local reqId = r:varint()
			if r:u8() ~= 0 then
				error(codec.MALFORMED, 0)
			end
			table.insert(entries, { action = action, reqId = reqId, payload = r:valueSlot() })
		end
	end)
	if not ok then
		return nil, if err == "batch_too_large" then "batch_too_large" else "malformed"
	end
	return entries, nil
end

local requestConn: RBXScriptConnection? = nil

--- every entry runs on its own thread, so a handler that yields doesn't hold up the rest of its batch
local function listenRequests(
	handle: (player: Player, action: unknown, reqId: number, payload: unknown) -> (),
	suspect: (player: Player, reason: string) -> ()
): RBXScriptConnection
	if requestConn then
		return requestConn
	end
	local connection = getRequestEvent().OnServerEvent:Connect(function(player: Player, ...)
		local entries, reason = decodeRequests(...)
		if not entries then
			suspect(player, reason :: string)
			return
		end
		for _, entry in entries do
			task.spawn(handle, player, entry.action, entry.reqId, entry.payload)
		end
	end)
	requestConn = connection
	return connection
end

wire.getRequestEvent = getRequestEvent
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
wire.queueResponse = queueResponse
wire.subscribe = subscribe
wire.addWithRemover = addWithRemover
wire.listenRequests = listenRequests
wire.actionId = actionId
wire.nameId = nameId
wire.resolveAction = resolveAction
wire._clientFlushTick = clientTick
wire._forgetIds = function()
	table.clear(knownActions)
	table.clear(knownNames)
end
wire._heldCount = function(): number
	return #inbound
end
wire._resetForTest = function()
	table.clear(inbound)
	local timer = holdTimer
	if timer then
		task.cancel(timer)
		holdTimer = nil
	end
end

return wire
