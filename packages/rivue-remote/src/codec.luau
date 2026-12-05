--!strict
--!optimize 2
--!native
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local validate = require("./validate")

const MALFORMED = "malformed"
const MISSING_INSTANCE = "missing_instance"
const OUT_OF_RANGE = "out_of_range"
const INVALID = "invalid"
const DEFAULT_MAX_LENGTH = 256
const ROTATION_SCALE = 32767 * math.sqrt(2)
const WIDE_ROTATION_SCALE = 65535 * math.sqrt(2)
-- the flat packer's steps, STEP_SIZE slots each: [kind][key][byte offset][bit scale][a][b][c]
--   1 write    a = the field's FixedWrite
--   2 integer  a, b = min, max; c = raw writer, or false for an f64
--   3 boolean  no extra slots; true adds the bit scale to the flags
--   4 choice   a = choice -> index map
--   5 struct   offset 0, scale 1; a = the inner steps, b = its fields
--   6 CFrame   a = axis layout { min, max, step, step count, raw writer, width },
--              b = the scale of a wide rotation's 3 low bits, or false
const STEP_WRITE = 1
const STEP_INTEGER = 2
const STEP_BOOLEAN = 3
const STEP_CHOICE = 4
const STEP_STRUCT = 5
const STEP_CFRAME = 6
const STEP_SIZE = 7

type WriterFields = { buf: buffer, len: number, values: { any }, instances: { any } }
type ReaderFields = {
	buf: buffer,
	at: number,
	limit: number,
	values: { any },
	valueAt: number,
	instances: { any },
	instanceAt: number,
}

local Writer = {}
Writer.__index = Writer
local Reader = {}
Reader.__index = Reader

export type Writer = typeof(setmetatable({} :: WriterFields, Writer))
export type Reader = typeof(setmetatable({} :: ReaderFields, Reader))

local function ensure(w: Writer, size: number)
	local needed = w.len + size
	local capacity = buffer.len(w.buf)
	if needed <= capacity then
		return
	end
	local grown = buffer.create(math.max(capacity * 2, needed))
	buffer.copy(grown, 0, w.buf, 0, w.len)
	w.buf = grown
end

function Writer.u8(w: Writer, n: number)
	ensure(w, 1)
	buffer.writeu8(w.buf, w.len, n)
	w.len += 1
end

function Writer.u16(w: Writer, n: number)
	ensure(w, 2)
	buffer.writeu16(w.buf, w.len, n)
	w.len += 2
end

function Writer.u24(w: Writer, n: number)
	ensure(w, 3)
	buffer.writeu16(w.buf, w.len, n % 65536)
	buffer.writeu8(w.buf, w.len + 2, n // 65536)
	w.len += 3
end

function Writer.u32(w: Writer, n: number)
	ensure(w, 4)
	buffer.writeu32(w.buf, w.len, n)
	w.len += 4
end

function Writer.i16(w: Writer, n: number)
	ensure(w, 2)
	buffer.writei16(w.buf, w.len, n)
	w.len += 2
end

function Writer.f32(w: Writer, n: number)
	ensure(w, 4)
	buffer.writef32(w.buf, w.len, n)
	w.len += 4
end

function Writer.f64(w: Writer, n: number)
	ensure(w, 8)
	buffer.writef64(w.buf, w.len, n)
	w.len += 8
end

--- LEB128-style varint (https://en.wikipedia.org/wiki/Variable-length_quantity), 7 bits a byte:
---   127 -> 7F    128 -> 80 01    300 -> AC 02
function Writer.varint(w: Writer, n: number)
	while n >= 128 do
		Writer.u8(w, n % 128 + 128)
		n //= 128
	end
	Writer.u8(w, n)
end

function Writer.bytes(w: Writer, s: string)
	ensure(w, #s)
	buffer.writestring(w.buf, w.len, s)
	w.len += #s
end

function Writer.reserve(w: Writer, count: number): number
	ensure(w, count)
	local at = w.len
	buffer.fill(w.buf, at, 0, count)
	w.len += count
	return at
end

--- side arrays can't hold nil or bare Instances: a missing item cuts off everything after it
function Writer.valueSlot(w: Writer, value: any)
	if value == nil then
		Writer.u8(w, 0)
	elseif typeof(value) == "Instance" then
		Writer.u8(w, 2)
		table.insert(w.values, { value })
	else
		Writer.u8(w, 1)
		table.insert(w.values, value)
	end
end

--- no index goes in the buffer: Instances are read back in the order they were written
function Writer.instance(w: Writer, instance: Instance)
	table.insert(w.instances, { instance })
end

--- remotes send the whole buffer, spare capacity included
function Writer.finish(w: Writer): buffer
	local out = buffer.create(w.len)
	buffer.copy(out, 0, w.buf, 0, w.len)
	return out
end

function Writer.reset(w: Writer)
	w.len = 0
	table.clear(w.values)
	table.clear(w.instances)
end

--- undoes a half-written entry, side arrays included
function Writer.rewind(w: Writer, len: number, valueCount: number, instanceCount: number)
	w.len = len
	for i = #w.values, valueCount + 1, -1 do
		w.values[i] = nil
	end
	for i = #w.instances, instanceCount + 1, -1 do
		w.instances[i] = nil
	end
end

local function writer(): Writer
	return setmetatable({ buf = buffer.create(64), len = 0, values = {}, instances = {} } :: WriterFields, Writer)
end

local function need(r: Reader, size: number)
	if r.at + size > r.limit then
		error(MALFORMED, 0)
	end
end

function Reader.u8(r: Reader): number
	need(r, 1)
	local n = buffer.readu8(r.buf, r.at)
	r.at += 1
	return n
end

function Reader.u16(r: Reader): number
	need(r, 2)
	local n = buffer.readu16(r.buf, r.at)
	r.at += 2
	return n
end

function Reader.u24(r: Reader): number
	need(r, 3)
	local n = buffer.readu16(r.buf, r.at) + buffer.readu8(r.buf, r.at + 2) * 65536
	r.at += 3
	return n
end

function Reader.u32(r: Reader): number
	need(r, 4)
	local n = buffer.readu32(r.buf, r.at)
	r.at += 4
	return n
end

function Reader.i16(r: Reader): number
	need(r, 2)
	local n = buffer.readi16(r.buf, r.at)
	r.at += 2
	return n
end

local function finiteOrMalformed(n: number): number
	if n ~= n or n == math.huge or n == -math.huge then
		error(MALFORMED, 0)
	end
	return n
end

function Reader.f32(r: Reader): number
	need(r, 4)
	local n = buffer.readf32(r.buf, r.at)
	r.at += 4
	return finiteOrMalformed(n)
end

function Reader.f64(r: Reader): number
	need(r, 8)
	local n = buffer.readf64(r.buf, r.at)
	r.at += 8
	return finiteOrMalformed(n)
end

function Reader.varint(r: Reader): number
	local result, scale = 0, 1
	for _ = 1, 5 do
		local byte = Reader.u8(r)
		result += (byte % 128) * scale
		if byte < 128 then
			return result
		end
		scale *= 128
	end
	error(MALFORMED, 0)
end

function Reader.string(r: Reader, length: number): string
	need(r, length)
	local s = buffer.readstring(r.buf, r.at, length)
	r.at += length
	return s
end

function Reader.nextValue(r: Reader): any
	r.valueAt += 1
	if r.valueAt > #r.values then
		error(MALFORMED, 0)
	end
	return r.values[r.valueAt]
end

function Reader.valueSlot(r: Reader): any
	local tag = Reader.u8(r)
	if tag == 0 then
		return nil
	elseif tag == 1 then
		return Reader.nextValue(r)
	elseif tag == 2 then
		local wrapped = Reader.nextValue(r)
		if type(wrapped) ~= "table" then
			error(MALFORMED, 0)
		end
		return wrapped[1]
	end
	error(MALFORMED, 0)
end

--- an Instance that didn't replicate to this side comes back as nil
function Reader.instance(r: Reader): Instance?
	r.instanceAt += 1
	local wrapped = r.instances[r.instanceAt]
	if type(wrapped) ~= "table" then
		error(MALFORMED, 0)
	end
	local instance = wrapped[1]
	if instance ~= nil and typeof(instance) ~= "Instance" then
		error(MALFORMED, 0)
	end
	return instance
end

function Reader.done(r: Reader): boolean
	return r.at >= r.limit
end

local function reader(buf: buffer, values: { any }?, instances: { any }?, at: number?, limit: number?): Reader
	return setmetatable(
		{
			buf = buf,
			at = at or 0,
			limit = limit or buffer.len(buf),
			values = values or {},
			valueAt = 0,
			instances = instances or {},
			instanceAt = 0,
		} :: ReaderFields,
		Reader
	)
end

-- # flag bits
--
-- a scoped value is its flag bytes, then its fields' bytes:
--   [flag bytes, ceil(bits / 8)][fields...]
-- bit k sits in flag byte k // 8 at bit k % 8; a boolean takes 1 bit, an optional 1 for present,
-- a CFrame 2 for which quaternion part was left out, and a wide rotation 3 more after all of those
type PackScope = { w: Writer, flagAt: number, bit: number }
type UnpackScope = { r: Reader, flagAt: number, bit: number }

--- writes a value whose encoded size never changes, into room the caller already made; returns an error or the
--- value of the node's flag bits (a wide rotation adds its 3 low bits above its own 2, as low * 4)
type FixedWrite = (b: buffer, at: number, value: any) -> (string?, number)

type Node = {
	bits: number,
	isInstance: boolean?,
	size: number?,
	write: FixedWrite?,
	inline: { any }?,
	fields: { [string]: Node }?,
	keys: { string }?,
	nodes: { Node }?,
	inner: Node?,
	rotation: boolean?,
	--- scope bit where a wide rotation keeps its 3 low bits; nil for a 16-bit rotation
	wideAt: number?,
	pack: (scope: PackScope, value: any) -> string?,
	unpack: (scope: UnpackScope) -> any,
}

local function setBit(scope: PackScope, on: boolean)
	local bit = scope.bit
	if on then
		local buf = scope.w.buf
		local at = scope.flagAt + bit // 8
		buffer.writeu8(buf, at, bit32.bor(buffer.readu8(buf, at), bit32.lshift(1, bit % 8)))
	end
	scope.bit = bit + 1
end

local function setBits(scope: PackScope, value: number, count: number)
	for _ = 1, count do
		if value % 2 == 1 then
			local at = scope.flagAt + scope.bit // 8
			buffer.writeu8(scope.w.buf, at, bit32.bor(buffer.readu8(scope.w.buf, at), bit32.lshift(1, scope.bit % 8)))
		end
		value //= 2
		scope.bit += 1
	end
end

local function getBits(scope: UnpackScope, count: number): number
	local value = 0
	for i = 0, count - 1 do
		local byte = buffer.readu8(scope.r.buf, scope.flagAt + scope.bit // 8)
		if bit32.extract(byte, scope.bit % 8) == 1 then
			value += 2 ^ i
		end
		scope.bit += 1
	end
	return value
end

local function setBitsAt(scope: PackScope, bit: number, value: number, count: number)
	local saved = scope.bit
	scope.bit = bit
	setBits(scope, value, count)
	scope.bit = saved
end

local function getBitsAt(scope: UnpackScope, bit: number, count: number): number
	local saved = scope.bit
	scope.bit = bit
	local value = getBits(scope, count)
	scope.bit = saved
	return value
end

local function packWith(size: number, bits: number, write: FixedWrite): (scope: PackScope, value: any) -> string?
	return function(scope: PackScope, value: any): string?
		local w = scope.w
		ensure(w, size)
		local err, flags = write(w.buf, w.len, value)
		if err then
			return err
		end
		w.len += size
		if bits > 0 then
			setBits(scope, flags, bits)
		end
		return nil
	end
end

local function bytesFor(largest: number): number?
	if largest <= 0xFF then
		return 1
	elseif largest <= 0xFFFF then
		return 2
	elseif largest <= 0xFFFFFF then
		return 3
	elseif largest <= 0xFFFFFFFF then
		return 4
	end
	return nil
end

local readers: { (Reader) -> number } = { Reader.u8, Reader.u16, Reader.u24, Reader.u32 }

local function writeu24(b: buffer, at: number, n: number)
	buffer.writeu16(b, at, n % 65536)
	buffer.writeu8(b, at + 2, n // 65536)
end

local rawWriters: { (buffer, number, number) -> () } = { buffer.writeu8, buffer.writeu16, writeu24, buffer.writeu32 }

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

type AxisPut = (b: buffer, at: number, value: number) -> boolean

--- writes one axis the same way axisNode does, into room the caller already made
-- an axis is the step index when there's a step, else an f32: "Vector3 -4096..4096 step 0.01"
-- has 819200 steps, so 3 bytes an axis and 9 for the vector instead of 12
--- the third result is the same layout as plain values for the flat packer: min, max, step, step count, raw writer,
--- width (the step ones are false for an f32)
local function axisPutter(min: number, max: number, step: number?): (number?, AxisPut?, { any }?)
	if not step then
		return 4,
			function(b, at, value)
				if value ~= value or value < min or value > max or value == math.huge or value == -math.huge then
					return false
				end
				buffer.writef32(b, at, value)
				return true
			end,
			{ min, max, false, false, false, 4 } :: { any }
	end
	local steps = math.ceil((max - min) / step - 1e-9)
	local width = bytesFor(steps)
	if not width then
		return nil, nil, nil
	end
	local put = rawWriters[width]
	return width,
		function(b, at, value)
			if value ~= value or value < min or value > max or value == math.huge or value == -math.huge then
				return false
			end
			put(b, at, math.min(math.round((value - min) / step), steps))
			return true
		end,
		{ min, max, step, steps, put, width } :: { any }
end

--- packs value - min in the fewest bytes that hold max - min: "integer 0..255" is one u8,
--- "integer 1..999" a u16; a range open on either side is a full f64
local function integerNode(min: number, max: number): Node
	local width = if min > -math.huge and max < math.huge then bytesFor(max - min) else nil
	local put = if width then rawWriters[width] else nil
	local read = if width then readers[width] else nil
	local function write(b: buffer, at: number, value: any): (string?, number)
		if type(value) ~= "number" then
			return INVALID, 0
		elseif not isFiniteNumber(value) or value % 1 ~= 0 or value < min or value > max then
			return OUT_OF_RANGE, 0
		end
		if put then
			put(b, at, value - min)
		else
			buffer.writef64(b, at, value)
		end
		return nil, 0
	end
	local size = width or 8
	return {
		bits = 0,
		size = size,
		write = write,
		inline = { STEP_INTEGER, min, max, put or false } :: { any },
		pack = packWith(size, 0, write),
		unpack = function(scope)
			local value = if read then read(scope.r) + min else Reader.f64(scope.r)
			if value % 1 ~= 0 or value < min or value > max then
				error(MALFORMED, 0)
			end
			return value
		end,
	}
end

--- a stepped value comes back within half a step
local function numberNode(min: number, max: number, step: number?): Node
	local steps = if step then math.ceil((max - min) / step - 1e-9) else nil
	local width = if steps then bytesFor(steps) else nil
	local put = if width then rawWriters[width] else nil
	local read = if width then readers[width] else nil
	local function write(b: buffer, at: number, value: any): (string?, number)
		if type(value) ~= "number" then
			return INVALID, 0
		elseif not isFiniteNumber(value) or value < min or value > max then
			return OUT_OF_RANGE, 0
		end
		if put and step then
			put(b, at, math.min(math.round((value - min) / step), steps :: number))
		else
			buffer.writef64(b, at, value)
		end
		return nil, 0
	end
	local size = width or 8
	return {
		bits = 0,
		size = size,
		write = write,
		pack = packWith(size, 0, write),
		unpack = function(scope)
			if read and step then
				local index = read(scope.r)
				if index > (steps :: number) then
					error(MALFORMED, 0)
				end
				return math.clamp(min + index * step, min, max)
			end
			local value = Reader.f64(scope.r)
			if value < min or value > max then
				error(MALFORMED, 0)
			end
			return value
		end,
	}
end

local function axisNode(min: number, max: number, step: number?): Node
	if step then
		return numberNode(min, max, step)
	end
	return {
		bits = 0,
		pack = function(scope, value)
			if not isFiniteNumber(value) or value < min or value > max then
				return OUT_OF_RANGE
			end
			Writer.f32(scope.w, value)
			return nil
		end,
		unpack = function(scope)
			local value = Reader.f32(scope.r)
			if value < min or value > max then
				error(MALFORMED, 0)
			end
			return value
		end,
	}
end

local function writeBoolean(_b: buffer, _at: number, value: any): (string?, number)
	if type(value) ~= "boolean" then
		return INVALID, 0
	end
	return nil, if value then 1 else 0
end

local booleanNode: Node = {
	bits = 1,
	size = 0,
	write = writeBoolean,
	inline = { STEP_BOOLEAN } :: { any },
	pack = function(scope, value)
		if type(value) ~= "boolean" then
			return INVALID
		end
		setBit(scope, value)
		return nil
	end,
	unpack = function(scope)
		return getBits(scope, 1) == 1
	end,
}

--- [u8 length] when max is 255 or less, else [u16 length], then the bytes; max is capped at 65535
local function stringNode(min: number, max: number): Node
	local longest = math.min(max, 0xFFFF)
	local shortest = math.max(min, 0)
	local wide = longest > 0xFF
	return {
		bits = 0,
		pack = function(scope, value)
			if type(value) ~= "string" then
				return INVALID
			elseif #value < shortest or #value > longest then
				return OUT_OF_RANGE
			end
			if wide then
				Writer.u16(scope.w, #value)
			else
				Writer.u8(scope.w, #value)
			end
			Writer.bytes(scope.w, value)
			return nil
		end,
		unpack = function(scope)
			local length = if wide then Reader.u16(scope.r) else Reader.u8(scope.r)
			if length < shortest or length > longest then
				error(MALFORMED, 0)
			end
			return Reader.string(scope.r, length)
		end,
	}
end

--- one byte, the 1-based position in the list: "low|mid|high" packs "mid" as 2
local function choiceNode(spec: string, list: { string }): Node
	assert(#list <= 255, `[RivueRemote] At most 255 choices in '{spec}'`)
	local indexOf = {}
	for i, choice in list do
		indexOf[choice] = i
	end
	local function write(b: buffer, at: number, value: any): (string?, number)
		if type(value) ~= "string" then
			return INVALID, 0
		end
		local index = indexOf[value]
		if not index then
			return OUT_OF_RANGE, 0
		end
		buffer.writeu8(b, at, index)
		return nil, 0
	end
	return {
		bits = 0,
		size = 1,
		write = write,
		inline = { STEP_CHOICE, indexOf } :: { any },
		pack = packWith(1, 0, write),
		unpack = function(scope)
			return list[Reader.u8(scope.r)] or error(MALFORMED, 0)
		end,
	}
end

local function vectorNode(kind: string, axis: Node, axisBytes: number?, put: AxisPut?): Node
	local hasZ = kind == "Vector3"
	local pack: (scope: PackScope, value: any) -> string?
	local size: number? = nil
	local write: FixedWrite? = nil
	if axisBytes and put then
		size = axisBytes * (if hasZ then 3 else 2)
		local function writeVector(b: buffer, at: number, value: any): (string?, number)
			if typeof(value) ~= kind then
				return INVALID, 0
			end
			if not put(b, at, value.X) or not put(b, at + axisBytes, value.Y) then
				return OUT_OF_RANGE, 0
			end
			if hasZ and not put(b, at + axisBytes * 2, value.Z) then
				return OUT_OF_RANGE, 0
			end
			return nil, 0
		end
		write = writeVector
		pack = packWith(size :: number, 0, writeVector)
	else
		pack = function(scope: PackScope, value: any): string?
			if typeof(value) ~= kind then
				return INVALID
			end
			return axis.pack(scope, value.X)
				or axis.pack(scope, value.Y)
				or (if hasZ then axis.pack(scope, value.Z) else nil)
		end
	end
	return {
		bits = 0,
		size = size,
		write = write,
		pack = pack,
		unpack = function(scope)
			local x, y = axis.unpack(scope), axis.unpack(scope)
			if hasZ then
				return Vector3.new(x, y, axis.unpack(scope))
			end
			return Vector2.new(x, y)
		end,
	}
end

--- read from the rotation matrix, which has no special cases at zero or half-turn rotations
--- (https://en.wikipedia.org/wiki/Rotation_matrix#Quaternion); the branch on the largest diagonal
--- term (Shepperd's method) keeps the divisor s away from zero
local function quaternionOf(
	r00: number,
	r01: number,
	r02: number,
	r10: number,
	r11: number,
	r12: number,
	r20: number,
	r21: number,
	r22: number
): (number, number, number, number)
	local trace = r00 + r11 + r22
	if trace > 0 then
		local s = math.sqrt(trace + 1) * 2
		return (r21 - r12) / s, (r02 - r20) / s, (r10 - r01) / s, s / 4
	elseif r00 > r11 and r00 > r22 then
		local s = math.sqrt(1 + r00 - r11 - r22) * 2
		return s / 4, (r01 + r10) / s, (r02 + r20) / s, (r21 - r12) / s
	elseif r11 > r22 then
		local s = math.sqrt(1 + r11 - r00 - r22) * 2
		return (r01 + r10) / s, s / 4, (r12 + r21) / s, (r02 - r20) / s
	end
	local s = math.sqrt(1 + r22 - r00 - r11) * 2
	return (r02 + r20) / s, (r12 + r21) / s, s / 4, (r10 - r01) / s
end

--- the rotation is a quaternion with its largest part left out and rebuilt, the "smallest three" trick
--- (https://gafferongames.com/post/snapshot_compression/)
---   [px][py][pz][i16 a][i16 b][i16 c]  +2 flag bits: which part was left out (0 = x, 1 = y, 2 = z, 3 = w)
--- signs flip so the left-out part is always positive, and the other three are within ±1/√2, so
--- ROTATION_SCALE (32767 * √2) spreads them over the whole i16 range
--- a wide rotation, which its scope picks when 3 flag bits are spare, keeps each part to 17 bits:
---   v = round(part * 65535 * √2), -65535..65535; the i16 holds v // 2 and flag bit wideAt + k holds v % 2
---   (k = 0, 1, 2 for a, b, c), which halves the worst rotation error from ~0.0036 to ~0.0019 degrees
local function writeRotation(
	b: buffer,
	at: number,
	x: number,
	y: number,
	z: number,
	w: number,
	wide: boolean
): (number, number)
	local largest, p, q, r, sign = 0, y, z, w, x
	local ax, ay, az, aw = math.abs(x), math.abs(y), math.abs(z), math.abs(w)
	if ay > ax and ay >= az and ay >= aw then
		largest, p, q, r, sign = 1, x, z, w, y
	elseif az > ax and az > ay and az >= aw then
		largest, p, q, r, sign = 2, x, y, w, z
	elseif aw > ax and aw > ay and aw > az then
		largest, p, q, r, sign = 3, x, y, z, w
	end
	if not wide then
		local scale = if sign < 0 then -ROTATION_SCALE else ROTATION_SCALE
		buffer.writei16(b, at, math.round(p * scale))
		buffer.writei16(b, at + 2, math.round(q * scale))
		buffer.writei16(b, at + 4, math.round(r * scale))
		return largest, 0
	end
	-- a matrix that is a hair off orthonormal can push a part just past 1/√2, past what 17 bits hold
	local scale = if sign < 0 then -WIDE_ROTATION_SCALE else WIDE_ROTATION_SCALE
	local vp = math.clamp(math.round(p * scale), -65535, 65535)
	local vq = math.clamp(math.round(q * scale), -65535, 65535)
	local vr = math.clamp(math.round(r * scale), -65535, 65535)
	buffer.writei16(b, at, vp // 2)
	buffer.writei16(b, at + 2, vq // 2)
	buffer.writei16(b, at + 4, vr // 2)
	return largest, vp % 2 + vq % 2 * 2 + vr % 2 * 4
end

local function cframeNode(axis: Node, axisBytes: number?, put: AxisPut?, layout: { any }?): Node
	local node: Node = {
		bits = 2,
		rotation = true,
		pack = nil :: any,
		unpack = nil :: any,
	}
	local fused: ((scope: PackScope, value: any) -> string?)? = nil
	local size: number? = nil
	local write: FixedWrite? = nil
	if axisBytes and put then
		local fullSize = axisBytes * 3 + 6
		size = fullSize
		node.inline = { STEP_CFRAME, layout } :: { any }
		--- the flat packer's STEP_CFRAME inlines this whole write, so a change here goes there too
		local function writeCFrame(buf: buffer, at: number, value: any): (string?, number)
			if typeof(value) ~= "CFrame" then
				return INVALID, 0
			end
			local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = (value :: CFrame):GetComponents()
			if not put(buf, at, px) or not put(buf, at + axisBytes, py) or not put(buf, at + axisBytes * 2, pz) then
				return OUT_OF_RANGE, 0
			end
			local x, y, z, qw = quaternionOf(r00, r01, r02, r10, r11, r12, r20, r21, r22)
			if not (isFiniteNumber(x) and isFiniteNumber(y) and isFiniteNumber(z) and isFiniteNumber(qw)) then
				return OUT_OF_RANGE, 0
			end
			local largest, low = writeRotation(buf, at + axisBytes * 3, x, y, z, qw, node.wideAt ~= nil)
			return nil, largest + low * 4
		end
		write = writeCFrame
		fused = function(scope: PackScope, value: any): string?
			local w = scope.w
			ensure(w, fullSize)
			local err, flags = writeCFrame(w.buf, w.len, value)
			if err then
				return err
			end
			w.len += fullSize
			setBits(scope, flags % 4, 2)
			local wideAt = node.wideAt
			if wideAt then
				setBitsAt(scope, wideAt, flags // 4, 3)
			end
			return nil
		end
	end
	node.size = size
	node.write = write
	node.pack = fused
		or function(scope: PackScope, value: any): string?
			if typeof(value) ~= "CFrame" then
				return INVALID
			end
			local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = (value :: CFrame):GetComponents()
			local err = axis.pack(scope, px) or axis.pack(scope, py) or axis.pack(scope, pz)
			if err then
				return err
			end
			local x, y, z, qw = quaternionOf(r00, r01, r02, r10, r11, r12, r20, r21, r22)
			if not (isFiniteNumber(x) and isFiniteNumber(y) and isFiniteNumber(z) and isFiniteNumber(qw)) then
				return OUT_OF_RANGE
			end
			local w = scope.w
			ensure(w, 6)
			local wideAt = node.wideAt
			local largest, low = writeRotation(w.buf, w.len, x, y, z, qw, wideAt ~= nil)
			w.len += 6
			setBits(scope, largest, 2)
			if wideAt then
				setBitsAt(scope, wideAt, low, 3)
			end
			return nil
		end
	node.unpack = function(scope: UnpackScope): any
		local px, py, pz = axis.unpack(scope), axis.unpack(scope), axis.unpack(scope)
		local hp, hq, hr = Reader.i16(scope.r), Reader.i16(scope.r), Reader.i16(scope.r)
		local largest = getBits(scope, 2)
		local a, b, c
		local wideAt = node.wideAt
		if wideAt then
			local low = getBitsAt(scope, wideAt, 3)
			a = (hp * 2 + low % 2) / WIDE_ROTATION_SCALE
			b = (hq * 2 + low // 2 % 2) / WIDE_ROTATION_SCALE
			c = (hr * 2 + low // 4) / WIDE_ROTATION_SCALE
		else
			a, b, c = hp / ROTATION_SCALE, hq / ROTATION_SCALE, hr / ROTATION_SCALE
		end
		local rest = math.sqrt(math.max(0, 1 - a * a - b * b - c * c))
		if largest == 0 then
			return CFrame.new(px, py, pz, rest, a, b, c)
		elseif largest == 1 then
			return CFrame.new(px, py, pz, a, rest, b, c)
		elseif largest == 2 then
			return CFrame.new(px, py, pz, a, b, rest, c)
		end
		return CFrame.new(px, py, pz, a, b, c, rest)
	end
	return node
end

local function instanceNode(className: string, check: ((unknown) -> boolean)?, optional: boolean): Node
	return {
		bits = 0,
		isInstance = true,
		pack = function(scope, value)
			if typeof(value) ~= "Instance" or not (value :: Instance):IsA(className) then
				return INVALID
			elseif check and not check(value) then
				return INVALID
			end
			Writer.instance(scope.w, value)
			return nil
		end,
		unpack = function(scope)
			local instance = Reader.instance(scope.r)
			if instance == nil and not optional then
				error(MISSING_INSTANCE, 0)
			end
			return instance
		end,
	}
end

local function slotNode(check: ((unknown) -> boolean)?): Node
	return {
		bits = 0,
		pack = function(scope, value)
			if (check and not check(value)) or not validate.validatePayload(value) then
				return INVALID
			end
			Writer.valueSlot(scope.w, value)
			return nil
		end,
		unpack = function(scope)
			return Reader.valueSlot(scope.r)
		end,
	}
end

local function optionalNode(inner: Node): Node
	return {
		bits = 1 + inner.bits,
		inner = inner,
		pack = function(scope, value)
			setBit(scope, value ~= nil)
			return if value == nil then nil else inner.pack(scope, value)
		end,
		unpack = function(scope)
			return if getBits(scope, 1) == 1 then inner.unpack(scope) else nil
		end,
	}
end

local function structNode(fields: { [string]: Node }): Node
	local keys = {}
	local bits = 0
	for key, node in fields do
		table.insert(keys, key)
		bits += node.bits
	end
	-- fields pack in sorted key order, so both sides agree whatever order a loop over fields gives
	table.sort(keys)
	local nodes: { Node } = {}
	local size: number? = 0
	for i, key in keys do
		nodes[i] = fields[key]
		local fieldSize = nodes[i].size
		size = if size and fieldSize then size + fieldSize else nil
	end
	local count = #keys
	return {
		bits = bits,
		size = size,
		fields = fields,
		keys = keys,
		nodes = nodes,
		pack = function(scope, value)
			if type(value) ~= "table" then
				return INVALID
			end
			for key in value do
				if fields[key] == nil then
					return INVALID
				end
			end
			for i = 1, count do
				local err = nodes[i].pack(scope, value[keys[i]])
				if err then
					return err
				end
			end
			return nil
		end,
		unpack = function(scope)
			local out = table.clone(fields)
			for i = 1, count do
				out[keys[i]] = nodes[i].unpack(scope)
			end
			return out
		end,
	}
end

--- lays a fixed-size struct out as one array of steps at absolute byte and bit positions, in the order the struct
--- node packs it; each step is kind, key, offset, bit scale and up to three kind-specific values
local function flatten(node: Node, offset: number, bit: number): ({ any }, number, number)
	local steps: { any } = {}
	for i, field in node.nodes :: { Node } do
		local key = (node.keys :: { string })[i]
		local inline = field.inline
		local step: { any }
		if inline then
			step = { inline[1], key, offset, 2 ^ bit, inline[2] or false, inline[3] or false, inline[4] or false }
			local wideAt = field.wideAt
			if wideAt then
				-- only a CFrame has one, and its inline layout leaves this slot free for the low bits' scale
				step[6] = 2 ^ wideAt
			end
		elseif field.write then
			step = { STEP_WRITE, key, offset, 2 ^ bit, field.write, false, false }
		end
		if field.write then
			offset += field.size :: number
			bit += field.bits
		else
			local inner
			inner, offset, bit = flatten(field, offset, bit)
			step = { STEP_STRUCT, key, 0, 1, inner, field.fields, false }
		end
		for _, part in step do
			table.insert(steps, part)
		end
	end
	return steps, offset, bit
end

--- same checks in the same order as the struct node and its fields, so the first bad field gives the same error
local function packSteps(
	steps: { any },
	fields: { [string]: Node },
	value: any,
	b: buffer,
	base: number
): (string?, number)
	if type(value) ~= "table" then
		return INVALID, 0
	end
	for key in value do
		if fields[key] == nil then
			return INVALID, 0
		end
	end
	-- each field's flag value times its bit scale (2^bit) is summed here, and the total is written
	-- once by writeFlags instead of bit by bit
	local flags = 0
	for i = 1, #steps, STEP_SIZE do
		local kind, field = steps[i], value[steps[i + 1]]
		if kind == STEP_INTEGER then
			local min, max = steps[i + 4], steps[i + 5]
			if type(field) ~= "number" then
				return INVALID, 0
			elseif not isFiniteNumber(field) or field % 1 ~= 0 or field < min or field > max then
				return OUT_OF_RANGE, 0
			end
			local put = steps[i + 6]
			if put then
				(put :: (buffer, number, number) -> ())(b, base + steps[i + 2], field - min)
			else
				buffer.writef64(b, base + steps[i + 2], field)
			end
		elseif kind == STEP_BOOLEAN then
			if type(field) ~= "boolean" then
				return INVALID, 0
			elseif field then
				flags += steps[i + 3]
			end
		elseif kind == STEP_CHOICE then
			if type(field) ~= "string" then
				return INVALID, 0
			end
			local index = steps[i + 4][field]
			if not index then
				return OUT_OF_RANGE, 0
			end
			buffer.writeu8(b, base + steps[i + 2], index)
		elseif kind == STEP_WRITE then
			local err, bits = steps[i + 4](b, base + steps[i + 2], field)
			if err then
				return err, 0
			end
			flags += bits * steps[i + 3]
		elseif kind == STEP_CFRAME then
			-- writeCFrame with its axis puts, quaternionOf and writeRotation folded in: a cold send pays for every
			-- function it runs through; the checks and errors come in the same order as theirs
			if typeof(field) ~= "CFrame" then
				return INVALID, 0
			end
			local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = (field :: CFrame):GetComponents()
			local axis = steps[i + 4]
			local min, max = axis[1], axis[2]
			if
				not (px >= min and px <= max and math.abs(px) < math.huge)
				or not (py >= min and py <= max and math.abs(py) < math.huge)
				or not (pz >= min and pz <= max and math.abs(pz) < math.huge)
			then
				return OUT_OF_RANGE, 0
			end
			local x, y, z, w
			local trace = r00 + r11 + r22
			if trace > 0 then
				local s = math.sqrt(trace + 1) * 2
				x, y, z, w = (r21 - r12) / s, (r02 - r20) / s, (r10 - r01) / s, s / 4
			elseif r00 > r11 and r00 > r22 then
				local s = math.sqrt(1 + r00 - r11 - r22) * 2
				x, y, z, w = s / 4, (r01 + r10) / s, (r02 + r20) / s, (r21 - r12) / s
			elseif r11 > r22 then
				local s = math.sqrt(1 + r11 - r00 - r22) * 2
				x, y, z, w = (r01 + r10) / s, s / 4, (r12 + r21) / s, (r02 - r20) / s
			else
				local s = math.sqrt(1 + r22 - r00 - r11) * 2
				x, y, z, w = (r02 + r20) / s, (r12 + r21) / s, s / 4, (r10 - r01) / s
			end
			if
				not (
					math.abs(x) < math.huge
					and math.abs(y) < math.huge
					and math.abs(z) < math.huge
					and math.abs(w) < math.huge
				)
			then
				return OUT_OF_RANGE, 0
			end
			local at = base + steps[i + 2]
			local axisStep, width = axis[3], axis[6]
			if axisStep then
				local count, put = axis[4], axis[5]
				put(b, at, math.min(math.round((px - min) / axisStep), count))
				put(b, at + width, math.min(math.round((py - min) / axisStep), count))
				put(b, at + width * 2, math.min(math.round((pz - min) / axisStep), count))
			else
				buffer.writef32(b, at, px)
				buffer.writef32(b, at + 4, py)
				buffer.writef32(b, at + 8, pz)
			end
			at += width * 3
			local largest, p, q, r, sign = 0, y, z, w, x
			local ax, ay, az, aw = math.abs(x), math.abs(y), math.abs(z), math.abs(w)
			if ay > ax and ay >= az and ay >= aw then
				largest, p, q, r, sign = 1, x, z, w, y
			elseif az > ax and az > ay and az >= aw then
				largest, p, q, r, sign = 2, x, y, w, z
			elseif aw > ax and aw > ay and aw > az then
				largest, p, q, r, sign = 3, x, y, z, w
			end
			local lowScale = steps[i + 5]
			if lowScale then
				local scale = if sign < 0 then -WIDE_ROTATION_SCALE else WIDE_ROTATION_SCALE
				local vp = math.clamp(math.round(p * scale), -65535, 65535)
				local vq = math.clamp(math.round(q * scale), -65535, 65535)
				local vr = math.clamp(math.round(r * scale), -65535, 65535)
				buffer.writei16(b, at, vp // 2)
				buffer.writei16(b, at + 2, vq // 2)
				buffer.writei16(b, at + 4, vr // 2)
				flags += largest * steps[i + 3] + (vp % 2 + vq % 2 * 2 + vr % 2 * 4) * lowScale
			else
				local scale = if sign < 0 then -ROTATION_SCALE else ROTATION_SCALE
				buffer.writei16(b, at, math.round(p * scale))
				buffer.writei16(b, at + 2, math.round(q * scale))
				buffer.writei16(b, at + 4, math.round(r * scale))
				flags += largest * steps[i + 3]
			end
		else
			local err, bits = packSteps(steps[i + 4], steps[i + 5], field, b, base)
			if err then
				return err, 0
			end
			flags += bits
		end
	end
	return nil, flags
end

local function writeFlags(b: buffer, at: number, flags: number, flagBytes: number)
	if flagBytes == 1 then
		buffer.writeu8(b, at, flags)
	elseif flagBytes == 2 then
		buffer.writeu16(b, at, flags)
	elseif flagBytes == 3 then
		writeu24(b, at, flags)
	elseif flagBytes == 4 then
		buffer.writeu32(b, at, flags)
	end
end

--- off only in tests that check the flat packer against the node path
local flatEnabled = true

local function _flatForTest(on: boolean)
	flatEnabled = on
end

--- hands each rotation in the scope 3 of its spare flag bits, in traversal order, while they last
--- the bits go after every field's own bits, so nothing else moves; list items have their own scope
local function widenRotations(node: Node, spare: number, nextBit: number): (number, number)
	if node.rotation then
		if spare < 3 then
			return spare, nextBit
		end
		node.wideAt = nextBit
		return spare - 3, nextBit + 3
	end
	local inner = node.inner
	if inner then
		return widenRotations(inner, spare, nextBit)
	end
	local fields = node.nodes
	if fields then
		for _, field in fields do
			spare, nextBit = widenRotations(field, spare, nextBit)
		end
	end
	return spare, nextBit
end

--- reusing the scope is safe because a schema can't nest a node inside itself; a fixed-size struct packs in one
--- pass and writes its flag bytes once
local function scoped(node: Node): Node
	local flagBytes = math.ceil(node.bits / 8)
	-- the padding left in the last flag byte: { cf = "CFrame", a = "boolean", b = "boolean",
	-- c = "boolean" } uses 5 bits of its 1 byte, so the 3 spare bits make the rotation wide
	widenRotations(node, flagBytes * 8 - node.bits, node.bits)
	local flatPack: ((scope: PackScope, value: any) -> string?)? = nil
	local flatWrite: FixedWrite? = nil
	local total: number? = nil
	-- only a fixed-size struct whose flags fit the u32 that writeFlags can write
	if flatEnabled and node.nodes and node.size and node.bits <= 32 then
		local steps = flatten(node, flagBytes, 0)
		local fields = node.fields :: { [string]: Node }
		local size = flagBytes + (node.size :: number)
		total = size
		flatWrite = function(b: buffer, at: number, value: any): (string?, number)
			local err, flags = packSteps(steps, fields, value, b, at)
			if err then
				return err, 0
			end
			writeFlags(b, at, flags, flagBytes)
			return nil, 0
		end
		flatPack = function(scope: PackScope, value: any): string?
			local w = scope.w
			ensure(w, size)
			local b, at = w.buf, w.len
			local err, flags = packSteps(steps, fields, value, b, at)
			if err then
				return err
			end
			writeFlags(b, at, flags, flagBytes)
			w.len = at + size
			return nil
		end
	end
	local packScope: PackScope = { w = nil :: any, flagAt = 0, bit = 0 }
	local unpackScope: UnpackScope = { r = nil :: any, flagAt = 0, bit = 0 }
	return {
		bits = 0,
		size = total,
		write = flatWrite,
		pack = flatPack or function(scope, value)
			packScope.w = scope.w
			packScope.flagAt = Writer.reserve(scope.w, flagBytes)
			packScope.bit = 0
			local err = node.pack(packScope, value)
			packScope.w = nil :: any
			return err
		end,
		unpack = function(scope)
			need(scope.r, flagBytes)
			unpackScope.r = scope.r
			unpackScope.flagAt = scope.r.at
			unpackScope.bit = 0
			scope.r.at += flagBytes
			local value = node.unpack(unpackScope)
			unpackScope.r = nil :: any
			return value
		end,
	}
end

local function listNode(item: Node, maxLength: number): Node
	local each = scoped(item)
	return {
		bits = 0,
		pack = function(scope, value)
			if type(value) ~= "table" then
				return INVALID
			end
			local length = #value
			if length > maxLength then
				return OUT_OF_RANGE
			end
			local count = 0
			for _ in value do
				count += 1
			end
			if count ~= length then
				return INVALID
			end
			Writer.varint(scope.w, length)
			for _, entry in value do
				local err = each.pack(scope, entry)
				if err then
					return err
				end
			end
			return nil
		end,
		unpack = function(scope)
			local length = Reader.varint(scope.r)
			if length > maxLength then
				error(MALFORMED, 0)
			end
			local out = table.create(length)
			for i = 1, length do
				out[i] = each.unpack(scope)
			end
			return out
		end,
	}
end

local compileNode: (spec: any) -> Node

local function compileStringNode(spec: string): Node
	local typePart, path = validate.parseLocation(spec)
	if path then
		local optional = string.sub(typePart, -1) == "?"
		local className = if optional then string.sub(typePart, 1, -2) else typePart
		local node = instanceNode(className, validate.compile(`{className} in {table.concat(path, ".")}`), optional)
		return if optional then optionalNode(node) else node
	end
	local parsed = validate.parseSpec(spec)
	local name, min, max, step = parsed.name, parsed.min, parsed.max, parsed.step
	local node: Node
	if string.find(name, "|", 1, true) then
		node = choiceNode(spec, string.split(name, "|"))
	elseif name == "integer" then
		node = integerNode(min, max)
	elseif name == "number" then
		node = numberNode(min, max, step)
	elseif name == "boolean" then
		node = booleanNode
	elseif name == "string" then
		node = stringNode(min, max)
	elseif name == "Vector3" or name == "Vector2" then
		local width, put = axisPutter(min, max, step)
		node = vectorNode(name, axisNode(min, max, step), width, put)
	elseif name == "CFrame" then
		local width, put, layout = axisPutter(min, max, step)
		node = cframeNode(axisNode(min, max, step), width, put, layout)
	elseif name == "any" then
		node = slotNode(function(value)
			return value ~= nil
		end)
	elseif name == "Instance" or not validate.SAFE_DATATYPES[name] then
		node = instanceNode(name, nil, parsed.optional)
	else
		node = slotNode(function(value)
			return typeof(value) == name
		end)
	end
	return if parsed.optional then optionalNode(node) else node
end

compileNode = function(spec: any): Node
	local kind = type(spec)
	if kind == "string" then
		return compileStringNode(spec)
	elseif kind == "function" then
		local inside = validate.insideSpecs[spec]
		if inside then
			return instanceNode(inside.className or "Instance", spec, false)
		end
		return slotNode(spec)
	elseif kind == "table" then
		if validate.isListSpec(spec) then
			return listNode(compileNode(spec[1]), spec.max or DEFAULT_MAX_LENGTH)
		end
		local fields = {}
		for key, fieldSpec in spec do
			assert(type(key) == "string", "[RivueRemote] Schema tables are either { spec } or string keys")
			fields[key] = compileNode(fieldSpec)
		end
		return structNode(fields)
	end
	error(`[RivueRemote] Schemas are made of strings, tables and functions, got {kind}`, 0)
end

local function canonical(spec: any): string
	local kind = type(spec)
	if kind == "string" then
		return (string.gsub(string.gsub(spec, "%s+", " "), "^ ?(.-) ?$", "%1"))
	elseif kind == "function" then
		local inside = validate.insideSpecs[spec]
		if not inside then
			return "fn"
		end
		local where = if inside.path
			then table.concat(inside.path, ".")
			else (inside.ancestor :: Instance):GetFullName()
		return `inside({where},{inside.className or ""})`
	elseif validate.isListSpec(spec) then
		return `[{canonical(spec[1])};{spec.max or ""}]`
	end
	local keys = {}
	for key in spec do
		table.insert(keys, key)
	end
	table.sort(keys)
	local parts = {}
	for _, key in keys do
		table.insert(parts, `{key}={canonical(spec[key])}`)
	end
	return `\{{table.concat(parts, ",")}}`
end

--- FNV-1a over a canonical form of the spec, which hashes the same on both sides
--- (https://en.wikipedia.org/wiki/Fowler%E2%80%93Noll%E2%80%93Vo_hash_function)
local function hash(spec: any): number
	-- 2166136261 is the 32-bit FNV offset basis
	local h = 2166136261
	local text = canonical(spec)
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		-- h * 16777619 mod 2^32, with the FNV prime split as 2^24 + 403: h * 16777619 can pass 2^53,
		-- where a double stops being exact, but the shift wraps and h * 403 stays under 2^41
		h = (bit32.lshift(h, 24) + h * 403) % 4294967296
	end
	return h
end

export type Codec = {
	hash: number,
	size: number?,
	write: ((b: buffer, at: number, value: any) -> (string?, number))?,
	check: (value: unknown) -> boolean,
	pack: (w: Writer, value: any) -> string?,
	unpack: (r: Reader) -> any,
}

local function compile(spec: any): Codec
	local root = scoped(compileNode(spec))
	local packScope: PackScope = { w = nil :: any, flagAt = 0, bit = 0 }
	local unpackScope: UnpackScope = { r = nil :: any, flagAt = 0, bit = 0 }
	local size, write = root.size, root.write
	return {
		hash = hash(spec),
		size = size,
		write = write,
		check = validate.compile(spec),
		pack = if size and write
			then function(w: Writer, value: any): string?
				ensure(w, size)
				local err = write(w.buf, w.len, value)
				if not err then
					w.len += size
				end
				return err
			end
			else function(w: Writer, value: any): string?
				local len, valueCount, instanceCount = w.len, #w.values, #w.instances
				packScope.w = w
				local err = root.pack(packScope, value)
				packScope.w = nil :: any
				if err then
					Writer.rewind(w, len, valueCount, instanceCount)
				end
				return err
			end,
		unpack = function(r)
			unpackScope.r = r
			local value = root.unpack(unpackScope)
			unpackScope.r = nil :: any
			return value
		end,
	}
end

local function varintSize(n: number): number
	local size = 1
	while n >= 128 do
		n //= 128
		size += 1
	end
	return size
end

local function writeVarintAt(b: buffer, at: number, n: number): number
	while n >= 128 do
		buffer.writeu8(b, at, n % 128 + 128)
		at += 1
		n //= 128
	end
	buffer.writeu8(b, at, n)
	return at + 1
end

--- the byte length and side-array counts let a reader without the schema skip the payload; the payload
--- is packed in place behind a two-byte header and only moved when the header needs more room
local function packFramed(w: Writer, c: Codec, value: any): string?
	local start = w.len
	local valueCount, instanceCount = #w.values, #w.instances
	ensure(w, 2)
	w.len = start + 2
	local err = c.pack(w, value)
	if err then
		w.len = start
		return err
	end
	local addedInstances = #w.instances - instanceCount
	if addedInstances >= 128 then
		Writer.rewind(w, start, valueCount, instanceCount)
		return OUT_OF_RANGE
	end
	local length = w.len - start - 2
	local sides = (#w.values - valueCount) * 128 + addedInstances
	local header = varintSize(length) + varintSize(sides)
	if header > 2 then
		ensure(w, header - 2)
		buffer.copy(w.buf, start + header, w.buf, start + 2, length)
	end
	writeVarintAt(w.buf, writeVarintAt(w.buf, start, length), sides)
	w.len = start + header + length
	return nil
end

--- a kind byte and an id in front of a framed payload; nothing is left behind when the payload is refused
local function packEvent(w: Writer, kind: number, id: number, c: Codec, value: any): string?
	local start = w.len
	local size, write = c.size, c.write
	if size and write then
		ensure(w, 2 + varintSize(id) + varintSize(size) + size)
		local b = w.buf
		buffer.writeu8(b, start, kind)
		local at = writeVarintAt(b, writeVarintAt(b, start + 1, id), size)
		buffer.writeu8(b, at, 0)
		local err = write(b, at + 1, value)
		if not err then
			w.len = at + 1 + size
		end
		return err
	end
	ensure(w, 1 + varintSize(id))
	buffer.writeu8(w.buf, start, kind)
	w.len = writeVarintAt(w.buf, start + 1, id)
	local err = packFramed(w, c, value)
	if err then
		w.len = start
	end
	return err
end

local function unpackFramed(r: Reader, c: Codec?): (any, string?)
	local length = Reader.varint(r)
	local sides = Reader.varint(r)
	local valueCount, instanceCount = sides // 128, sides % 128
	local start, valueStart, instanceStart = r.at, r.valueAt, r.instanceAt
	need(r, length)
	if valueStart + valueCount > #r.values or instanceStart + instanceCount > #r.instances then
		error(MALFORMED, 0)
	end
	local finish = start + length
	local function skip(reason: string): (any, string?)
		r.at = finish
		r.valueAt = valueStart + valueCount
		r.instanceAt = instanceStart + instanceCount
		return nil, reason
	end
	if not c then
		return skip("schema_mismatch")
	end
	local limit = r.limit
	r.limit = finish
	local ok, value = pcall(c.unpack, r)
	r.limit = limit
	if not ok then
		return skip(if value == MISSING_INSTANCE then MISSING_INSTANCE else MALFORMED)
	end
	if r.at ~= finish or r.valueAt ~= valueStart + valueCount or r.instanceAt ~= instanceStart + instanceCount then
		return skip(MALFORMED)
	end
	return value, nil
end

return {
	MALFORMED = MALFORMED,
	MISSING_INSTANCE = MISSING_INSTANCE,
	writer = writer,
	reader = reader,
	_flatForTest = _flatForTest,
	hash = hash,
	compile = compile,
	packFramed = packFramed,
	packEvent = packEvent,
	unpackFramed = unpackFramed,
}
