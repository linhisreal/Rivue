--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local context = require("./context")

local settings = context.settings
local MAX_ACTION_LENGTH = context.MAX_ACTION_LENGTH

local validate = {}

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

-- datatypes are userdata, so NaN hiding inside a Vector3 or CFrame would slip past the number check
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

local function validatePayload(payload: unknown): (boolean, string?, number)
	local size = 0
	local reason: string? = nil
	local maxSize = settings.maxPayloadSize
	local maxDepth = settings.maxPayloadDepth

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

	if not visit(payload, 0) then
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

local function compileString(spec: string): Validator
	local name, range = string.match(spec, "^(%S+)%s*(.*)$")
	assert(name, `[RivueRemote] Empty schema type`)
	local optional = string.sub(name, -1) == "?"
	if optional then
		name = string.sub(name, 1, -2)
	end
	local min, max = parseRange(spec, range or "")
	local test: Validator
	if name == "any" then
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

local compile: (spec: any) -> Validator

local function compileTable(spec: { [any]: any }): Validator
	if #spec == 1 and next(spec, 1) == nil then
		local item = compile(spec[1])
		return function(value)
			if type(value) ~= "table" then
				return false
			end
			local list = value :: { [unknown]: unknown }
			local length = #list
			local count = 0
			for key, entry in list do
				if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > length or not item(entry) then
					return false
				end
				count += 1
			end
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

compile = function(spec: any): Validator
	local kind = type(spec)
	if kind == "string" then
		return compileString(spec)
	elseif kind == "table" then
		return compileTable(spec)
	elseif kind == "function" then
		return spec
	end
	error(`[RivueRemote] Schemas are made of strings, tables and functions, got {kind}`)
end

validate.SAFE_DATATYPES = SAFE_DATATYPES
validate.isFinite = isFinite
validate.validatePayload = validatePayload
validate.sizeOf = sizeOf
validate.checkOutgoing = checkOutgoing
validate.compile = compile

return validate
