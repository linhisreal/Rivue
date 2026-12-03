--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

-- offline only: packs and unpacks schema-typed values without any remotes

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local codec = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("codec")) :: any

local TestSupport = require(ReplicatedStorage:WaitForChild("TestSupport"))
local assertEquals = TestSupport.assertEquals
local assertTrue = TestSupport.assertTrue

local SNAPSHOT = {
	id = "integer 1..99",
	hp = "integer 0..1000",
	ammo = "integer 0..30",
	cf = "CFrame -4096..4096 step 0.01",
	running = "boolean",
	crouching = "boolean",
	weapon = "AK47|M4|Pistol",
}

local function roundTrip(spec: any, value: any): (any, number)
	local c = codec.compile(spec)
	local w = codec.writer()
	local err = c.pack(w, value)
	assert(err == nil, `pack failed: {err}`)
	local size = w.len
	local r = codec.reader(w:finish(), w.values, w.instances)
	return c.unpack(r), size
end

local function sizeOf(spec: any, value: any): number
	local _, size = roundTrip(spec, value)
	return size
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

local function quatOf(cf: CFrame): (number, number, number, number)
	local axis, angle = cf:ToAxisAngle()
	local s = math.sin(angle / 2)
	return axis.X * s, axis.Y * s, axis.Z * s, math.cos(angle / 2)
end

local function angleBetween(a: CFrame, b: CFrame): number
	local ax, ay, az, aw = quatOf(a)
	local bx, by, bz, bw = quatOf(b)
	local dot = math.abs(ax * bx + ay * by + az * bz + aw * bw)
	return math.deg(2 * math.acos(math.min(1, dot)))
end

local function randomCFrame(range: number): CFrame
	local x, y, z, w = math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1
	return CFrame.new(
		(math.random() * 2 - 1) * range,
		(math.random() * 2 - 1) * range,
		(math.random() * 2 - 1) * range,
		x,
		y,
		z,
		w
	)
end

local function randomSnapshot(): any
	local weapons = { "AK47", "M4", "Pistol" }
	return {
		id = math.random(1, 99),
		hp = math.random(0, 1000),
		ammo = math.random(0, 30),
		cf = randomCFrame(4000),
		running = math.random() < 0.5,
		crouching = math.random() < 0.2,
		weapon = weapons[math.random(1, 3)],
	}
end

local function runTests()
	print("\n========== REMOTE CODEC TEST SUITE ==========\n")
	math.randomseed(7)

	print("Test 1: every grammar row round-trips")
	do
		local exact: { { any } } = {
			{ "integer 0..1000", 0 },
			{ "integer 0..1000", 1000 },
			{ "integer -50..50", -7 },
			{ "integer", -123456789 },
			{ "number", 0.1 },
			{ "number -5..5", 4.25 },
			{ "boolean", true },
			{ "boolean", false },
			{ "string 0..16", "" },
			{ "string 1..16", "hello" },
			{ "string 1..300", string.rep("x", 300) },
			{ "AK47|M4|Pistol", "M4" },
			{ "Vector3", Vector3.new(1.5, -2, 300) },
			{ "Vector2", Vector2.new(0.5, 4) },
			{ { a = "integer 0..9", b = "boolean" }, { a = 3, b = true } },
			{ { "integer 0..9" }, { 1, 2, 3 } },
			{ { "integer 0..9", max = 4 }, { 4, 4 } },
		}
		for _, case in exact do
			local spec, value = case[1], case[2]
			local got = roundTrip(spec, value)
			if type(value) == "table" then
				for k, v in value do
					assertEquals(got[k], v, `{k} of a table spec round-trips`)
				end
			else
				assertEquals(got, value, `{tostring(spec)} round-trips {tostring(value)}`)
			end
		end

		local optional = roundTrip({ a = "integer? 0..9", b = "string? 1..4" }, { a = 5 })
		assertEquals(optional.a, 5, "a present optional comes back")
		assertEquals(optional.b, nil, "a missing optional stays nil")

		local q = roundTrip("number -10..10 step 0.5", 3.3)
		assertTrue(near(q, 3.5, 1e-9), `quantized numbers land on the step (got {q})`)

		local v = roundTrip("Vector3 -100..100 step 0.01", Vector3.new(1.234, -5.678, 99.999))
		assertTrue(near(v.X, 1.23, 0.0051) and near(v.Y, -5.68, 0.0051) and near(v.Z, 100, 0.0051), "quantized Vector3")

		local cf = CFrame.new(10, 20, 30, 0.1, 0.7, 0.1, 0.7)
		local exactCf = roundTrip("CFrame", cf)
		assertEquals(exactCf.Position, cf.Position, "CFrame keeps its f32 position")
		assertTrue(angleBetween(exactCf, cf) <= 0.004, "and its rotation within 0.004 degrees")

		local edges = {
			CFrame.new(1, 2, 3),
			CFrame.fromAxisAngle(Vector3.new(1, 0, 0), math.pi),
			CFrame.fromAxisAngle(Vector3.new(0, 1, 0), math.pi),
			CFrame.fromAxisAngle(Vector3.new(0, 0, 1), math.pi),
			CFrame.fromAxisAngle(Vector3.new(1, 1, 0), math.pi),
			CFrame.fromAxisAngle(Vector3.new(0, 1, 0), 1e-7),
		}
		for i, edge in edges do
			assertTrue(angleBetween(roundTrip("CFrame", edge), edge) <= 0.004, `edge rotation {i} round-trips`)
		end
	end

	print("Test 2: widths follow the range")
	do
		assertEquals(sizeOf("integer 0..255", 255), 1, "0..255 is one byte")
		assertEquals(sizeOf("integer 0..256", 256), 2, "0..256 is two bytes")
		assertEquals(sizeOf("integer -8388608..8388607", 5), 3, "a 24-bit range is three bytes")
		assertEquals(sizeOf("number -4096..4096 step 0.01", 12.34), 3, "a quantized range is three bytes")
		assertEquals(
			sizeOf({ a = "boolean", b = "boolean", c = "boolean" }, { a = true, b = false, c = true }),
			1,
			"booleans share a byte"
		)
	end

	print("Test 3: benchmark snapshot fits in 24 bytes")
	do
		local largest = 0
		for _ = 1, 100 do
			largest = math.max(largest, sizeOf(SNAPSHOT, randomSnapshot()))
		end
		assertTrue(largest <= 24, `a snapshot packs to {largest} bytes`)
	end

	print("Test 4: precision over 100k values")
	do
		local c = codec.compile({ cf = "CFrame -4096..4096 step 0.01", hp = "integer 0..1000" })
		local w = codec.writer()
		local worstPos, worstDeg, intsExact = 0, 0, true
		for _ = 1, 100000 do
			w:reset()
			local value = { cf = randomCFrame(4000), hp = math.random(0, 1000) }
			c.pack(w, value)
			local got = c.unpack(codec.reader(w:finish(), w.values, w.instances))
			local a, b = got.cf.Position, value.cf.Position
			worstPos = math.max(worstPos, math.abs(a.X - b.X), math.abs(a.Y - b.Y), math.abs(a.Z - b.Z))
			worstDeg = math.max(worstDeg, angleBetween(got.cf, value.cf))
			intsExact = intsExact and got.hp == value.hp
		end
		assertTrue(worstPos <= 0.005 + 1e-9, `positions stay within half a step (worst {worstPos})`)
		assertTrue(worstDeg <= 0.004, `rotations stay within 0.004 degrees (worst {worstDeg})`)
		assertTrue(intsExact, "integers are exact")
	end

	print("Test 5: top of range survives rounding")
	do
		local value = roundTrip("number 0..1 step 0.4", 1)
		assertTrue(value >= 0 and value <= 1, `decoded value stays in range (got {value})`)
		assertTrue(codec.compile("number 0..1 step 0.4").check(value), "and passes the schema's own check")
	end

	print("Test 6: out of range is refused, not wrapped")
	do
		local cases: { { any } } = {
			{ "integer 0..1000", 1001 },
			{ "integer 0..1000", 1.5 },
			{ "AK47|M4", "Knife" },
			{ "number", 0 / 0 },
			{ "number", math.huge },
			{ "string 1..16", string.rep("x", 17) },
			{ { "integer" }, table.create(257, 1) },
			{ "boolean", "yes" },
			{ "Vector3 -10..10 step 0.1", Vector3.new(0, 11, 0) },
		}
		for _, case in cases do
			local w = codec.writer()
			w:u8(9)
			local err = codec.compile(case[1]).pack(w, case[2])
			assertTrue(
				err == "out_of_range" or err == "invalid",
				`{tostring(case[1])} refuses {tostring(case[2])} ({err})`
			)
			assertEquals(w.len, 1, "and the writer is left as it was")
		end
	end

	print("Test 7: huge prefix errors before allocating")
	do
		local longString = buffer.create(10)
		buffer.writeu16(longString, 0, 65535)
		local hugeCount = buffer.create(10)
		buffer.writeu8(hugeCount, 0, 0x80)
		buffer.writeu8(hugeCount, 1, 0x80)
		buffer.writeu8(hugeCount, 2, 0x80)
		buffer.writeu8(hugeCount, 3, 0x01)
		local before = gcinfo()
		local ok1, err1 = pcall(codec.compile("string 0..65535").unpack, codec.reader(longString))
		local ok2, err2 = pcall(codec.compile({ "integer" }).unpack, codec.reader(hugeCount))
		assertTrue(
			not ok1 and string.find(tostring(err1), "malformed", 1, true) ~= nil,
			"a long length prefix is malformed"
		)
		assertTrue(not ok2 and string.find(tostring(err2), "malformed", 1, true) ~= nil, "a huge count is malformed")
		assertTrue(gcinfo() - before < 64, "without allocating for it")
	end

	print("Test 8: fuzz")
	do
		local c = codec.compile(SNAPSHOT)
		local bad = 0
		for _ = 1, 10000 do
			local size = math.random(0, 64)
			local buf = buffer.create(size)
			for i = 0, size - 1 do
				buffer.writeu8(buf, i, math.random(0, 255))
			end
			local ok, result = pcall(c.unpack, codec.reader(buf))
			if ok then
				if not c.check(result) then
					bad += 1
				end
			elseif not string.find(tostring(result), "malformed", 1, true) then
				bad += 1
			end
		end
		assertEquals(bad, 0, "random bytes either decode to a valid value or fail as malformed")
	end

	print("Test 9: decoded floats are finite")
	do
		local nanVector = buffer.create(12)
		buffer.writef32(nanVector, 4, 0 / 0)
		local infNumber = buffer.create(8)
		buffer.writef64(infNumber, 0, math.huge)
		local ok1, err1 = pcall(codec.compile("Vector3").unpack, codec.reader(nanVector))
		local ok2, err2 = pcall(codec.compile("number").unpack, codec.reader(infNumber))
		assertTrue(
			not ok1 and string.find(tostring(err1), "malformed", 1, true) ~= nil,
			"NaN in a Vector3 is malformed"
		)
		assertTrue(not ok2 and string.find(tostring(err2), "malformed", 1, true) ~= nil, "inf in a number is malformed")
	end

	print("Test 10: side arrays")
	do
		local folder = Instance.new("Folder")
		folder.Parent = workspace
		local part = Instance.new("Part")
		part.Parent = folder
		local c = codec.compile({ color = "Color3", any = "any", part = "BasePart in Workspace" })
		local w = codec.writer()
		local color = Color3.new(1, 0, 0)
		c.pack(w, { color = color, any = { nested = true }, part = part })
		assertEquals(#w.instances, 1, "the part goes in the instance array")
		assertEquals(w.instances[1][1], part, "wrapped")
		assertEquals(#w.values, 2, "the Color3 and the any value go in the value array")
		local got = c.unpack(codec.reader(w:finish(), w.values, w.instances))
		assertEquals(got.color, color, "the Color3 comes back")
		assertEquals(got.any.nested, true, "the any value comes back")
		assertEquals(got.part, part, "the part comes back")
		folder:Destroy()
	end

	print("Test 11: value slots never leave holes")
	do
		local part = Instance.new("Part")
		local w = codec.writer()
		w:valueSlot(nil)
		w:valueSlot(part)
		w:valueSlot("after")
		assertEquals(#w.values, 2, "nil adds nothing")
		assertTrue(type(w.values[1]) == "table" and w.values[1][1] == part, "an Instance is wrapped")
		local r = codec.reader(w:finish(), { {}, "after" }, {})
		assertEquals(r:valueSlot(), nil, "nil comes back")
		assertEquals(r:valueSlot(), nil, "an Instance that didn't replicate comes back as nil")
		assertEquals(r:valueSlot(), "after", "and the next slot still lines up")
		part:Destroy()
	end

	print("Test 12: missing required instance")
	do
		local c = codec.compile({ part = "BasePart" })
		local w = codec.writer()
		local part = Instance.new("Part")
		c.pack(w, { part = part })
		local ok, err = pcall(c.unpack, codec.reader(w:finish(), w.values, { {} }))
		assertTrue(
			not ok and string.find(tostring(err), "missing_instance", 1, true) ~= nil,
			"a required Instance that didn't arrive is missing_instance"
		)
		part:Destroy()
	end

	print("Test 13: hash is stable")
	do
		local a = codec.hash({ a = "integer", b = "boolean" })
		local b = codec.hash({ b = "boolean ", a = "  integer" })
		local c = codec.hash({ a = "integer 0..9", b = "boolean" })
		assertEquals(a, b, "key order and spaces don't change the hash")
		assertTrue(a ~= c, "a changed range does")
	end

	print("Test 14: framed payloads of every header size read back in order")
	do
		local short = codec.compile({ n = "integer 0..9" })
		local long = codec.compile({ text = "string 0..400" })
		local side = codec.compile({ tag = "any", n = "integer 0..9" })
		local w = codec.writer()
		assertEquals(codec.packFramed(w, short, { n = 3 }), nil, "a short payload packs")
		assertEquals(codec.packFramed(w, long, { text = string.rep("x", 300) }), nil, "a payload over 127 bytes packs")
		assertEquals(codec.packFramed(w, side, { tag = { 1, 2 }, n = 4 }), nil, "a payload with a side value packs")
		local before, values = w.len, #w.values
		assertTrue(codec.packFramed(w, short, { n = 99 }) ~= nil, "an out of range payload is refused")
		assertEquals(w.len, before, "and the writer is left as it was")
		assertEquals(#w.values, values, "side values included")

		local r = codec.reader(w:finish(), w.values, w.instances)
		assertEquals((codec.unpackFramed(r, short)).n, 3, "the short one reads back")
		assertEquals(#(codec.unpackFramed(r, long)).text, 300, "the long one reads back")
		local tagged = codec.unpackFramed(r, side)
		assertTrue(tagged.n == 4 and tagged.tag[2] == 2, "the side value reads back")
		assertTrue(r:done(), "and nothing is left over")
	end

	print("\n========== REMOTE CODEC TESTS COMPLETE ==========\n")
end

return runTests
