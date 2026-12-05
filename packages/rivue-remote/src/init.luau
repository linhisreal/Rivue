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

local function schema(spec: any): (payload: unknown) -> boolean
	return validate.compile(spec)
end

export type Event<T> = {
	name: string,
	send: (player: Player, value: T) -> string?,
	sendAll: (value: T) -> string?,
	on: (fn: (value: T) -> ()) -> Connection,
}

local events: { [string]: any } = {}

local function event<T>(name: string, schema: any?): Event<T>
	local typed = wire.declareEvent(name, schema)
	local existing = events[name]
	if existing then
		return existing
	end
	local send, sendAll
	if typed then
		send, sendAll = wire.typedSender(name)
	else
		send = function(player: Player, value: T): string?
			return wire.send(player, name, value)
		end
		sendAll = function(value: T): string?
			return wire.sendAll(name, value)
		end
	end
	local created = table.freeze({
		name = name,
		send = send,
		sendAll = sendAll,
		on = function(fn: (value: T) -> ()): Connection
			return wire.on(name, fn)
		end,
	})
	events[name] = created
	return created :: any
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

local function action<Req, Res>(name: string, options: ActionOptions?): Action<Req, Res>
	wire.declareAction(name, if options then options.payload else nil)
	return table.freeze({
		name = name,
		request = function(payload: Req, timeout: number?): (Res?, string?)
			local data, err = wire.request(name, payload, timeout)
			return data :: Res?, err
		end,
		fire = function(payload: Req): string?
			return wire.fire(name, payload)
		end,
		handle = function(handler: (player: Player, payload: Req) -> Res, opts: HandleOptions?)
			server.handle(name, handler :: any, opts)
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

local function useRequest(name: string, options: RequestOptions?): any
	local Rivue = context.requireRivue("useRequest")
	local opts: RequestOptions = options or {}
	return Rivue.useAsync(function(payload: unknown)
		local data, err = wire.request(name, payload, opts.timeout)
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

return {
	version = "0.9.0-beta.1",

	configure = context.configure,
	request = wire.request,
	fire = wire.fire,
	on = wire.on,
	send = wire.send,
	sendAll = wire.sendAll,
	flush = wire.flush,
	setupServer = wire.setupServer,
	handle = server.handle,
	trap = server.trap,
	onSuspicious = server.onSuspicious,
	use = server.use,
	stats = server.stats,
	resetStats = server.resetStats,
	_processRequestForTest = server.processRequest,
	state = state.create,
	getState = state.getState,
	onState = state.onState,
	useState = state.useState,
	inside = validate.inside,

	schema = schema,
	event = event,
	action = action,
	useRequest = useRequest,
}
