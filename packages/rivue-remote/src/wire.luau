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
local MAX_ACTION_LENGTH = context.MAX_ACTION_LENGTH
local validatePayload = validate.validatePayload
local checkOutgoing = validate.checkOutgoing
local sizeOf = validate.sizeOf

type Writer = codec.Writer
type Reader = codec.Reader
type Codec = codec.Codec

export type RemoteRequest = {
	action: string,
	payload: unknown,
	id: number?,
}

export type RemoteResponse = {
	id: number,
	ok: boolean,
	data: unknown?,
	error: string?,
}

-- # wire format
--
-- a batch is fired as (buf, values, instances): a buffer, plus side arrays for what a buffer can't
-- hold (strings and tables go in values, Instances in instances); an empty one isn't sent, and
-- false stands in for values when only instances are
--
--   batch  ::= [u16 frame (0..65535)][u8 flags] entry*      flags: 1 = broadcast
--   varint ::= 7 bits a byte, low bits first, high bit set on all but the last byte (at most 5)
--   slot   ::= [u8 0] nil | [u8 1] next value | [u8 2] next value, an Instance wrapped as { inst }
--   framed ::= [varint length][varint values * 128 + instances] payload    (see codec.packFramed)
--
-- every entry starts with a u8 kind, and ids are varints:
--
--   1 typed event    [kind][name id] framed
--   2 event          [kind][name id] slot
--   3 request        [kind][action id, or 0 and the name as the next value][req id, 0 for a fire]
--                    then [u8 0] slot or [u8 1] framed
--   4 response       [kind][req id][u8 ok] slot
--   5 state full     [kind][name id][version] slot
--   6 state delta    [kind][name id][version][base version], the delta table as the next value
--   7 state removed  [kind][name id]
--   8 marker         [kind][how many broadcast entries this player must apply first]
--   9 named event    [kind], the name as the next value, then slot; clients read it, but nothing
--                    here sends it anymore
--
-- clients only ever send kind 3, and the server drops a client batch holding anything else
-- unreliable sends skip all of this and fire (name, payload) on the UnreliableRemoteEvent

const CLIENT_WAIT_TIMEOUT = 5
const DEFAULT_REQUEST_TIMEOUT = 10
-- every batch starts with a u16 frame number and a flags byte
const HEADER_SIZE = 3
const POOL_LIMIT = 256
const FLUSH_INTERVAL = 1 / 60
const KIND_TYPED_EVENT = 1
const KIND_EVENT = 2
const KIND_REQUEST = 3
const KIND_RESPONSE = 4
const KIND_STATE_FULL = 5
const KIND_STATE_DELTA = 6
const KIND_STATE_REMOVED = 7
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

local pool: { Writer } = {}

--- fired batches go back to a pool instead of making a new buffer and side arrays every frame
local function newBatch(): Writer
	local w: Writer = table.remove(pool) or codec.writer()
	w:reserve(HEADER_SIZE)
	return w
end

--- cleared straight after its fire: nothing a batch carried outlives its frame
local function recycle(w: Writer)
	w:reset()
	if #pool < POOL_LIMIT then
		table.insert(pool, w)
	end
end

--- empty side arrays aren't sent: every remote argument costs bytes
local function fireBatch(w: Writer, event: RemoteEvent, player: Player?, toAll: boolean?)
	local buf = w:finish()
	local values: any = if #w.values > 0 then w.values else false
	local instances: any = if #w.instances > 0 then w.instances else nil
	if player then
		if instances then
			pcall(event.FireClient, event, player, buf, values, instances)
		elseif values then
			pcall(event.FireClient, event, player, buf, values)
		else
			pcall(event.FireClient, event, player, buf)
		end
	elseif toAll then
		if instances then
			pcall(event.FireAllClients, event, buf, values, instances)
		elseif values then
			pcall(event.FireAllClients, event, buf, values)
		else
			pcall(event.FireAllClients, event, buf)
		end
	elseif instances then
		event:FireServer(buf, values, instances)
	elseif values then
		event:FireServer(buf, values)
	else
		event:FireServer(buf)
	end
	recycle(w)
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
		fireBatch(w, event)
	end
end

--- the client sends at most once per 1/60 s, since firing faster can stall the server's network, and
--- client-to-server messages share one rate limit per remote type
--- (https://create.roblox.com/docs/scripting/events/remote#throttling-and-size-limits)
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

local function clientEntry(valueBytes: number): Writer
	local w = clientBatch
	if
		w
		and (
			(settings.maxBatchSize > 0 and clientEntries >= settings.maxBatchSize)
			or w.len + clientValueBytes + valueBytes > settings.maxPayloadSize
		)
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

local eventCodecs: { [string]: Codec } = {}
local eventHashes: { [string]: number } = {}
local actionCodecs: { [string]: Codec } = {}
local actionHashes: { [string]: number } = {}

local function declare(codecs: { [string]: Codec }, hashes: { [string]: number }, name: string, schema: any?): Codec?
	local hash = if schema ~= nil then codec.hash(schema) else 0
	local existing = hashes[name]
	if existing ~= nil then
		assert(existing == hash, `[RivueRemote] '{name}' already has a different schema`)
		return codecs[name]
	end
	hashes[name] = hash
	if schema ~= nil then
		codecs[name] = codec.compile(schema)
	end
	return codecs[name]
end

--- declare it from shared code; the client and the server then pack and read it with the same schema
local function declareEvent(name: string, schema: any?): Codec?
	return declare(eventCodecs, eventHashes, name, schema)
end

local function declareAction(name: string, schema: any?): Codec?
	return declare(actionCodecs, actionHashes, name, schema)
end

local function actionCodec(name: string): Codec?
	return actionCodecs[name]
end

--- only untyped payloads need the full scan; typed ones are checked while they're packed
local function checkRequest(actionName: unknown, payload: unknown): string?
	if type(actionName) == "string" and actionCodecs[actionName] then
		return if #actionName > MAX_ACTION_LENGTH then "invalid_action_name" else nil
	end
	return checkOutgoing(actionName, payload)
end

local function writeRequest(actionName: string, reqId: number, payload: unknown): string?
	loadIds()
	local known = knownActions[actionName]
	local typed = actionCodecs[actionName]
	if typed and known and known.hash ~= typed.hash then
		return "schema_mismatch"
	end
	local valueBytes = #actionName + if typed then 0 else sizeOf(payload)
	local w = clientEntry(valueBytes)
	local len, valueCount = w.len, #w.values
	w:u8(KIND_REQUEST)
	if known then
		w:varint(known.id)
	else
		w:varint(0)
		table.insert(w.values, actionName)
	end
	w:varint(reqId)
	if not typed then
		w:u8(0)
		w:valueSlot(payload)
		return nil
	end
	w:u8(1)
	local err = codec.packFramed(w, typed, payload)
	if err then
		w:rewind(len, valueCount, #w.instances)
		clientEntries -= 1
		clientValueBytes -= valueBytes
		if clientEntries == 0 then
			clientBatch = nil
			recycle(w)
		end
	end
	return err
end

local listeners: { [string]: { (payload: any) -> () } } = {}
local pendingRequests: { [number]: (ok: boolean, value: unknown) -> () } = {}
local nextRequestId = 0
local eventsConnected = false

local function dispatch(name: unknown, payload: unknown)
	if type(name) == "string" then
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

type InboundBatch = { reader: Reader, frame: number, broadcast: boolean, applied: number, giveUp: boolean? }

local inbound: { InboundBatch } = {}
local applyEntries: (batch: InboundBatch, limit: number) -> boolean
local waitingOnId: number? = nil
local stateHandler: ((kind: number, name: string, version: number, base: number, value: unknown) -> ())? = nil
local dropNextState: { [string]: true } = {}
local holdTimer: thread? = nil
local warnedIds: { [number]: true } = {}
local warnedSkips: { [string]: true } = {}

local function warnSkipped(name: string, reason: string)
	local key = `{name}:{reason}`
	if warnedSkips[key] then
		return
	end
	warnedSkips[key] = true
	if reason == codec.MISSING_INSTANCE then
		warn(`[RivueRemote] Dropped '{name}' entries whose Instance didn't replicate to this client`)
	elseif reason == codec.MALFORMED then
		warn(`[RivueRemote] Dropped '{name}' entries that don't match its schema`)
	else
		warn(`[RivueRemote] '{name}' schema differs between server and client, so its entries are dropped`)
	end
end

local function broadcastFor(frameNumber: number): InboundBatch?
	for i = 2, #inbound do
		local batch = inbound[i]
		if batch.broadcast and batch.frame == frameNumber then
			return batch
		end
	end
	return nil
end

local function applyEntry(batch: InboundBatch, r: Reader): boolean
	local kind = r:u8()
	if kind == KIND_MARKER then
		local upTo = r:varint()
		local shared = if batch.broadcast then nil else broadcastFor(batch.frame)
		if batch.broadcast then
			error(codec.MALFORMED, 0)
		end
		if shared then
			return applyEntries(shared, upTo)
		elseif batch.giveUp then
			batch.giveUp = false
			return true
		end
		return false
	elseif kind == KIND_RESPONSE then
		local reqId = r:varint()
		local ok = r:u8() == 1
		local value = r:valueSlot()
		local settle = pendingRequests[reqId]
		if settle then
			settle(ok, value)
		end
	elseif kind == KIND_TYPED_EVENT then
		local id = r:varint()
		local known = knownNames[id]
		if not known then
			waitingOnId = id
			return false
		end
		local typed = eventCodecs[known.name]
		local value, skipped = codec.unpackFramed(r, if typed and typed.hash == known.hash then typed else nil)
		if skipped then
			warnSkipped(known.name, skipped)
		else
			dispatch(known.name, value)
		end
	elseif kind == KIND_STATE_FULL or kind == KIND_STATE_DELTA or kind == KIND_STATE_REMOVED then
		local id = r:varint()
		local known = knownNames[id]
		if not known then
			waitingOnId = id
			return false
		end
		local version, base, value = 0, 0, nil
		if kind == KIND_STATE_FULL then
			version = r:varint()
			value = r:valueSlot()
		elseif kind == KIND_STATE_DELTA then
			version = r:varint()
			base = r:varint()
			value = r:nextValue()
		end
		local handler = stateHandler
		if dropNextState[known.name] then
			dropNextState[known.name] = nil
		elseif handler then
			handler(kind, known.name, version, base, value)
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

--- a batch waiting on an id that never shows up is dropped, and one waiting on a broadcast that never
--- shows up skips it; neither can stall the client for good
local function holdFor(batch: InboundBatch, id: number?)
	if holdTimer then
		return
	end
	holdTimer = task.delay(HOLD_TIMEOUT, function()
		holdTimer = nil
		if inbound[1] ~= batch then
			return
		end
		if not id then
			batch.giveUp = true
			drain()
			return
		end
		if not warnedIds[id] then
			warnedIds[id] = true
			warn(`[RivueRemote] Dropped events waiting for id {id}`)
		end
		table.remove(inbound, 1)
		drain()
	end)
end

--- batches apply strictly in arrival order, so one that has to wait holds back everything after it
drain = function()
	while inbound[1] do
		waitingOnId = nil
		local ok, finished = pcall(applyBatch, inbound[1])
		if not ok then
			warn(`[RivueRemote] Dropped a malformed batch from the server: {finished}`)
		elseif not finished then
			holdFor(inbound[1], waitingOnId)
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

local function request(actionName: string, payload: unknown, timeout: number?): (unknown?, string?)
	local outgoingErr = checkRequest(actionName, payload)
	if outgoingErr then
		return nil, outgoingErr
	end

	local timeoutValue = timeout or DEFAULT_REQUEST_TIMEOUT
	nextRequestId += 1
	local reqId = nextRequestId
	connectEvents()
	local started = os.clock()
	local writeErr = writeRequest(actionName, reqId, payload)
	if writeErr then
		return nil, writeErr
	end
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

local function fire(actionName: string, payload: unknown): string?
	local outgoingErr = checkRequest(actionName, payload) or writeRequest(actionName, 0, payload)
	if outgoingErr then
		warn(`[RivueRemote] fire("{actionName}") wasn't sent: {outgoingErr}`)
		return outgoingErr
	end
	local tools = devtools()
	if tools then
		tools.event("send", actionName, `{sizeOf(payload)} B`)
	end
	return nil
end

local function onStateEntry(handler: (kind: number, name: string, version: number, base: number, value: unknown) -> ())
	stateHandler = handler
	connectEvents()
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
local nameHashes: { [number]: number } = {}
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

--- a schema declared after the name was first used still wins, since untyped and state entries ignore the hash
local function nameId(name: string, hash: number): number
	local id = nameIds[name]
	if id then
		if hash ~= 0 and nameHashes[id] ~= hash then
			nameHashes[id] = hash
			getEventsEvent():SetAttribute(`e{id}`, `{name}#{hash}`)
		end
		return id
	end
	nextNameId += 1
	nameIds[name] = nextNameId
	nameHashes[nextNameId] = hash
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
	-- wraps, since it's written as a u16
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
		fireBatch(w, event, player)
	end
	if shared then
		buffer.writeu16(shared.buf, 0, frame)
		buffer.writeu8(shared.buf, 2, FLAG_BROADCAST)
		fireBatch(shared, event, nil, true)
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
			local unsent = outbox[leaving]
			if unsent then
				outbox[leaving] = nil
				recycle(unsent)
			end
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

--- id, when given, is the typed event's id already looked up
local function writeEvent(w: Writer, name: string, payload: unknown, typed: Codec?, id: number?): string?
	if not typed then
		local untypedId = nameId(name, 0)
		w:u8(KIND_EVENT)
		w:varint(untypedId)
		w:valueSlot(payload)
		return nil
	end
	return codec.packEvent(w, KIND_TYPED_EVENT, id or nameId(name, typed.hash), typed, payload)
end

local function enqueue(player: Player, name: string, payload: unknown, typed: Codec?, id: number?): string?
	local existing = outbox[player]
	local len = if existing then existing.len else HEADER_SIZE
	local marked = markedUpTo[player]
	local w = outboxFor(player)
	local err = writeEvent(w, name, payload, typed, id)
	if err then
		w.len = len
		markedUpTo[player] = marked
		if not existing then
			outbox[player] = nil
			recycle(w)
		end
	end
	return err
end

local function queueState(player: Player?, kind: number, name: string, version: number, base: number, value: unknown)
	local id = nameId(name, 0)
	local w = if player then outboxFor(player) else broadcastEntry()
	w:u8(kind)
	w:varint(id)
	if kind == KIND_STATE_FULL then
		w:varint(version)
		w:valueSlot(value)
	elseif kind == KIND_STATE_DELTA then
		w:varint(version)
		w:varint(base)
		table.insert(w.values, value)
	end
end

local function queueResponse(player: Player, reqId: number, ok: boolean, value: unknown)
	local w = outboxFor(player)
	w:u8(KIND_RESPONSE)
	w:varint(reqId)
	w:u8(if ok then 1 else 0)
	w:valueSlot(value)
end

local function checkSend(fnName: string, name: unknown, payload: unknown): (string?, Codec?)
	if not RunService:IsServer() then
		error(`[RivueRemote] {fnName}() runs on the server`, 3)
	end
	if type(name) ~= "string" or #name == 0 then
		error(`[RivueRemote] {fnName}() needs an event name`, 3)
	end
	local typed = eventCodecs[name]
	if typed then
		return nil, typed
	end
	local valid, validErr = validatePayload(payload)
	if not valid then
		warn(`[RivueRemote] {fnName}("{name}") wasn't sent: {validErr}`)
		return validErr, nil
	end
	return nil, nil
end

local function send(player: Player, name: string, payload: unknown, options: SendOptions?): string?
	local err, typed = checkSend("send", name, payload)
	if err then
		return err
	end
	if options and options.unreliable then
		getUnreliableEvent():FireClient(player, name, payload)
		return nil
	end
	local packErr = enqueue(player, name, payload, typed)
	if packErr then
		warn(`[RivueRemote] send("{name}") wasn't sent: {packErr}`)
	end
	return packErr
end

--- takes back the entry broadcastEntry() counted; packEvent left no bytes behind
local function refuseBroadcast(name: string, err: string)
	broadcastCount -= 1
	local shared = broadcastBatch
	if broadcastCount == 0 and shared then
		broadcastBatch = nil
		recycle(shared)
	end
	warn(`[RivueRemote] sendAll("{name}") wasn't sent: {err}`)
end

local function sendAll(name: string, payload: unknown, options: SendOptions?): string?
	local err, typed = checkSend("sendAll", name, payload)
	if err then
		return err
	end
	if options and options.unreliable then
		getUnreliableEvent():FireAllClients(name, payload)
		return nil
	end
	local packErr = writeEvent(broadcastEntry(), name, payload, typed)
	if packErr then
		refuseBroadcast(name, packErr)
	end
	return packErr
end

--- send and sendAll for one typed event: the same checks, errors and rollback as wire.send and wire.sendAll,
--- minus the lookups a cold first send per frame pays for
--- the id is looked up once and again only if the event's codec is swapped, which only a test hook does
local function typedSender(name: string): ((player: Player, value: any) -> string?, (value: any) -> string?)
	local id, idCodec = 0, nil :: Codec?
	local function send(player: Player, value: any): string?
		if not RunService:IsServer() then
			error("[RivueRemote] send() runs on the server", 2)
		elseif #name == 0 then
			error("[RivueRemote] send() needs an event name", 2)
		end
		local typed = eventCodecs[name]
		if typed ~= idCodec then
			id, idCodec = nameId(name, typed.hash), typed
		end
		local err = enqueue(player, name, value, typed, id)
		if err then
			warn(`[RivueRemote] send("{name}") wasn't sent: {err}`)
		end
		return err
	end
	local function sendAll(value: any): string?
		if not RunService:IsServer() then
			error("[RivueRemote] sendAll() runs on the server", 2)
		elseif #name == 0 then
			error("[RivueRemote] sendAll() needs an event name", 2)
		end
		local typed = eventCodecs[name]
		if typed ~= idCodec then
			id, idCodec = nameId(name, typed.hash), typed
		end
		local err = codec.packEvent(broadcastEntry(), KIND_TYPED_EVENT, id, typed, value)
		if err then
			refuseBroadcast(name, err)
		end
		return err
	end
	return send, sendAll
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
	-- fires to a remote with no server listener get queued until one connects, so exploiters could
	-- fill that queue up (https://create.roblox.com/docs/scripting/events/remote)
	getEventsEvent().OnServerEvent:Connect(ignore)
	getUnreliableEvent().OnServerEvent:Connect(ignore)
end

type InboundRequest = { action: unknown, reqId: number, payload: unknown, refusal: string? }

local function isSideArray(value: unknown): boolean
	return value == nil or value == false or type(value) == "table"
end

--- reads a whole client batch up front, so a broken batch, or side arrays carrying more than its
--- entries use, is dropped before anything runs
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
			if settings.maxBatchSize > 0 and #entries >= settings.maxBatchSize then
				error("batch_too_large", 0)
			end
			if r:u8() ~= KIND_REQUEST then
				error(codec.MALFORMED, 0)
			end
			local id = r:varint()
			local action = if id == 0 then r:nextValue() else resolveAction(id) or `#{id}`
			local reqId = r:varint()
			local typedFlag = r:u8()
			if typedFlag == 0 then
				table.insert(entries, { action = action, reqId = reqId, payload = r:valueSlot() })
			elseif typedFlag == 1 then
				local typed = if type(action) == "string" then actionCodecs[action] else nil
				local payload, skipped = codec.unpackFramed(r, typed)
				local refusal = if skipped == "schema_mismatch"
					then skipped
					elseif skipped then "invalid_payload"
					else nil
				table.insert(entries, { action = action, reqId = reqId, payload = payload, refusal = refusal })
			else
				error(codec.MALFORMED, 0)
			end
		end
		if r.valueAt ~= #r.values or r.instanceAt ~= #r.instances then
			error(codec.MALFORMED, 0)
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
	handle: (
		player: Player,
		action: unknown,
		reqId: number,
		payload: unknown,
		refusal: string?
	) -> (),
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
			task.spawn(handle, player, entry.action, entry.reqId, entry.payload, entry.refusal)
		end
	end)
	requestConn = connection
	return connection
end

local function _clientTickForTest(dt: number)
	clientTick(dt)
end

local function _setClientHashForTest(name: string, hash: number)
	for _, codecs in { eventCodecs, actionCodecs } do
		local found = codecs[name]
		if found then
			local changed = table.clone(found)
			changed.hash = hash
			codecs[name] = changed
		end
	end
end

local function _dropNextForTest(stateName: string)
	dropNextState[stateName] = true
end

local function _poolForTest(): { Writer }
	return pool
end

local function _forgetIdsForTest()
	table.clear(knownActions)
	table.clear(knownNames)
end

local function _heldCountForTest(): number
	return #inbound
end

local function _resetForTest()
	table.clear(inbound)
	local timer = holdTimer
	if timer then
		task.cancel(timer)
		holdTimer = nil
	end
end

return {
	KIND_STATE_FULL = KIND_STATE_FULL,
	KIND_STATE_DELTA = KIND_STATE_DELTA,
	KIND_STATE_REMOVED = KIND_STATE_REMOVED,
	addWithRemover = addWithRemover,
	subscribe = subscribe,
	declareEvent = declareEvent,
	declareAction = declareAction,
	actionCodec = actionCodec,
	request = request,
	fire = fire,
	onStateEntry = onStateEntry,
	on = on,
	actionId = actionId,
	nameId = nameId,
	flush = flush,
	queueState = queueState,
	queueResponse = queueResponse,
	send = send,
	sendAll = sendAll,
	typedSender = typedSender,
	setupServer = setupServer,
	listenRequests = listenRequests,
	_clientTickForTest = _clientTickForTest,
	_setClientHashForTest = _setClientHashForTest,
	_dropNextForTest = _dropNextForTest,
	_poolForTest = _poolForTest,
	_forgetIdsForTest = _forgetIdsForTest,
	_heldCountForTest = _heldCountForTest,
	_resetForTest = _resetForTest,
}
