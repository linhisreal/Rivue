--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local context = require("./context")
local validate = require("./validate")
local wire = require("./wire")

local settings = context.settings
local MAX_ACTION_LENGTH = context.MAX_ACTION_LENGTH
local validatePayload = validate.validatePayload
local addWithRemover = wire.addWithRemover

type RemoteResponse = wire.RemoteResponse

local server = {}

export type RequestHandler = (player: Player, payload: unknown) -> unknown

export type HandleOptions = {
	maxPerSecond: number?,
	check: ((payload: unknown) -> boolean)?,
	exclusive: boolean?,
	allow: ((player: Player) -> boolean)?,
}

--- return false to reject the request with "rejected"
export type Middleware = (player: Player, action: string, payload: unknown) -> boolean?

const DEFAULT_MAX_PER_SECOND = 30
const WARN_INTERVAL = 10

type Bucket = { tokens: number, last: number }

export type ActionStats = {
	calls: number,
	failed: number,
	rejected: number,
	totalTime: number,
	maxTime: number,
}

local handlers: { [string]: RequestHandler } = {}
local limits: { [string]: number } = {}
local checks: { [string]: ((payload: unknown) -> boolean)? } = {}
local middlewares: { Middleware } = {}
local exclusive: { [string]: { [Player]: true } } = {}
local inFlight: { [Player]: number } = {}
local allows: { [string]: ((player: Player) -> boolean)? } = {}
local traps: { [string]: true } = {}
local suspicionListeners: { (player: Player, reason: string, count: number) -> () } = {}
local suspicions: { [Player]: { [string]: { count: number, last: number } } } = {}

-- at most one call per player and reason every second, so a flood can't flood the listeners too
local function suspect(player: Player, reason: string)
	if #suspicionListeners == 0 then
		return
	end
	local byReason = suspicions[player]
	if not byReason then
		byReason = {}
		suspicions[player] = byReason
	end
	local record = byReason[reason]
	if not record then
		record = { count = 0, last = -math.huge }
		byReason[reason] = record
	end
	record.count += 1
	local now = os.clock()
	if now - record.last < 1 then
		return
	end
	local count = record.count
	record.count = 0
	record.last = now
	for _, listener in table.clone(suspicionListeners) do
		task.spawn(listener, player, reason, count)
	end
end
local lastWarned: { [string]: number } = {}

local function warnThrottled(key: string, message: string)
	local now = os.clock()
	local last = lastWarned[key]
	if last and now - last < WARN_INTERVAL then
		return
	end
	lastWarned[key] = now
	warn(message)
end
local buckets: { [Player]: { [unknown]: Bucket } } = {}
local stats: { [string]: ActionStats } = {}

local REFUSALS = newproxy(false)
local ALL_REQUESTS = newproxy(false)
local ALL_BYTES = newproxy(false)

local function take(player: Player, key: unknown, rate: number, amount: number): boolean
	local playerBuckets = buckets[player]
	if not playerBuckets then
		playerBuckets = {}
		buckets[player] = playerBuckets
	end
	local now = os.clock()
	local bucket = playerBuckets[key]
	if not bucket then
		bucket = { tokens = rate, last = now }
		playerBuckets[key] = bucket
	end
	bucket.tokens = math.min(rate, bucket.tokens + (now - bucket.last) * rate)
	bucket.last = now
	if bucket.tokens < amount then
		return false
	end
	bucket.tokens -= amount
	return true
end

local function statsFor(action: string): ActionStats
	local entry = stats[action]
	if not entry then
		entry = { calls = 0, failed = 0, rejected = 0, totalTime = 0, maxTime = 0 }
		stats[action] = entry
	end
	return entry
end
local serverConn: RBXScriptConnection? = nil

--- runs one request through every check and its handler; a nil first value means no reply is sent
local function process(player: Player, action: unknown, payload: unknown): (boolean?, unknown)
	if type(action) ~= "string" or #action > MAX_ACTION_LENGTH then
		suspect(player, "malformed")
		return nil, nil
	end

	-- refusals are capped as well, or a client could make the server reply as fast as it sends
	local function refuseQuietly(err: string): (boolean?, unknown)
		if take(player, REFUSALS, DEFAULT_MAX_PER_SECOND, 1) then
			return false, err
		end
		return nil, nil
	end

	local actionHandler = handlers[action]
	if not actionHandler then
		suspect(player, if traps[action] then "trap" else "unknown_action")
		return refuseQuietly("unknown_action")
	end

	local entry = statsFor(action)
	local function refuse(err: string): (boolean?, unknown)
		entry.rejected += 1
		return refuseQuietly(err)
	end

	-- totalled across actions, or spam could just be spread over all of them
	local total = settings.maxRequestsPerSecond
	if total > 0 and not take(player, ALL_REQUESTS, total, 1) then
		suspect(player, "rate_limited")
		return refuse("rate_limited")
	end
	local rate = limits[action]
	if rate > 0 and not take(player, action, rate, 1) then
		suspect(player, "rate_limited")
		return refuse("rate_limited")
	end

	-- checked before the payload is scanned, so refused players cost as little as possible
	local allow = allows[action]
	if allow then
		local ran, allowed = pcall(allow, player)
		if not ran or allowed ~= true then
			suspect(player, "forbidden")
			return refuse("rejected")
		end
	end

	local valid, validErr, size = validatePayload(payload)
	local bytes = settings.maxBytesPerSecond
	if bytes > 0 and not take(player, ALL_BYTES, bytes, size) then
		suspect(player, "rate_limited")
		return refuse("rate_limited")
	end
	if not valid then
		suspect(player, validErr :: string)
		return refuse(validErr :: string)
	end

	for _, middleware in table.clone(middlewares) do
		local ran, allowed = pcall(middleware, player, action, payload)
		if not ran then
			warnThrottled(`middleware:{action}`, `[RivueRemote] Middleware failed on '{action}': {allowed}`)
			entry.failed += 1
			return false, "handler_error"
		elseif allowed == false then
			return refuse("rejected")
		end
	end

	local check = checks[action]
	if check then
		local ran, passed = pcall(check, payload)
		if not ran or passed ~= true then
			suspect(player, "invalid_payload")
			return refuse("invalid_payload")
		end
	end

	local running = exclusive[action]
	if running and running[player] then
		return refuse("busy")
	end
	-- handlers can yield, so without a cap one player could keep hundreds waiting on DataStores
	local concurrent = inFlight[player] or 0
	local maxConcurrent = settings.maxConcurrentRequests
	if maxConcurrent > 0 and concurrent >= maxConcurrent then
		return refuse("busy")
	end
	inFlight[player] = concurrent + 1
	if running then
		running[player] = true
	end
	local started = os.clock()
	local ok, result = pcall(actionHandler, player, payload)
	local elapsed = os.clock() - started
	if running then
		running[player] = nil
	end
	local left = (inFlight[player] or 1) - 1
	if left > 0 then
		inFlight[player] = left
	else
		inFlight[player] = nil
	end
	entry.calls += 1
	entry.totalTime += elapsed
	if elapsed > entry.maxTime then
		entry.maxTime = elapsed
	end
	if not ok then
		-- the client only learns that it failed, and the actual error stays in the server log
		warnThrottled(`handler:{action}`, `[RivueRemote] Remote handler '{action}' failed: {result}`)
		entry.failed += 1
		return false, "handler_error"
	end
	return true, result
end

local function processRequest(player: Player, req: unknown): RemoteResponse?
	if type(req) ~= "table" then
		suspect(player, "malformed")
		return nil
	end
	local request = req :: { action: unknown, id: unknown, payload: unknown }
	local ok, value = process(player, request.action, request.payload)
	if ok == nil or type(request.id) ~= "number" then
		return nil
	end
	return {
		id = request.id :: number,
		ok = ok,
		data = if ok then value else nil,
		error = if ok then nil else value :: string,
	}
end

--- a request from the batch stream; reqId 0 is a fire, which gets no reply
local function handleEntry(player: Player, action: unknown, reqId: number, payload: unknown, refusal: string?)
	if refusal then
		suspect(player, refusal)
		if reqId > 0 and take(player, REFUSALS, DEFAULT_MAX_PER_SECOND, 1) then
			wire.queueResponse(player, reqId, false, refusal)
		end
		return
	end
	local ok, value = process(player, action, payload)
	if ok ~= nil and reqId > 0 then
		wire.queueResponse(player, reqId, ok, value)
	end
end

--- handler time includes any yields, like DataStore calls
local function getStats(): { [string]: ActionStats }
	local copy = {}
	for action, entry in stats do
		copy[action] = table.clone(entry)
	end
	return copy
end

local function resetStats()
	table.clear(stats)
end

local function listen()
	if serverConn then
		return
	end
	wire.setupServer()

	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
		inFlight[player] = nil
		suspicions[player] = nil
		for _, running in exclusive do
			running[player] = nil
		end
	end)

	serverConn = wire.listenRequests(handleEntry, suspect)
end

local function register(actionName: string, handler: RequestHandler, opts: HandleOptions?)
	assert(RunService:IsServer(), "[RivueRemote] Remote.handle() runs on the server")
	assert(#actionName <= MAX_ACTION_LENGTH, `[RivueRemote] Action names are limited to {MAX_ACTION_LENGTH} characters`)
	handlers[actionName] = handler
	local typed = wire.actionCodec(actionName)
	wire.actionId(actionName, if typed then typed.hash else 0)
	limits[actionName] = if opts and opts.maxPerSecond then opts.maxPerSecond else DEFAULT_MAX_PER_SECOND
	local check = if opts then opts.check else nil
	if typed then
		local ownCheck = check
		check = function(payload: unknown): boolean
			return typed.check(payload) and (ownCheck == nil or ownCheck(payload))
		end
	end
	checks[actionName] = check
	allows[actionName] = if opts then opts.allow else nil
	traps[actionName] = nil
	if opts and opts.exclusive then
		exclusive[actionName] = {}
	else
		exclusive[actionName] = nil
	end
	listen()
end

local function assertNotReserved(actionName: string)
	assert(string.sub(actionName, 1, 7) ~= "__rivue", `[RivueRemote] '{actionName}' is reserved for RivueRemote`)
end

local function handle(actionName: string, handler: RequestHandler, opts: HandleOptions?): ()
	assertNotReserved(actionName)
	register(actionName, handler, opts)
end

--- a fake action the game never calls, so anyone who calls it gets reported as "trap"
local function trap(actionName: string)
	assert(RunService:IsServer(), "[RivueRemote] Remote.trap() runs on the server")
	assertNotReserved(actionName)
	assert(handlers[actionName] == nil, `[RivueRemote] '{actionName}' already has a handler`)
	traps[actionName] = true
	listen()
end

--- called with the player, a reason, and how many times it happened since the last call
local function onSuspicious(listener: (player: Player, reason: string, count: number) -> ()): () -> ()
	assert(RunService:IsServer(), "[RivueRemote] Remote.onSuspicious() runs on the server")
	return addWithRemover(suspicionListeners, listener)
end

--- runs before every handler, after the rate limit and payload checks, and returns a remover
local function use(middleware: Middleware): () -> ()
	assert(RunService:IsServer(), "[RivueRemote] Remote.use() runs on the server")
	return addWithRemover(middlewares, middleware)
end

server.processRequest = processRequest
server.register = register
server.handle = handle
server.trap = trap
server.onSuspicious = onSuspicious
server.use = use
server.stats = getStats
server.resetStats = resetStats
server.suspect = suspect
server.handlers = handlers
server.listen = listen
server.assertNotReserved = assertNotReserved

return server
