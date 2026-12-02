--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local context = {}

local rivue: any = nil
local rivueSearched = false

local function findRivue(): any
	if rivueSearched then
		return rivue
	end
	rivueSearched = true
	local node: Instance? = script.Parent
	while node do
		local candidate = node:FindFirstChild("RivueUI")
		if not candidate then
			local pesdePackages = node:FindFirstChild("roblox_packages")
			candidate = if pesdePackages then pesdePackages:FindFirstChild("RivueUI") else nil
		end
		if candidate then
			local ok, loaded = pcall(require, candidate :: any)
			if ok and type(loaded) == "table" and loaded.createApp then
				rivue = loaded
				return rivue
			end
		end
		node = node.Parent
	end
	return nil
end

local function requireRivue(fnName: string): any
	return findRivue() or error(`[RivueRemote] {fnName}() needs RivueUI: install it next to RivueRemote`, 0)
end

local function stopWithScope(connection: { Disconnect: (any) -> () })
	local found = findRivue()
	if found and found.getCurrentScope() then
		found.onScopeDispose(function()
			connection:Disconnect()
		end)
	end
end

const MAX_ACTION_LENGTH = 100

export type Config = {
	maxPayloadSize: number?,
	maxPayloadDepth: number?,
	maxRequestsPerSecond: number?,
	maxBytesPerSecond: number?,
	maxConcurrentRequests: number?,
	maxBatchSize: number?,
}

local settings = {
	maxPayloadSize = 20000,
	maxPayloadDepth = 10,
	maxRequestsPerSecond = 60,
	maxBytesPerSecond = 50000,
	maxConcurrentRequests = 10,
	maxBatchSize = 64,
}

--- call it with the same values on the server and the client, from a shared module
local function configure(config: Config)
	local known = settings :: { [string]: number }
	for key, value in config :: any do
		assert(known[key] ~= nil, `[RivueRemote] Unknown setting '{key}'`)
		assert(type(value) == "number" and value >= 0, `[RivueRemote] {key} must be a number of 0 or more`)
		known[key] = value
	end
end

const STATE_SYNC = "__rivueStateSync"
const STATE_EVENT = "__rivueState"

local function devtools(): any
	local found = findRivue()
	local tools = if found then found._devtools else nil
	if tools and (tools.enabled == nil or tools.enabled()) then
		return tools
	end
	return nil
end

local function describe(value: unknown): string
	local t = typeof(value)
	if t == "string" then
		local text = value :: string
		return if #text > 24 then `"{string.sub(text, 1, 21)}..."` else `"{text}"`
	elseif t == "table" then
		local count = 0
		for _ in value :: { [unknown]: unknown } do
			count += 1
		end
		return `table ({count})`
	end
	return tostring(value)
end

--- offline tests use it to run without RivueUI
local function setRivueForTest(value: any)
	rivue = value
	rivueSearched = true
end

context.findRivue = findRivue
context.requireRivue = requireRivue
context.stopWithScope = stopWithScope
context.MAX_ACTION_LENGTH = MAX_ACTION_LENGTH
context.settings = settings
context.configure = configure
context.STATE_SYNC = STATE_SYNC
context.STATE_EVENT = STATE_EVENT
context.devtools = devtools
context.describe = describe
context._setRivueForTest = setRivueForTest

return context
