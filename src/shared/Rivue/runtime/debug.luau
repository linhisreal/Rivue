--!strict
--!optimize 2
--!native

-- Debug & Development Utilities
-- ==============================
--
-- Unified debugging, logging, and development utilities for the Rivue.
-- Combines performance measurement, pretty-printing, inspection, and assertions.
--
-- @module debug
-- @author Rivue
-- @version 2.0.0
--
-- Public API:
-- -----------
--
-- Logging & Performance:
-- 	debug.enabled: boolean
-- 		--- Global debug flag. Set to true to enable verbose logging.
-- 		--- Automatically set to RunService:IsStudio() by default.
--
-- 	debug.log(component: string, message: string, data: any?)
-- 		--- Logs a debug message for a specific component.
-- 		--- Only logs when debug.enabled is true.
--
-- 	debug.measure(name: string, fn: () -> T) -> T
-- 		--- Measures execution time of a function (only when debug.enabled).
--
-- Pretty Printing & Inspection:
-- 	debug.prettyPrint(value: any, options: PrettyPrintOptions?)
-- 		--- Pretty-prints any value, unwrapping reactive proxies automatically.
-- 		--- Works with nested tables, proxies, and circular references.
--
-- 	debug.inspect(value: any, depth: number?) -> string
-- 		--- Returns a string representation of a value for debugging.
--
-- Assertions & Error Formatting:
-- 	debug.assertInvariant(condition: boolean, message: string)
-- 		--- Asserts an invariant in dev mode. Throws if condition is false.
--
-- 	debug.formatError(component: string, message: string, context: any?) -> string
-- 		--- Creates a formatted error message with context.
--
-- Usage Example:
-- --------------
--
-- 	local debug = require(script.Parent.debug)
--
-- 	-- Logging & Performance
-- 	debug.enabled = true
-- 	debug.log("Scheduler", "Flushing micro queue", { jobCount = 5 })
-- 	local result = debug.measure("FlushMicro", function() return 42 end)
--
-- 	-- Pretty Printing
-- 	local state = Rivue.reactive({ user = { name = "Alice" } })
-- 	debug.prettyPrint(state)
-- 	print(debug.inspect(state, 2))
--
-- 	-- Assertions
-- 	debug.assertInvariant(state.user.name == "Alice", "Name must be Alice")

local RunService = game:GetService("RunService")

local debug = {}

type PrettyPrintOptions = {
	indent: number?,
	maxDepth: number?,
	unwrapProxies: boolean?,
}

-- Internal reference to toRaw function (set by main.luau to avoid circular dependency)
debug._toRaw = nil :: ((any) -> any)?

-- Automatically enable debug mode in Studio, disable in published games
debug.enabled = RunService and RunService:IsStudio() or false

-- =============================================================================
-- LOGGING & PERFORMANCE
-- =============================================================================

--- Logs a debug message for a specific component
--- Only logs when debug.enabled is true
--- @param component string -- Component name (e.g., "Scheduler", "Reactivity")
--- @param message string -- Debug message
--- @param data any? -- Optional additional data to log
function debug.log(component: string, message: string, data: any?)
	if not debug.enabled then
		return
	end

	local prefix = "[Rivue:DEBUG:" .. component .. "] "

	if data ~= nil then
		print(prefix .. message, data)
	else
		print(prefix .. message)
	end
end

--- Measures execution time of a function (only when debug.enabled)
--- Logs the duration automatically
--- @param name string -- Name for the measurement
--- @param fn () -> T -- Function to measure
--- @return ...any -- Return values of fn
function debug.measure(name: string, fn: (...any) -> ...any): ...any
	if not debug.enabled then
		return fn()
	end

	local startTime = os.clock()
	local results = table.pack(fn())
	local duration = (os.clock() - startTime) * 1000 -- Convert to milliseconds

	debug.log("Performance", name .. " took " .. string.format("%.3f", duration) .. "ms")

	return table.unpack(results, 1, results.n)
end

