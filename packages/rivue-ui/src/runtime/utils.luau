--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

export type RafHandle = { stop: () -> () }
export type DebouncedHandle = { cancel: () -> () }
export type Profiler = {
	active: boolean,
	records: { [string]: number },
	start: (self: Profiler, name: string) -> (),
	stop: (self: Profiler, name: string) -> number?,
}

local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local debugModule = require("./debug")

local utils = {}

local pack: (...any) -> { n: number, [number]: any } = table.pack :: any

--- ms values below 1 are read as seconds
local function toMilliseconds(ms: number): number
	return if ms > 0 and ms < 1 then ms * 1000 else ms
end

function utils.debounce<A...>(fn: (A...) -> (), ms: number): (A...) -> DebouncedHandle
	local delayMs = toMilliseconds(ms)
	local timer: thread? = nil

	local function cancel()
		if timer then
			pcall(task.cancel, timer)
			timer = nil
		end
	end
	local handle: DebouncedHandle = table.freeze({ cancel = cancel }) :: any

	-- each call restarts the timer, so only the last call of a burst runs, delayMs after it
	return function(...: A...): DebouncedHandle
		local args = pack(...)
		cancel()
		timer = task.delay(delayMs / 1000, function()
			timer = nil
			debugModule.safeCall("debounced function", fn :: (...any) -> (), table.unpack(args, 1, args.n))
		end)
		return handle
	end
end

--- runs at most once per interval, and the last call in an interval runs at its end
function utils.throttle<A...>(fn: (A...) -> (), ms: number): (A...) -> ()
	local intervalMs = toMilliseconds(ms)
	local last = -math.huge
	local scheduled = false
	local pendingArgs: { n: number, [number]: any }? = nil
	return function(...: A...)
		local now = os.clock() * 1000
		if now - last >= intervalMs then
			last = now
			debugModule.safeCall("throttled function", fn, ...)
			return
		end
		-- with a 100 ms interval, calls at 0, 30 and 60 ms run fn at 0 and again at 100 with the
		-- arguments from 60
		pendingArgs = pack(...)
		if not scheduled then
			scheduled = true
			task.delay((intervalMs - (now - last)) / 1000, function()
				scheduled = false
				last = os.clock() * 1000
				local args = pendingArgs
				pendingArgs = nil
				if args then
					debugModule.safeCall("throttled function", fn :: (...any) -> (), table.unpack(args, 1, args.n))
				end
			end)
		end
	end
end

function utils.nextTick(fn: () -> ()): ()
	task.defer(fn)
end

function utils.nextFrame(fn: () -> ()): ()
	RunService.Heartbeat:Once(function()
		debugModule.safeCall("nextFrame callback", fn)
	end)
end

function utils.useRaf(fn: (dt: number) -> ()): RafHandle
	if debugModule.enabled then
		debugModule.log("Utils", "Starting PreRender RAF")
	end
	local signal = if RunService:IsClient() then RunService.PreRender else RunService.Heartbeat
	local conn: RBXScriptConnection? = signal:Connect(function(dt: number)
		debugModule.safeCall("useRaf callback", fn, dt)
	end)
	return {
		stop = function()
			if conn then
				conn:Disconnect()
				conn = nil
			end
		end,
	}
end

--- returns "" if filtering fails, so unfiltered text is never shown
function utils.filterForClient(player: Player, str: string): string
	-- text one player wrote and others see must go through filtering first
	-- (https://create.roblox.com/docs/ui/text-filtering); both calls yield and can fail
	local ok, result =
		pcall(TextService.FilterStringAsync, TextService, str, player.UserId, Enum.TextFilterContext.PrivateChat)
	if not ok then
		return ""
	end
	local filterResult = result :: TextFilterResult
	local ok2, filtered = pcall(filterResult.GetNonChatStringForBroadcastAsync, filterResult)
	return if ok2 then filtered else ""
end

local profiler: Profiler = {
	active = false,
	records = {},
	start = function(self: Profiler, name: string): ()
		self.active = true
		self.records[name] = os.clock()
	end,
	stop = function(self: Profiler, name: string): number?
		local startedAt = self.records[name]
		if startedAt then
			local elapsed = os.clock() - startedAt
			self.records[name] = elapsed
			return elapsed
		end
		return nil
	end,
}
utils.profiler = profiler

--- ipairs() skips proxies, so this iterates a reactive array and tracks it
function utils.iterArray<T>(array: { T }): () -> (number?, T?)
	local i = 0
	return function(): (number?, T?)
		i += 1
		local value = array[i]
		if value ~= nil then
			return i, value
		end
		return nil, nil
	end
end

function utils.shallowEqual(a: unknown, b: unknown): boolean
	if a == b then
		return true
	end

	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end

	local ta = a :: { [unknown]: unknown }
	local tb = b :: { [unknown]: unknown }
	local keysA = 0
	for key, value in ta do
		keysA += 1
		if tb[key] ~= value then
			return false
		end
	end

	local keysB = 0
	for _ in tb do
		keysB += 1
	end

	return keysA == keysB
end

return utils
