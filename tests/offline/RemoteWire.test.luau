--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

-- offline only: the buffer stream between client and server, run with both sides in one VM

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Remote = require(ReplicatedStorage:WaitForChild("RivueRemote"))
local codec = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("codec")) :: any
local wire = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("wire")) :: any

local TestSupport = require(ReplicatedStorage:WaitForChild("TestSupport"))
local assertEquals = TestSupport.assertEquals
local assertTrue = TestSupport.assertTrue
local asServer = TestSupport.asServer

local KIND_EVENT = 2
local KIND_REQUEST = 3
local KIND_RESPONSE = 4

local function remotes(): (RemoteEvent, RemoteEvent)
	local folder = ReplicatedStorage:WaitForChild("RemoteEvents")
	return folder:WaitForChild("Request") :: RemoteEvent, folder:WaitForChild("Events") :: RemoteEvent
end

--- a client batch written by hand, the way an exploiter could send one
local function rawRequests(entries: { { action: string, reqId: number, payload: any } }): (buffer, { any })
	local w = codec.writer()
	w:u16(0)
	w:u8(0)
	for _, entry in entries do
		w:u8(KIND_REQUEST)
		w:varint(0)
		table.insert(w.values, entry.action)
		w:varint(entry.reqId)
		w:u8(0)
		w:valueSlot(entry.payload)
	end
	return w:finish(), w.values
end

--- every kind found in a server batch, in order
local function kindsIn(buf: buffer): { number }
	local kinds = {}
	local r = codec.reader(buf)
	r.at = 3
	while not r:done() do
		local kind = r:u8()
		table.insert(kinds, kind)
		if kind == KIND_RESPONSE then
			r:varint()
			r:u8()
			r:u8()
		elseif kind == KIND_EVENT then
			r:varint()
			r:u8()
		else
			break
		end
	end
	return kinds
end

local function runTests()
	print("\n========== REMOTE WIRE TEST SUITE ==========\n")
	local me = Players.LocalPlayer
	local reports: { string } = {}
	asServer(function()
		Remote.setupServer()
		Remote.onSuspicious(function(_player, reason)
			table.insert(reports, reason)
		end)
		Remote.handle("wire:double", function(_player, payload: any)
			return payload * 2
		end)
		Remote.handle("wire:nothing", function()
			return nil
		end)
		Remote.handle("wire:boom", function()
			error("hidden")
		end)
	end)
	local requestEvent, eventsEvent = remotes()

	print("Test 1: batch round-trip")
	do
		local fires = 0
		local spy = requestEvent.OnServerEvent:Connect(function()
			fires += 1
		end)
		local results = {}
		for i = 1, 3 do
			task.spawn(function()
				results[i] = Remote.request("wire:double", i, 2)
			end)
		end
		task.wait(0.2)
		spy:Disconnect()
		assertEquals(table.concat(results, ","), "2,4,6", "every request gets its own answer")
		assertEquals(fires, 1, "and all three went out in one fire")
	end

	print("Test 2: fire has no reply")
	do
		local ran = false
		asServer(function()
			Remote.handle("wire:fired", function()
				ran = true
				return "ignored"
			end)
		end)
		local responses = 0
		local spy = eventsEvent.OnClientEvent:Connect(function(buf)
			for _, kind in kindsIn(buf) do
				if kind == KIND_RESPONSE then
					responses += 1
				end
			end
		end)
		Remote.fire("wire:fired", true)
		task.wait()
		task.wait()
		spy:Disconnect()
		assertTrue(ran, "the handler runs")
		assertEquals(responses, 0, "and nothing comes back")
	end

	print("Test 3: flush is capped at 60 Hz")
	do
		local fires = 0
		local seen = 0
		local spy = requestEvent.OnServerEvent:Connect(function(_player, buf)
			fires += 1
		end)
		asServer(function()
			Remote.handle("wire:count", function()
				seen += 1
				return nil
			end)
		end)
		task.wait()
		wire._clientTickForTest(1)
		fires = 0
		for _ = 1, 10 do
			Remote.fire("wire:count", 1)
			wire._clientTickForTest(1 / 240)
		end
		wire._clientTickForTest(1)
		task.wait()
		spy:Disconnect()
		assertTrue(fires <= 4, `ten 240 Hz frames fire Request at most 4 times (got {fires})`)
		assertEquals(seen, 10, "and every entry arrives")
	end

	print("Test 4: oversized batch is dropped")
	do
		task.wait(1.1)
		table.clear(reports)
		local ran = 0
		asServer(function()
			Remote.handle("wire:counted", function()
				ran += 1
				return nil
			end)
		end)
		local entries = {}
		for i = 1, 65 do
			entries[i] = { action = "wire:counted", reqId = 0, payload = i }
		end
		requestEvent:FireServer(rawRequests(entries))
		task.wait()
		assertEquals(ran, 0, "no handler runs")
		assertTrue(table.find(reports, "batch_too_large") ~= nil, "and it's reported as batch_too_large")

		task.wait(1.1)
		table.clear(reports)
		Remote.configure({ maxPayloadSize = 40 })
		local long = { { action = "wire:counted", reqId = 0, payload = 1 } }
		local buf, values = rawRequests(long)
		local padded = buffer.create(buffer.len(buf) + 50)
		buffer.copy(padded, 0, buf)
		requestEvent:FireServer(padded, values)
		task.wait()
		Remote.configure({ maxPayloadSize = 20000 })
		assertTrue(table.find(reports, "batch_too_large") ~= nil, "a buffer over maxPayloadSize is too")
	end

	print("Test 5: malformed batch")
	do
		local function sendsMalformed(...: any): boolean
			task.wait(1.1)
			table.clear(reports)
			local ok = pcall(requestEvent.FireServer, requestEvent, ...)
			task.wait()
			return ok and table.find(reports, "malformed") ~= nil
		end
		assertTrue(sendsMalformed("junk"), "a string is malformed")
		assertTrue(sendsMalformed({}), "so is a table")
		local buf, values = rawRequests({ { action = "wire:double", reqId = 1, payload = 1 } })
		local cut = buffer.create(buffer.len(buf) - 1)
		buffer.copy(cut, 0, buf, 0, buffer.len(cut))
		assertTrue(sendsMalformed(cut, values), "and a buffer cut short in the middle of an entry")
	end

	print("Test 6: client splits big frames")
	do
		local seen = 0
		asServer(function()
			Remote.handle("wire:many", function()
				seen += 1
				return nil
			end, { maxPerSecond = 1000 })
		end)
		Remote.configure({ maxRequestsPerSecond = 1000 })
		task.wait(1.1)
		local fires = 0
		local spy = requestEvent.OnServerEvent:Connect(function()
			fires += 1
		end)
		for i = 1, 130 do
			Remote.fire("wire:many", i)
		end
		task.wait()
		task.wait()
		assertEquals(seen, 130, "every entry arrives")
		assertEquals(fires, 3, "in batches of at most 64")

		Remote.configure({ maxBytesPerSecond = 1000000 })
		fires = 0
		for _ = 1, 3 do
			Remote.fire("wire:many", string.rep("x", 9000))
		end
		task.wait()
		task.wait()
		spy:Disconnect()
		Remote.configure({ maxRequestsPerSecond = 60, maxBytesPerSecond = 50000 })
		assertEquals(seen, 133, "big payloads arrive too")
		assertEquals(fires, 2, "split so a batch stays under maxPayloadSize")
	end

	print("Test 7: server-only kinds from a client")
	do
		task.wait(1.1)
		table.clear(reports)
		local w = codec.writer()
		w:u16(0)
		w:u8(0)
		w:u8(KIND_RESPONSE)
		w:varint(1)
		w:u8(1)
		w:valueSlot(1)
		requestEvent:FireServer(w:finish(), w.values)
		task.wait()
		assertTrue(table.find(reports, "malformed") ~= nil, "a response kind from a client is malformed")
	end

	print("Test 8: bare instance payload")
	do
		local got: { any } = {}
		local conn = Remote.on("wire:inst", function(value)
			table.insert(got, value == nil)
		end)
		local after = Remote.on("wire:after", function(value)
			table.insert(got, value)
		end)
		local part = Instance.new("Part")
		asServer(function()
			Remote.send(me, "wire:inst", part)
			Remote.send(me, "wire:after", "next")
		end)
		part:Destroy()
		task.wait()
		conn:Disconnect()
		after:Disconnect()
		assertEquals(#got, 2, "both entries arrive")
		assertEquals(got[2], "next", "and the one after the Instance lines up")
	end

	print("Test 9: slow entry doesn't block its batch")
	do
		local order = {}
		asServer(function()
			Remote.handle("wire:slow", function()
				task.wait(0.2)
				table.insert(order, "slow")
				return nil
			end)
			Remote.handle("wire:quick", function()
				table.insert(order, "quick")
				return nil
			end)
		end)
		Remote.fire("wire:slow", 1)
		Remote.fire("wire:quick", 1)
		task.wait(0.4)
		assertEquals(table.concat(order, ","), "quick,slow", "the quick one finishes first")
	end

	print("Test 10: nil payload and nil data")
	do
		local data, err = Remote.request("wire:nothing", nil, 2)
		assertEquals(data, nil, "nil data comes back")
		assertEquals(err, nil, "without an error")
		local _, boom = Remote.request("wire:boom", nil, 2)
		assertEquals(boom, "handler_error", "a failing handler is handler_error")
	end

	print("Test 11: send and sendAll keep order")
	do
		local got = {}
		local conn = Remote.on("wire:o", function(value)
			table.insert(got, value)
		end)
		asServer(function()
			Remote.send(me, "wire:o", 1)
			Remote.sendAll("wire:o", 2)
			Remote.send(me, "wire:o", 3)
			Remote.sendAll("wire:o", 4)
		end)
		task.wait(0.05)
		assertEquals(
			table.concat(got, ","),
			"1,2,3,4",
			`the client sees the server's call order (got {table.concat(got, ",")})`
		)

		table.clear(got)
		asServer(function()
			Remote.sendAll("wire:o", 1)
			Remote.send(me, "wire:o", 2)
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertEquals(table.concat(got, ","), "1,2", "a broadcast before the first send still comes first")
	end

	print("Test 12: broadcast serializes once")
	do
		local perPlayer, broadcasts = 0, 0
		local spy = eventsEvent.OnClientEvent:Connect(function(buf)
			if buffer.readu8(buf, 2) == 1 then
				broadcasts += 1
			else
				perPlayer += 1
			end
		end)
		asServer(function()
			Remote.sendAll("wire:b", 1)
			Remote.sendAll("wire:b", 2)
			Remote.sendAll("wire:b", 3)
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(broadcasts, 1, "three sendAlls go out as one broadcast batch")
		assertEquals(perPlayer, 0, "and nothing per player")
	end

	print("Test 13: a waiting batch holds later ones")
	do
		local got = {}
		local conn = Remote.on("wire:hold", function(value)
			table.insert(got, value)
		end)
		local function batch(frameNumber: number, broadcast: boolean, build: (any) -> ())
			local w = codec.writer()
			w:u16(frameNumber)
			w:u8(if broadcast then 1 else 0)
			build(w)
			eventsEvent:FireClient(me, w:finish(), w.values)
		end
		local function event(w: any, value: string)
			w:u8(9)
			table.insert(w.values, "wire:hold")
			w:valueSlot(value)
		end
		batch(60005, false, function(w)
			event(w, "a")
			w:u8(8)
			w:varint(1)
			event(w, "c")
		end)
		batch(60006, false, function(w)
			event(w, "d")
		end)
		batch(60005, true, function(w)
			event(w, "b")
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertEquals(table.concat(got, ","), "a,b,c,d", "nothing jumps ahead of a batch waiting for its broadcast")
	end

	print("Test 14: leaving player's queue is dropped")
	do
		local leaving = Instance.new("Player") :: any
		local fires = 0
		local spy = eventsEvent.OnClientEvent:Connect(function()
			fires += 1
		end)
		asServer(function()
			Remote.send(leaving, "wire:gone", 1)
		end)
		Players.PlayerRemoving:Fire(leaving)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(fires, 0, "nothing is sent to a player who left")
	end

	print("Test 15: requests use ids once known")
	do
		asServer(function()
			Remote.handle("wire:id", function()
				return true
			end)
		end)
		task.wait(0.05)
		local firstId: number? = nil
		local spy = requestEvent.OnServerEvent:Connect(function(_player, buf)
			local r = codec.reader(buf)
			r.at = 3
			if r:u8() == KIND_REQUEST then
				firstId = r:varint()
			end
		end)
		Remote.request("wire:id", nil, 2)
		spy:Disconnect()
		assertTrue(firstId ~= nil and firstId > 0, `the request carries a numeric id (got {firstId})`)
	end

	print("Test 16: name fallback before the map arrives")
	do
		wire._forgetIdsForTest()
		local firstId: number? = nil
		local spy = requestEvent.OnServerEvent:Connect(function(_player, buf)
			local r = codec.reader(buf)
			r.at = 3
			if r:u8() == KIND_REQUEST then
				firstId = r:varint()
			end
		end)
		local data = Remote.request("wire:id", nil, 2)
		spy:Disconnect()
		assertEquals(firstId, 0, "without the map the name is sent")
		assertEquals(data, true, "and the request still works")
	end

	print("Test 17: unknown action id")
	do
		task.wait(1.1)
		local replies: { any } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			local r = codec.reader(buf, if type(values) == "table" then values else nil)
			r.at = 3
			while not r:done() do
				local kind = r:u8()
				if kind ~= KIND_RESPONSE then
					break
				end
				local id = r:varint()
				r:u8()
				table.insert(replies, { id = id, value = r:valueSlot() })
			end
		end)
		local w = codec.writer()
		w:reserve(3)
		w:u8(KIND_REQUEST)
		w:varint(9999)
		w:varint(77)
		w:u8(0)
		w:valueSlot(nil)
		requestEvent:FireServer(w:finish())
		task.wait(0.05)
		spy:Disconnect()
		assertTrue(
			replies[1] ~= nil and replies[1].value == "unknown_action",
			"an id the server never gave out is unknown_action"
		)
	end

	print("Test 18: held until the id arrives")
	do
		local got = {}
		local late = Remote.on("wire:late", function(value)
			table.insert(got, value)
		end)
		local after = Remote.on("wire:after-late", function(value)
			table.insert(got, value)
		end)
		local w = codec.writer()
		w:u16(60100)
		w:u8(0)
		w:u8(KIND_EVENT)
		w:varint(900)
		w:valueSlot("first")
		w:u8(9)
		table.insert(w.values, "wire:after-late")
		w:valueSlot("second")
		eventsEvent:FireClient(me, w:finish(), w.values)
		task.wait(0.05)
		assertEquals(#got, 0, "nothing runs while the id is unknown")
		eventsEvent:SetAttribute("e900", "wire:late#0")
		task.wait(0.05)
		late:Disconnect()
		after:Disconnect()
		assertEquals(table.concat(got, ","), "first,second", "then both run, in order")
	end

	print("Test 19: held entries drop after 5 s")
	do
		local got = 0
		local conn = Remote.on("wire:never", function()
			got += 1
		end)
		local w = codec.writer()
		w:u16(60101)
		w:u8(0)
		w:u8(KIND_EVENT)
		w:varint(901)
		w:valueSlot("x")
		eventsEvent:FireClient(me, w:finish(), w.values)
		task.wait(5.1)
		conn:Disconnect()
		assertEquals(got, 0, "the entry never ran")
		assertEquals(wire._heldCountForTest(), 0, "and nothing is held anymore")
	end

	print("Test 20: held entries can be dropped")
	do
		local w = codec.writer()
		w:u16(60102)
		w:u8(0)
		w:u8(KIND_EVENT)
		w:varint(902)
		w:valueSlot("x")
		eventsEvent:FireClient(me, w:finish(), w.values)
		task.wait(0.05)
		assertEquals(wire._heldCountForTest(), 1, "the batch is held")
		local ok = pcall(wire._resetForTest)
		assertTrue(ok and wire._heldCountForTest() == 0, "and resetting drops it without an error")
	end

	local SNAPSHOT = {
		id = "integer 1..99",
		hp = "integer 0..1000",
		ammo = "integer 0..30",
		cf = "CFrame -4096..4096 step 0.01",
		running = "boolean",
		crouching = "boolean",
		weapon = "AK47|M4|Pistol",
	}
	local function snapshot(i: number): any
		return {
			id = i,
			hp = 500,
			ammo = 12,
			cf = CFrame.new(i, 5, -i, 0.1, 0.7, 0.1, 0.7),
			running = i % 2 == 0,
			crouching = false,
			weapon = "M4",
		}
	end

	print("Test 21: typed event round-trip")
	do
		local Snap = (Remote :: any).event("wire:snap", SNAPSHOT)
		assertEquals((Remote :: any).event("wire:snap", SNAPSHOT), Snap, "declaring twice gives the same event")
		local differs = pcall((Remote :: any).event, "wire:snap", { id = "integer" })
		assertEquals(differs, false, "a different schema for the same name errors")
		local got: any = nil
		local conn = Snap.on(function(value)
			got = value
		end)
		asServer(function()
			Snap.sendAll(snapshot(7))
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertTrue(got ~= nil and got.id == 7 and got.weapon == "M4" and got.hp == 500, "the value arrives")
		assertTrue(got and math.abs(got.cf.Position.X - 7) < 0.006, "with its CFrame within a step")
	end

	print("Test 22: typed is smaller")
	do
		local Snap = (Remote :: any).event("wire:snap", SNAPSHOT)
		local typedBytes, untypedBytes = 0, 0
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			if typedBytes == 0 then
				typedBytes = buffer.len(buf)
			else
				untypedBytes = buffer.len(buf)
					+ (if type(values) == "table" then #game:GetService("HttpService"):JSONEncode(values) else 0)
			end
		end)
		asServer(function()
			for i = 1, 30 do
				Snap.sendAll(snapshot(i))
			end
		end)
		task.wait(0.05)
		asServer(function()
			for i = 1, 30 do
				Remote.sendAll(
					"wire:untyped",
					{ id = i, hp = 500, ammo = 12, running = true, crouching = false, weapon = "M4" }
				)
			end
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertTrue(typedBytes > 0 and typedBytes <= 30 * 26, `30 typed snapshots take {typedBytes} bytes`)
		assertTrue(untypedBytes > typedBytes, "less than the same data untyped")
	end

	print("Test 23: out of range send fails")
	do
		local Snap = (Remote :: any).event("wire:snap", SNAPSHOT)
		local bad = snapshot(1)
		bad.hp = 5000
		local err
		asServer(function()
			err = Snap.sendAll(bad)
		end)
		assertEquals(err, "out_of_range", "the send returns out_of_range")
	end

	print("Test 24: schema mismatch")
	do
		local Mm = (Remote :: any).event("wire:mm", { n = "integer 0..9" })
		local heard = 0
		local conn = Mm.on(function()
			heard += 1
		end)
		asServer(function()
			Mm.sendAll({ n = 1 })
		end)
		task.wait(0.05)
		assertEquals(heard, 1, "a matching schema is heard")
		local mmId = wire.nameId("wire:mm", codec.compile({ n = "integer 0..9" }).hash)
		eventsEvent:SetAttribute(`e{mmId}`, "wire:mm#1")
		task.wait(0.05)
		asServer(function()
			Mm.sendAll({ n = 2 })
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertEquals(heard, 1, "a mismatched one is dropped")

		local Mma = (Remote :: any).action("wire:mma", { payload = "integer 0..9" })
		asServer(function()
			Mma.handle(function(_player, n)
				return n
			end)
		end)
		task.wait(0.05)
		assertEquals(Mma.request(3, 2), 3, "a typed request goes through")
		wire._setClientHashForTest("wire:mma", 1)
		local _, err = Mma.request(3, 2)
		assertEquals(err, "schema_mismatch", "until the schemas differ")
	end

	print("Test 25: typed request payload")
	do
		local Buy = (Remote :: any).action("wire:buy", { payload = { id = "string 1..32", amount = "integer 1..99" } })
		local seen: any = nil
		asServer(function()
			Buy.handle(function(_player, payload)
				seen = payload
				return true
			end)
		end)
		task.wait(0.05)
		assertEquals(Buy.request({ id = "sword", amount = 2 }, 2), true, "the request is answered")
		assertTrue(seen and seen.id == "sword" and seen.amount == 2, "with its payload intact")
		assertEquals(
			Buy.fire({ id = "sword", amount = 500 }),
			"out_of_range",
			"the client refuses a value out of range"
		)

		task.wait(1.1)
		table.clear(reports)
		local wide = codec.compile({ id = "string 1..32", amount = "integer 0..255" })
		local w = codec.writer()
		w:reserve(3)
		w:u8(KIND_REQUEST)
		w:varint(0)
		table.insert(w.values, "wire:buy")
		w:varint(5)
		w:u8(1)
		codec.packFramed(w, wide, { id = "sword", amount = 200 })
		w:u8(KIND_REQUEST)
		w:varint(0)
		table.insert(w.values, "wire:buy")
		w:varint(0)
		w:u8(1)
		codec.packFramed(w, wide, { id = "shield", amount = 3 })
		seen = nil
		requestEvent:FireServer(w:finish(), w.values)
		task.wait(0.05)
		assertTrue(table.find(reports, "invalid_payload") ~= nil, "a payload outside the server's schema is refused")
		assertTrue(table.find(reports, "malformed") == nil, "without calling the whole batch malformed")
		assertTrue(seen and seen.id == "shield", "and the next entry in the batch still runs")
	end

	print("Test 26: instances keep their location check")
	do
		local Place = (Remote :: any).action("wire:place", { payload = { part = "BasePart in Workspace" } })
		local ran = false
		asServer(function()
			Place.handle(function()
				ran = true
				return true
			end)
		end)
		task.wait(1.1)
		local loose = Instance.new("Part")
		local plain = codec.compile({ part = "BasePart" })
		local w = codec.writer()
		w:reserve(3)
		w:u8(KIND_REQUEST)
		w:varint(0)
		table.insert(w.values, "wire:place")
		w:varint(6)
		w:u8(1)
		codec.packFramed(w, plain, { part = loose })
		local replies: { any } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			local r = codec.reader(buf, if type(values) == "table" then values else nil)
			r.at = 3
			if r:u8() == KIND_RESPONSE then
				r:varint()
				r:u8()
				table.insert(replies, r:valueSlot())
			end
		end)
		requestEvent:FireServer(w:finish(), w.values, w.instances)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(ran, false, "a part outside Workspace never reaches the handler")
		assertEquals(replies[1], "invalid_payload", "and is refused")
		loose:Destroy()
	end

	print("Test 27: undeclared typed entry is skipped")
	do
		local got = {}
		local conn = Remote.on("wire:after-typed", function(value)
			table.insert(got, value)
		end)
		eventsEvent:SetAttribute("e950", "wire:undeclared#123")
		task.wait(0.05)
		local w = codec.writer()
		w:u16(60200)
		w:u8(0)
		w:u8(1)
		w:varint(950)
		codec.packFramed(w, codec.compile({ n = "integer 0..9" }), { n = 4 })
		w:u8(9)
		table.insert(w.values, "wire:after-typed")
		w:valueSlot("next")
		eventsEvent:FireClient(me, w:finish(), w.values)
		task.wait(0.05)
		conn:Disconnect()
		assertEquals(got[1], "next", "the entry after it still arrives")
	end

	print("Test 28: missing instance drops one entry")
	do
		local Hit = (Remote :: any).event("wire:hit", { part = "BasePart" })
		local hits = 0
		local got = {}
		local hitConn = Hit.on(function()
			hits += 1
		end)
		local conn = Remote.on("wire:after-hit", function(value)
			table.insert(got, value)
		end)
		local part = Instance.new("Part")
		local id
		asServer(function()
			id = wire.nameId("wire:hit", codec.compile({ part = "BasePart" }).hash)
		end)
		task.wait(0.05)
		local w = codec.writer()
		w:u16(60201)
		w:u8(0)
		w:u8(1)
		w:varint(id)
		codec.packFramed(w, codec.compile({ part = "BasePart" }), { part = part })
		w:u8(9)
		table.insert(w.values, "wire:after-hit")
		w:valueSlot("next")
		eventsEvent:FireClient(me, w:finish(), w.values, { {} })
		task.wait(0.05)
		hitConn:Disconnect()
		conn:Disconnect()
		assertEquals(hits, 0, "an entry whose Instance didn't replicate is dropped")
		assertEquals(got[1], "next", "and the next entry still arrives")
		part:Destroy()
	end

	print("Test 29: typed client fire")
	do
		local Shoot = (Remote :: any).action("wire:shoot", { payload = { at = "Vector3" } })
		local at: any = nil
		asServer(function()
			Shoot.handle(function(_player, payload)
				at = payload.at
				return nil
			end)
		end)
		task.wait(0.05)
		assertEquals(Shoot.fire({ at = Vector3.new(1, 2, 3) }), nil, "the fire is sent")
		task.wait(0.05)
		assertEquals(at, Vector3.new(1, 2, 3), "and reaches the handler")
	end

	print("Test 30: sent batches are cleared and reused")
	do
		asServer(function()
			Remote.send(me, "wire:pooled", { big = string.rep("x", 100) })
			Remote.send(me, "wire:pooled", Instance.new("Part"))
		end)
		task.wait(0.05)
		local pool = wire._poolForTest()
		assertTrue(#pool > 0, "a sent batch goes back to the pool")
		local clean = true
		for _, w in pool do
			if w.len ~= 0 or #w.values > 0 or #w.instances > 0 then
				clean = false
			end
		end
		assertTrue(clean, "with its buffer and side arrays cleared")
	end

	print("Test 31: pool is capped")
	do
		local fakes = {}
		for i = 1, 1000 do
			fakes[i] = Instance.new("Player") :: any
		end
		asServer(function()
			for _, player in fakes do
				Remote.send(player, "wire:many-players", 1)
			end
		end)
		task.wait(0.05)
		assertTrue(#wire._poolForTest() <= 256, `the pool keeps at most 256 batches (has {#wire._poolForTest()})`)
	end

	print("Test 32: payloads aren't touched")
	do
		local payload = { a = 1, b = { c = 2 } }
		asServer(function()
			Remote.send(me, "wire:untouched", payload)
		end)
		task.wait(0.05)
		assertTrue(payload.a == 1 and payload.b.c == 2, "the caller's table keeps its fields")
	end

	print("Test 33: maxBatchSize 0 turns the cap off")
	do
		Remote.configure({ maxBatchSize = 0 })
		local data, err = Remote.request("wire:double", 4, 2)
		Remote.configure({ maxBatchSize = 64 })
		assertEquals(err, nil, "requests still go through")
		assertEquals(data, 8, "and get their answer")
	end

	print("Test 34: a missing broadcast doesn't stall the client")
	do
		local got = {}
		local conn = Remote.on("wire:stall", function(value)
			table.insert(got, value)
		end)
		local function batch(frameNumber: number, build: (any) -> ())
			local w = codec.writer()
			w:u16(frameNumber)
			w:u8(0)
			build(w)
			eventsEvent:FireClient(me, w:finish(), w.values)
		end
		local function event(w: any, value: string)
			w:u8(9)
			table.insert(w.values, "wire:stall")
			w:valueSlot(value)
		end
		batch(61000, function(w)
			event(w, "a")
			w:u8(8)
			w:varint(1)
			event(w, "b")
		end)
		batch(61001, function(w)
			event(w, "c")
		end)
		task.wait(5.2)
		conn:Disconnect()
		assertEquals(table.concat(got, ","), "a,b,c", "after the wait the rest of the queue still applies")
	end

	print("Test 35: a name used untyped first still gets its schema")
	do
		asServer(function()
			Remote.sendAll("wire:late-typed", 1)
		end)
		task.wait(0.05)
		local Late = (Remote :: any).event("wire:late-typed", { n = "integer 0..9" })
		local got: any = nil
		local conn = Late.on(function(value)
			got = value
		end)
		asServer(function()
			Late.sendAll({ n = 4 })
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertTrue(got ~= nil and got.n == 4, "the typed event arrives")
	end

	print("Test 36: unused side-array entries are malformed")
	do
		task.wait(1.1)
		table.clear(reports)
		local w = codec.writer()
		w:reserve(3)
		w:u8(KIND_REQUEST)
		w:varint(0)
		table.insert(w.values, "wire:buy")
		w:varint(0)
		w:u8(0)
		w:valueSlot(1)
		table.insert(w.values, string.rep("x", 100))
		requestEvent:FireServer(w:finish(), w.values)
		task.wait(0.05)
		assertTrue(table.find(reports, "malformed") ~= nil, "extra values nothing points to are refused")
	end

	print("Test 37: failed packs leave nothing behind")
	do
		local Bad = (Remote :: any).action("wire:bad", { payload = "integer 0..9" })
		local Ping = (Remote :: any).event("wire:ping", "integer 0..9")
		asServer(function()
			Bad.handle(function()
				return true
			end)
		end)
		task.wait(0.05)
		local toServer = 0
		local serverConn = requestEvent.OnServerEvent:Connect(function()
			toServer += 1
		end)
		assertEquals(Bad.fire(50), "out_of_range", "a request that won't pack is refused")
		task.wait(0.05)
		serverConn:Disconnect()
		assertEquals(toServer, 0, "and no empty batch goes to the server")

		local toClient = 0
		local clientConn = eventsEvent.OnClientEvent:Connect(function()
			toClient += 1
		end)
		asServer(function()
			Ping.send(me, 50)
		end)
		task.wait(0.05)
		assertEquals(toClient, 0, "a send that won't pack fires nothing")
		asServer(function()
			Remote.sendAll("wire:ping-plain", 1)
			Ping.send(me, 50)
		end)
		task.wait(0.05)
		clientConn:Disconnect()
		assertEquals(toClient, 1, "and leaves no stray marker batch beside a broadcast")
	end

	print("Test 38: refused typed sends leave the frame as if never made")
	do
		local Tick = (Remote :: any).event("wire:tick", "integer 0..9")
		local heard: { number } = {}
		local sizes: { number } = {}
		local conn = Tick.on(function(n)
			table.insert(heard, n)
		end)
		local spy = eventsEvent.OnClientEvent:Connect(function(buf)
			table.insert(sizes, buffer.len(buf))
		end)
		local errs: { any } = {}
		asServer(function()
			Tick.send(me, 1)
			table.insert(errs, Tick.send(me, 50))
			Tick.sendAll(2)
			table.insert(errs, Tick.sendAll(50))
			Tick.send(me, 3)
		end)
		task.wait(0.05)
		local refusedSizes = table.clone(sizes)
		table.clear(sizes)
		asServer(function()
			Tick.send(me, 1)
			Tick.sendAll(2)
			Tick.send(me, 3)
		end)
		task.wait(0.05)
		spy:Disconnect()
		conn:Disconnect()
		assertEquals(errs[1], "out_of_range", "a refused send returns its error")
		assertEquals(errs[2], "out_of_range", "a refused sendAll returns its error")
		assertEquals(table.concat(heard, ","), "1,2,3,1,2,3", "only the good values arrive, in order")
		assertEquals(
			table.concat(refusedSizes, ","),
			table.concat(sizes, ","),
			"the batches match a frame without them"
		)

		local ok, err = pcall(Tick.sendAll, 1)
		assertEquals(ok, false, "sendAll off the server errors")
		assertTrue(string.find(tostring(err), "sendAll() runs on the server", 1, true) ~= nil, tostring(err))
		ok, err = pcall(Tick.send, me, 1)
		assertTrue(not ok and string.find(tostring(err), "send() runs on the server", 1, true) ~= nil, tostring(err))
	end

	print("\n========== REMOTE WIRE TESTS COMPLETE ==========\n")
end

return runTests
