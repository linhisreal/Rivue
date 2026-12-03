--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

export type Config = {
	maxPayloadSize: number?,
	maxPayloadDepth: number?,
	maxRequestsPerSecond: number?,
	maxBytesPerSecond: number?,
	maxConcurrentRequests: number?,
	maxBatchSize: number?,
}

const MAX_ACTION_LENGTH = 100
const STATE_SYNC = "__rivueStateSync"

local context = {}

context.MAX_ACTION_LENGTH = MAX_ACTION_LENGTH
context.STATE_SYNC = STATE_SYNC
context.settings = {
	maxPayloadSize = 20000,
	maxPayloadDepth = 10,
	maxRequestsPerSecond = 60,
	maxBytesPerSecond = 50000,
	maxConcurrentRequests = 10,
	maxBatchSize = 64,
}

local rivue: any = nil
local rivueSearched = false

function context.findRivue(): any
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
			-- RivueUI is optional here, so a copy that fails to load is skipped rather than breaking Remote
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

function context.requireRivue(fnName: string): any
	return context.findRivue() or error(`[RivueRemote] {fnName}() needs RivueUI: install it next to RivueRemote`, 0)
end

function context.stopWithScope(connection: { Disconnect: (any) -> () })
	local found = context.findRivue()
	if found and found.getCurrentScope() then
		found.onScopeDispose(function()
			connection:Disconnect()
		end)
	end
end

function context.configure(config: Config)
	local known = context.settings :: { [string]: number }
	for key, value in config :: any do
		assert(known[key] ~= nil, `[RivueRemote] Unknown setting '{key}'`)
		assert(type(value) == "number" and value >= 0, `[RivueRemote] {key} must be a number of 0 or more`)
		known[key] = value
	end
end

function context.devtools(): any
	local found = context.findRivue()
	local tools = if found then found._devtools else nil
	if tools and (tools.enabled == nil or tools.enabled()) then
		return tools
	end
	return nil
end

function context.describe(value: unknown): string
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

function context._setRivueForTest(value: any)
	rivue = value
	rivueSearched = true
end

return context
