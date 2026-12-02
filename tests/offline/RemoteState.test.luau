--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

-- offline only: replicated state with private fields, deltas and destroy, both sides in one VM

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Remote = require(ReplicatedStorage:WaitForChild("RivueRemote")) :: any
local codec = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("codec")) :: any
local wire = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("wire")) :: any
local context = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("context")) :: any

local TestSupport = require(ReplicatedStorage:WaitForChild("TestSupport"))
local assertEquals = TestSupport.assertEquals
local assertTrue = TestSupport.assertTrue
local asServer = TestSupport.asServer

local KIND_STATE_DELTA = 6

--- every state delta in a server batch, decoded
local function deltasIn(buf: buffer, values: any): { any }
	local found = {}
	local r = codec.reader(buf, if type(values) == "table" then values else nil)
	r.at = 3
	while not r:done() do
		local kind = r:u8()
		if kind == KIND_STATE_DELTA then
			r:varint()
			r:varint()
			r:varint()
			table.insert(found, r:nextValue())
		elseif kind == 5 then
			r:varint()
			r:varint()
			r:valueSlot()
		elseif kind == 2 or kind == 9 then
			if kind == 9 then
				r:nextValue()
			else
				r:varint()
			end
			r:valueSlot()
		elseif kind == 8 or kind == 7 then
			r:varint()
		elseif kind == 4 then
			r:varint()
			r:u8()
			r:valueSlot()
		else
			break
		end
	end
	return found
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function runTests()
	print("\n========== REMOTE STATE TEST SUITE ==========\n")
	local me = Players.LocalPlayer
	local eventsEvent: RemoteEvent

	print("Test 1: private keys never reach the client")
	local profile: any
	do
		asServer(function()
			profile = Remote.state("state:p", { coins = 1, token = "s" }, { private = { "token" } })
		end)
		eventsEvent = ReplicatedStorage:WaitForChild("RemoteEvents"):WaitForChild("Events") :: RemoteEvent
		local synced = Remote.getState("state:p")
		assertEquals(synced.coins, 1, "the public part syncs")
		assertEquals(synced.token, nil, "the private key doesn't, through the join snapshot")
		asServer(function()
			profile.set({ coins = 2, token = "t" })
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:p").token, nil, "nor through set")
		asServer(function()
			profile.setFor(me, { coins = 3, token = "u" })
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:p").coins, 3, "setFor arrives")
		assertEquals(Remote.getState("state:p").token, nil, "without the private key")
		asServer(function()
			assertEquals(profile.get(me).token, "u", "the server still sees it")
			profile.setFor(me, nil)
		end)
		task.wait(0.05)
	end

	print("Test 2: private-only change sends nothing")
	do
		local heard = 0
		local conn = Remote.onState("state:p", function()
			heard += 1
		end)
		task.wait(0.05)
		heard = 0
		local frames = 0
		local spy = eventsEvent.OnClientEvent:Connect(function()
			frames += 1
		end)
		asServer(function()
			profile.set({ coins = 2, token = "changed" })
		end)
		task.wait(0.05)
		spy:Disconnect()
		conn:Disconnect()
		assertEquals(heard, 0, "listeners don't fire")
		assertEquals(frames, 0, "and nothing is sent")
	end

	print("Test 3: caller's table is not changed")
	do
		local value = { coins = 4, token = "keep" }
		asServer(function()
			profile.set(value)
		end)
		assertEquals(value.token, "keep", "set doesn't strip the caller's table")
		task.wait(0.05)
	end

	print("Test 4: deltas carry only changes")
	do
		local wide: any
		local initial = {}
		for i = 1, 10 do
			initial[`k{i}`] = i
		end
		asServer(function()
			wide = Remote.state("state:wide", initial)
		end)
		task.wait(0.05)
		Remote.getState("state:wide")
		local deltas: { any } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			for _, delta in deltasIn(buf, values) do
				table.insert(deltas, delta)
			end
		end)
		local nextValue = table.clone(initial)
		nextValue.k3 = 300
		asServer(function()
			wide.set(nextValue)
		end)
		task.wait(0.05)
		local last = deltas[#deltas]
		assertTrue(last ~= nil and count(last.changed) == 1 and last.changed.k3 == 300, "one changed key is sent")
		assertEquals(last and last.removed, false, "and nothing removed")
		local smaller = table.clone(nextValue)
		smaller.k10 = nil
		asServer(function()
			wide.set(smaller)
		end)
		task.wait(0.05)
		spy:Disconnect()
		last = deltas[#deltas]
		assertTrue(
			last ~= nil and type(last.removed) == "table" and last.removed[1] == "k10",
			"a removed key is listed"
		)
		local client = Remote.getState("state:wide")
		assertEquals(client.k3, 300, "the client applies the change")
		assertEquals(client.k10, nil, "and the removal")
		assertEquals(client.k1, 1, "keeping the rest")
	end

	print("Test 5: version gap resyncs")
	do
		local gap: any
		asServer(function()
			gap = Remote.state("state:d", { a = 1, b = 1 })
		end)
		task.wait(0.05)
		Remote.getState("state:d")
		task.wait(1.1)
		local syncs = 0
		local stop
		asServer(function()
			stop = Remote.use(function(_player, action)
				if action == "__rivueStateSync" then
					syncs += 1
				end
				return true
			end)
		end)
		wire._dropNextForTest("state:d")
		asServer(function()
			gap.set({ a = 2, b = 1 })
		end)
		task.wait(0.05)
		asServer(function()
			gap.set({ a = 2, b = 3 })
		end)
		task.wait(0.2)
		stop()
		assertEquals(syncs, 1, "a missed delta makes the client load the state again once")
		local value = Remote.getState("state:d")
		assertTrue(value.a == 2 and value.b == 3, "and it ends up equal to the server")
	end

	print("Test 6: another player's setFor doesn't resync me")
	do
		local shared: any
		local other = Instance.new("Player") :: any
		asServer(function()
			shared = Remote.state("state:s", { n = 1 })
		end)
		task.wait(0.05)
		Remote.getState("state:s")
		task.wait(1.1)
		local syncs = 0
		local stop
		asServer(function()
			stop = Remote.use(function(_player, action)
				if action == "__rivueStateSync" then
					syncs += 1
				end
				return true
			end)
			shared.setFor(other, { n = 99 })
			shared.set({ n = 2 })
		end)
		task.wait(0.2)
		stop()
		assertEquals(syncs, 0, "no resync")
		assertEquals(Remote.getState("state:s").n, 2, "and the change applies")
	end

	print("Test 7: private on a number state is ignored")
	do
		local num: any
		asServer(function()
			num = Remote.state("state:n", 5, { private = { "x" } })
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:n"), 5, "a number syncs as is")
		asServer(function()
			num.set({ x = 1, y = 2 })
		end)
		task.wait(0.05)
		local value = Remote.getState("state:n")
		assertTrue(type(value) == "table" and value.y == 2 and value.x == nil, "a table set later is stripped")
	end

	print("Test 8: one ref per state")
	do
		local a = Remote.useState("state:p")
		local b = Remote.useState("state:p")
		assertTrue(a == b, "every call without a default gets the same ref")
		assertEquals(a.value.coins, Remote.getState("state:p").coins, "holding the state's value")
		local before = a.value
		pcall(function()
			a.value = { coins = -1 }
		end)
		assertEquals(a.value, before, "writing to it doesn't change it")
	end

	print("Test 9: defaults stay per caller")
	do
		assertEquals(Remote.useState("state:missing", 1).value, 1, "one caller's default")
		assertEquals(Remote.useState("state:missing", 2).value, 2, "doesn't leak into another's")
	end

	print("Test 10: destroy evicts")
	do
		local temp: any
		asServer(function()
			temp = Remote.state("state:temp", { round = 1 })
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:temp").round, 1, "the state is there")
		local heard: { any } = {}
		local conn = Remote.onState("state:temp", function(value)
			table.insert(heard, value == nil)
		end)
		asServer(function()
			temp.destroy()
			assertTrue(not pcall(temp.set, { round = 2 }), "a destroyed state can't be set")
		end)
		task.wait(0.05)
		conn:Disconnect()
		assertEquals(Remote.getState("state:temp"), nil, "the client forgets it")
		assertEquals(heard[#heard], true, "and listeners hear nil")
		local again = true
		asServer(function()
			again = pcall(Remote.state, "state:temp", { round = 9 })
		end)
		assertTrue(again, "the name can be used again")
		task.wait(0.05)
	end

	print("Test 11: recreated state reaches the shared ref")
	do
		local first: any
		asServer(function()
			first = Remote.state("state:r", 1)
		end)
		task.wait(0.05)
		local ref = Remote.useState("state:r")
		task.wait(0.05)
		assertEquals(ref.value, 1, "the ref holds the first value")
		asServer(function()
			first.destroy()
		end)
		task.wait(0.05)
		assertEquals(ref.value, nil, "is cleared when the state goes away")
		asServer(function()
			Remote.state("state:r", 7)
		end)
		task.wait(0.05)
		assertEquals(ref.value, 7, "and picks up the new state with the same name")
	end

	print("Test 12: works without RivueUI")
	do
		local rivue = context.findRivue()
		context._setRivueForTest(nil)
		local plain: any
		asServer(function()
			plain = Remote.state("state:plain", "a")
		end)
		task.wait(0.05)
		local heard: any = nil
		local conn = Remote.onState("state:plain", function(value)
			heard = value
		end)
		asServer(function()
			plain.set("b")
		end)
		task.wait(0.05)
		conn:Disconnect()
		context._setRivueForTest(rivue)
		assertEquals(Remote.getState("state:plain"), "b", "getState works")
		assertEquals(heard, "b", "and so does onState")
	end

	print("Test 13: array states stay in sync")
	do
		local arr: any
		asServer(function()
			arr = Remote.state("state:arr", { 10, 20, 30 })
		end)
		task.wait(0.05)
		asServer(function()
			arr.set({ 10, 25, 30 })
		end)
		task.wait(0.05)
		asServer(function()
			arr.set({ 10, 26, 30 })
		end)
		task.wait(0.05)
		local value = Remote.getState("state:arr")
		assertTrue(value[2] == 26 and value[1] == 10 and value[3] == 30, `the client has every change (got {value[2]})`)
	end

	print("Test 14: setFor on a player who left is ignored")
	do
		local s: any
		local gone = Instance.new("Player") :: any
		asServer(function()
			s = Remote.state("state:left", { n = 1 })
			s.setFor(gone, { n = 5 })
		end)
		assertEquals(s.get(gone).n, 1, "the departed player keeps no override")
		local deltas = 0
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			deltas += #deltasIn(buf, values)
		end)
		task.wait(0.05)
		deltas = 0
		asServer(function()
			s.set({ n = 2 })
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(Remote.getState("state:left").n, 2, "and set still reaches everyone")
	end

	print("Test 15: a join doesn't turn the next set into a full resend")
	do
		local j: any
		asServer(function()
			j = Remote.state("state:join", { a = 1, b = 2 })
		end)
		task.wait(1.1)
		Remote.request("__rivueStateSync", nil, 2)
		local deltas = 0
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			deltas += #deltasIn(buf, values)
		end)
		asServer(function()
			j.set({ a = 1, b = 3 })
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(deltas, 1, "the set after a sync is still a delta")
		assertEquals(Remote.getState("state:join").b, 3, "and applies")
	end

	print("\n========== REMOTE STATE TESTS COMPLETE ==========\n")
end

return runTests
