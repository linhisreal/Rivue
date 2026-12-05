--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local context = require("./context")

local settings = context.settings
local MAX_ACTION_LENGTH = context.MAX_ACTION_LENGTH

const SAFE_DATATYPES: { [string]: boolean } = table.freeze({
	Vector2 = true,
	Vector3 = true,
	CFrame = true,
	Color3 = true,
	UDim = true,
	UDim2 = true,
	EnumItem = true,
	Instance = true,
	BrickColor = true,
	NumberRange = true,
	Rect = true,
	DateTime = true,
}) :: any

local function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

--- datatypes are userdata, so NaN hiding inside a Vector3 or CFrame would slip past the number check
local function finiteComponents(value: any, kind: string): boolean
	local parts: { number }
	if kind == "Vector2" then
		parts = { value.X, value.Y }
	elseif kind == "Vector3" then
		parts = { value.X, value.Y, value.Z }
	elseif kind == "CFrame" then
		parts = { value:GetComponents() }
	elseif kind == "Color3" then
		parts = { value.R, value.G, value.B }
	elseif kind == "UDim" then
		parts = { value.Scale, value.Offset }
	elseif kind == "UDim2" then
		parts = { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
	elseif kind == "NumberRange" then
		parts = { value.Min, value.Max }
	elseif kind == "Rect" then
		parts = { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
	else
		return true
	end
	for _, n in parts do
		if not isFinite(n) then
			return false
		end
	end
	return true
end

local function validatePayload(payload: unknown, startDepth: number?): (boolean, string?, number)
	local size = 0
	local reason: string? = nil
	local maxSize = settings.maxPayloadSize
	local maxDepth = settings.maxPayloadDepth

	-- size is a rough cost, not the wire bytes:
	--   string = #s + 2, number/boolean/nil = 8, table = 2 + its keys and values, datatype = 16
	local function visit(val: unknown, depth: number): boolean
		if depth > maxDepth then
			reason = "payload_too_deep"
			return false
		end
		local t = typeof(val)
		if t == "string" then
			size += #(val :: string) + 2
		elseif t == "number" then
			if not isFinite(val :: number) then
				reason = "payload_bad_number"
				return false
			end
			size += 8
		elseif t == "boolean" or t == "nil" then
			size += 8
		elseif t == "table" then
			size += 2
			for k, v in val :: { [unknown]: unknown } do
				if not visit(k, depth + 1) or not visit(v, depth + 1) then
					return false
				end
			end
		elseif SAFE_DATATYPES[t] then
			if not finiteComponents(val, t) then
				reason = "payload_bad_number"
				return false
			end
			size += 16
		else
			reason = "payload_unsafe_type"
			return false
		end
		if size > maxSize then
			reason = "payload_too_large"
			return false
		end
		return true
	end

	if not visit(payload, startDepth or 0) then
		return false, reason, size
	end
	return true, nil, size
end

local function sizeOf(payload: unknown): number
	local _, _, size = validatePayload(payload)
	return size
end

local function checkOutgoing(actionName: unknown, payload: unknown): string?
	if type(actionName) ~= "string" or #actionName == 0 or #actionName > MAX_ACTION_LENGTH then
		return "invalid_action_name"
	end
	local valid, validErr = validatePayload(payload)
	return if valid then nil else validErr
end

type Validator = (value: unknown) -> boolean

local function parseRange(spec: string, range: string): (number, number)
	if range == "" then
		return -math.huge, math.huge
	end
	local low, high = string.match(range, "^(%-?[%d%.]*)%.%.(%-?[%d%.]*)$")
	local min, max = tonumber(low), tonumber(high)
	assert(low ~= nil and (low == "" or min) and (high == "" or max), `[RivueRemote] Bad range in schema '{spec}'`)
	return min or -math.huge, max or math.huge
end

export type ParsedSpec = { name: string, optional: boolean, min: number, max: number, step: number? }

--- spec  ::= name ["?"] [range] ["step" n]
--- range ::= [min] ".." [max]
--- e.g. "integer 1..100", "string ..32", "Vector3? -500..500", "number -10..10 step 0.5"
--- a missing end of the range means -inf or +inf; a step needs both ends
local function parseSpec(spec: string): ParsedSpec
	local name, rest = string.match(spec, "^(%S+)%s*(.*)$")
	assert(name, "[RivueRemote] Empty schema type")
	local optional = string.sub(name, -1) == "?"
	if optional then
		name = string.sub(name, 1, -2)
	end
	local range, stepText = string.match(rest or "", "^(.-)%s*step%s+(%S+)$")
	local step = if stepText then tonumber(stepText) else nil
	assert(stepText == nil or (step and step > 0), `[RivueRemote] Bad step in schema '{spec}'`)
	local min, max = parseRange(spec, if stepText then range or "" else rest or "")
	assert(step == nil or (min > -math.huge and max < math.huge), `[RivueRemote] A step needs a range in '{spec}'`)
	return { name = name, optional = optional, min = min, max = max, step = step }
end

local function inRange(n: number, min: number, max: number): boolean
	return n >= min and n <= max
end

--- "Part in Workspace.Map" -> "Part", { "Workspace", "Map" }; the first segment is a service name
local function parseLocation(spec: string): (string, { string }?)
	local typePart, path = string.match(spec, "^(.-)%s+in%s+(%S+)$")
	if not typePart then
		return spec, nil
	end
	return typePart, string.split(path :: string, ".")
end

local function resolvePath(path: { string }): Instance?
	-- GetService throws for a name that isn't a service
	local ok, node = pcall(game.GetService, game, path[1])
	if not ok then
		return nil
	end
	local current: Instance? = node
	for i = 2, #path do
		current = if current then current:FindFirstChild(path[i]) else nil
	end
	return current
end

local insideSpecs: { [Validator]: { ancestor: Instance?, path: { string }?, className: string? } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any

--- places created after the schema still match, because the ancestor is looked up on every check
local function instanceTest(className: string?, ancestor: Instance?, path: { string }?): Validator
	return function(value)
		if typeof(value) ~= "Instance" then
			return false
		end
		local instance = value :: Instance
		if className and not instance:IsA(className) then
			return false
		end
		local root = if path then resolvePath(path) else ancestor
		return root ~= nil and instance:IsDescendantOf(root)
	end
end

local function inside(ancestor: Instance, className: string?): Validator
	local test = instanceTest(className, ancestor, nil)
	insideSpecs[test] = { ancestor = ancestor, className = className }
	return test
end

local function compileString(spec: string): Validator
	local typePart, path = parseLocation(spec)
	if path then
		local className = string.gsub(typePart, "%?$", "")
		local test = instanceTest(className, nil, path)
		insideSpecs[test] = { path = path, className = className }
		if string.sub(typePart, -1) == "?" then
			return function(value)
				return value == nil or test(value)
			end
		end
		return test
	end
	-- step only changes how the codec packs the number; the check here is the range alone
	local parsed = parseSpec(spec)
	local name, optional, min, max = parsed.name, parsed.optional, parsed.min, parsed.max
	local test: Validator
	if string.find(name, "|", 1, true) then
		local choices = {}
		for _, choice in string.split(name, "|") do
			choices[choice] = true
		end
		test = function(value)
			return type(value) == "string" and choices[value] == true
		end
	elseif name == "Vector3" or name == "Vector2" then
		local hasZ = name == "Vector3"
		test = function(value)
			if typeof(value) ~= name then
				return false
			end
			local v = value :: any
			return inRange(v.X, min, max) and inRange(v.Y, min, max) and (not hasZ or inRange(v.Z, min, max))
		end
	elseif name == "CFrame" then
		test = function(value)
			if typeof(value) ~= "CFrame" then
				return false
			end
			local p = (value :: CFrame).Position
			return inRange(p.X, min, max) and inRange(p.Y, min, max) and inRange(p.Z, min, max)
		end
	elseif name == "any" then
		test = function(value)
			return value ~= nil
		end
	elseif name == "string" then
		test = function(value)
			return type(value) == "string" and #value >= min and #value <= max
		end
	elseif name == "number" then
		test = function(value)
			return type(value) == "number" and value >= min and value <= max
		end
	elseif name == "integer" then
		test = function(value)
			return type(value) == "number" and value % 1 == 0 and value >= min and value <= max
		end
	elseif name == "boolean" then
		test = function(value)
			return type(value) == "boolean"
		end
	elseif SAFE_DATATYPES[name] then
		test = function(value)
			return typeof(value) == name
		end
	else
		test = function(value)
			return typeof(value) == "Instance" and (value :: Instance):IsA(name)
		end
	end
	if optional then
		return function(value)
			return value == nil or test(value)
		end
	end
	return test
end

local function isListSpec(spec: { [any]: any }): boolean
	if spec[1] == nil then
		return false
	end
	for key, value in spec do
		if key ~= 1 and not (key == "max" and type(value) == "number") then
			return false
		end
	end
	return true
end

local compile: (spec: any) -> Validator

local function compileTable(spec: { [any]: any }): Validator
	if isListSpec(spec) then
		local item = compile(spec[1])
		local maxLength = spec.max or math.huge
		return function(value)
			if type(value) ~= "table" then
				return false
			end
			local list = value :: { [unknown]: unknown }
			local length = #list
			if length > maxLength then
				return false
			end
			local count = 0
			for key, entry in list do
				if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > length or not item(entry) then
					return false
				end
				count += 1
			end
			-- keys must be exactly 1..#list, so a hole or an extra key fails
			return count == length
		end
	end
	local fields: { [string]: Validator } = {}
	for key, fieldSpec in spec do
		assert(type(key) == "string", "[RivueRemote] Schema tables are either { spec } or string keys")
		fields[key] = compile(fieldSpec)
	end
	return function(value)
		if type(value) ~= "table" then
			return false
		end
		-- unknown keys fail too, so a client can't smuggle extra fields past the schema
		for key in value :: { [unknown]: unknown } do
			if type(key) ~= "string" or fields[key] == nil then
				return false
			end
		end
		for key, field in fields do
			if not field((value :: any)[key]) then
				return false
			end
		end
		return true
	end
end

function compile(spec: any): Validator
	local kind = type(spec)
	if kind == "string" then
		return compileString(spec)
	elseif kind == "table" then
		return compileTable(spec)
	elseif kind == "function" then
		return spec
	end
	error(`[RivueRemote] Schemas are made of strings, tables and functions, got {kind}`, 0)
end

return {
	SAFE_DATATYPES = SAFE_DATATYPES,
	validatePayload = validatePayload,
	sizeOf = sizeOf,
	checkOutgoing = checkOutgoing,
	parseSpec = parseSpec,
	parseLocation = parseLocation,
	insideSpecs = insideSpecs,
	inside = inside,
	isListSpec = isListSpec,
	compile = compile,
}
