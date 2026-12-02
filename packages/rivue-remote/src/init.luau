--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local context = require("@self/context")
local validate = require("@self/validate")
local wire = require("@self/wire")
local server = require("@self/server")
local state = require("@self/state")

export type RemoteRequest = wire.RemoteRequest
export type RemoteResponse = wire.RemoteResponse
export type Config = context.Config
export type Connection = wire.Connection
export type SendOptions = wire.SendOptions
export type RequestHandler = server.RequestHandler
export type HandleOptions = server.HandleOptions
export type Middleware = server.Middleware
export type ActionStats = server.ActionStats
export type State<T> = state.State<T>

local Remote = {}

Remote.version = "0.8.0-beta.2"
Remote.__index = Remote

Remote.configure = context.configure
Remote.request = wire.request
Remote.fire = wire.fire
Remote.on = wire.on
Remote.send = wire.send
Remote.sendAll = wire.sendAll
Remote.flush = wire.flush
Remote.setupServer = wire.setupServer
Remote.handle = server.handle
Remote.trap = server.trap
Remote.onSuspicious = server.onSuspicious
Remote.use = server.use
Remote.stats = server.stats
Remote.resetStats = server.resetStats
Remote._processRequest = server.processRequest
Remote.state = state.create
Remote.getState = state.getState
Remote.onState = state.onState
Remote.useState = state.useState
Remote.inside = validate.inside

--- builds a `check` function: `Remote.schema({ id = "string 1..32", amount = "integer 1..99" })`
function Remote.schema(spec: any): (payload: unknown) -> boolean
	return validate.compile(spec)
end

export type Event<T> = {
	name: string,
	send: (player: Player, value: T) -> string?,
	sendAll: (value: T) -> string?,
	on: (fn: (value: T) -> ()) -> Connection,
}

local events: { [string]: any } = {}

--- one event shared by server and client, packed by its schema when it has one:
--- `local Hit: Remote.Event<{ at: Vector3 }> = Remote.event("hit", { at = "Vector3" })`
function Remote.event<T>(name: string, schema: any?): Event<T>
	wire.declareEvent(name, schema)
	local existing = events[name]
	if existing then
		return existing
	end
	local event = table.freeze({
		name = name,
		send = function(player: Player, value: T): string?
			return wire.send(player, name, value)
		end,
		sendAll = function(value: T): string?
			return wire.sendAll(name, value)
		end,
		on = function(fn: (value: T) -> ()): Connection
			return wire.on(name, fn)
		end,
	})
	events[name] = event
	return event :: any
end

export type ActionOptions = {
	payload: any?,
}

export type Action<Req, Res> = {
	name: string,
	request: (payload: Req, timeout: number?) -> (Res?, string?),
	fire: (payload: Req) -> string?,
	handle: (handler: (player: Player, payload: Req) -> Res, opts: HandleOptions?) -> (),
}

--- one action shared by client and server, so both sides agree on its types; a payload schema packs
--- the request and checks it on the server:
--- `local Buy: Remote.Action<{ id: string }, boolean> = Remote.action("shop:buy", { payload = { id = "string 1..32" } })`
function Remote.action<Req, Res>(name: string, options: ActionOptions?): Action<Req, Res>
	wire.declareAction(name, if options then options.payload else nil)
	return table.freeze({
		name = name,
		request = function(payload: Req, timeout: number?): (Res?, string?)
			local data, err = Remote.request(name, payload, timeout)
			return data :: Res?, err
		end,
		fire = function(payload: Req): string?
			return Remote.fire(name, payload)
		end,
		handle = function(handler: (player: Player, payload: Req) -> Res, opts: HandleOptions?)
			Remote.handle(name, handler :: any, opts)
		end,
	}) :: any
end

export type RequestOptions = {
	payload: unknown?,
	immediate: boolean?,
	timeout: number?,
	initial: unknown?,
	suspense: boolean?,
}

function Remote.useRequest(name: string, options: RequestOptions?): any
	local Rivue = context.requireRivue("useRequest")
	local opts: RequestOptions = options or {}
	return Rivue.useAsync(function(payload: unknown)
		local data, err = Remote.request(name, payload, opts.timeout)
		if err then
			error(err, 0)
		end
		return data
	end, {
		immediate = opts.immediate,
		args = if opts.payload ~= nil then { opts.payload } else nil,
		initial = opts.initial,
		suspense = opts.suspense,
		silent = true,
	})
end

return Remote
