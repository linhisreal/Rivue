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
		wire._clientFlushTick(1)
		fires = 0
		for _ = 1, 10 do
			Remote.fire("wire:count", 1)
			wire._clientFlushTick(1 / 240)
		end
		wire._clientFlushTick(1)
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
		wire._forgetIds()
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
		assertEquals(wire._heldCount(), 0, "and nothing is held anymore")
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
		assertEquals(wire._heldCount(), 1, "the batch is held")
		local ok = pcall(wire._resetForTest)
		assertTrue(ok and wire._heldCount() == 0, "and resetting drops it without an error")
	end

	print("\n========== REMOTE WIRE TESTS COMPLETE ==========\n")
end

return runTests
