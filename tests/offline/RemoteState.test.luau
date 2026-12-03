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

	local Rivue = context.findRivue()
	local hud: any
	local hudRef: any

	print("Test 16: one key re-runs one reader")
	do
		asServer(function()
			hud = Remote.state("state:hud", { coins = 0, hp = 100 })
		end)
		task.wait(0.05)
		hudRef = Remote.useState("state:hud")
		local coinRuns, hpRuns = 0, 0
		local coins = Rivue.computed(function()
			coinRuns += 1
			return hudRef.value and hudRef.value.coins
		end)
		local hp = Rivue.computed(function()
			hpRuns += 1
			return hudRef.value and hudRef.value.hp
		end)
		local _ = coins.value, hp.value
		local coinsBefore, hpBefore = coinRuns, hpRuns
		asServer(function()
			hud.set({ coins = 1, hp = 100 })
		end)
		task.wait(0.05)
		local _ = coins.value, hp.value
		assertEquals(coinRuns - coinsBefore, 1, "the coins reader re-runs")
		assertEquals(hpRuns - hpBefore, 0, "the hp reader doesn't")
		assertEquals(hudRef.value.coins, 1, "and the ref has the new value")
	end

	print("Test 17: the ref keeps its table")
	do
		local before = hudRef.value
		local cellBefore = Remote.getState("state:hud")
		asServer(function()
			hud.set({ coins = 2, hp = 100 })
		end)
		task.wait(0.05)
		assertTrue(hudRef.value == before, "the ref holds the same table")
		assertTrue(Remote.getState("state:hud") ~= cellBefore, "while getState hands out a new one")
		pcall(function()
			hudRef.value.coins = -1
		end)
		assertEquals(hudRef.value.coins, 2, "and UI code can't write to it")
	end

	print("Test 18: a removed key that comes back arrives")
	do
		asServer(function()
			hud.set({ coins = 2 })
		end)
		task.wait(0.05)
		assertEquals(hudRef.value.hp, nil, "the removed key is gone")
		asServer(function()
			hud.set({ coins = 2, hp = 5 })
		end)
		task.wait(0.05)
		assertEquals(hudRef.value.hp, 5, "and comes back")
	end

	print("Test 19: shape changes replace the ref's value")
	do
		local shape: any
		asServer(function()
			shape = Remote.state("state:shape", { a = 1 })
		end)
		task.wait(0.05)
		local ref = Remote.useState("state:shape")
		local runs = 0
		local whole = Rivue.computed(function()
			runs += 1
			return ref.value
		end)
		local _ = whole.value
		asServer(function()
			shape.set(7)
		end)
		task.wait(0.05)
		assertEquals(ref.value, 7, "a number replaces the table")
		asServer(function()
			shape.set({ a = 2 })
		end)
		task.wait(0.05)
		assertEquals(ref.value.a, 2, "a table replaces the number")
		local before = runs
		asServer(function()
			shape.set({ 1, 2 })
		end)
		task.wait(0.05)
		local _ = whole.value
		assertEquals(ref.value[2], 2, "an array replaces the keyed table")
		assertEquals(runs - before, 1, "and readers of the whole value re-run")
	end

	print("Test 20: a nested table changed in place is still sent")
	do
		local inv = { a = { n = 1 }, b = { n = 2 } }
		local st: any
		asServer(function()
			st = Remote.state("state:inv", inv)
		end)
		task.wait(0.05)
		local sent: { any } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			for _, delta in deltasIn(buf, values) do
				table.insert(sent, delta)
			end
		end)
		inv.a.n = 5
		asServer(function()
			st.set(inv)
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(Remote.getState("state:inv").a.n, 5, "the change arrives")
		assertEquals(#sent, 1, "as one delta")
		assertEquals(count(sent[1].changed), 1, "carrying only the changed key")
		assertEquals(sent[1].changed.a.n, 5, "with its new value")
	end

	print("Test 21: one key growing past the limit is refused")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:limit", { a = "x", b = "y", c = "z" })
		end)
		task.wait(0.05)
		Remote.configure({ maxPayloadSize = 400 })
		local err: any
		asServer(function()
			err = st.set({ a = string.rep("x", 500), b = "y", c = "z" })
		end)
		Remote.configure({ maxPayloadSize = 20000 })
		task.wait(0.05)
		assertEquals(err, "payload_too_large", "the set is refused")
		assertEquals(Remote.getState("state:limit").a, "x", "and the client keeps the old value")
	end

	print("Test 22: a bad value in one key is refused")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:bad", { a = 1, b = 2 })
		end)
		task.wait(0.05)
		local err: any
		asServer(function()
			err = st.set({ a = 1, b = math.huge })
		end)
		task.wait(0.05)
		assertEquals(err, "payload_bad_number", "the set is refused")
		assertEquals(Remote.getState("state:bad").b, 2, "and the client keeps the old value")
		asServer(function()
			err = st.set({ a = 3, b = 2 })
		end)
		task.wait(0.05)
		assertEquals(err, nil, "a good set after it goes through")
		assertEquals(Remote.getState("state:bad").a, 3, "and arrives")
	end

	local other = Instance.new("Folder")
	other.Name = "OtherPlayer"
	local getPlayers = Players.GetPlayers
	Players.GetPlayers = function()
		return { me, other }
	end

	print("Test 23: players following the shared value get its delta")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:split", { a = 1, b = 1 })
			st.setFor(other, { a = 9, b = 9 })
		end)
		task.wait(0.05)
		local sent: { any } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			for _, delta in deltasIn(buf, values) do
				table.insert(sent, delta)
			end
		end)
		asServer(function()
			st.set({ a = 2, b = 1 })
			st.set({ a = 3, b = 1 })
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(Remote.getState("state:split").a, 3, "the shared value arrives")
		assertEquals(#sent, 2, "as one delta per set")
		assertEquals(count(sent[2].changed), 1, "each carrying only the changed key")
		assertEquals(st.get(other).a, 9, "and the override stays")
	end

	print("Test 24: clearing an override rejoins the shared value")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:rejoin", { a = 1, b = 1 })
			st.setFor(other, { a = 9, b = 9 })
			st.setFor(me, { a = 5, b = 5 })
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:rejoin").a, 5, "the override arrives")
		asServer(function()
			st.setFor(me, nil)
		end)
		task.wait(0.05)
		assertEquals(Remote.getState("state:rejoin").a, 1, "clearing it brings back the shared value")
		local full = 0
		local gaps: { number } = {}
		local spy = eventsEvent.OnClientEvent:Connect(function(buf, values)
			local r = codec.reader(buf, if type(values) == "table" then values else nil)
			r.at = 3
			local kind = r:u8()
			if kind == 5 then
				full += 1
			elseif kind == KIND_STATE_DELTA then
				r:varint()
				local version = r:varint()
				local base = r:varint()
				table.insert(gaps, version - base)
			end
		end)
		asServer(function()
			st.set({ a = 2, b = 1 })
		end)
		task.wait(0.05)
		asServer(function()
			st.set({ a = 3, b = 1 })
		end)
		task.wait(0.05)
		spy:Disconnect()
		assertEquals(Remote.getState("state:rejoin").a, 3, "later shared sets arrive")
		assertEquals(full, 0, "as deltas, without a full resend")
		assertEquals(#gaps, 2, "one per set")
		assertEquals(gaps[2], 1, "and the second follows the shared versions with no gap")
	end

	Players.GetPlayers = getPlayers

	print("Test 25: every key fits but the total doesn't")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:total", { a = string.rep("x", 150), b = string.rep("y", 150) })
		end)
		task.wait(0.05)
		Remote.configure({ maxPayloadSize = 400 })
		local err: any
		asServer(function()
			err = st.set({ a = string.rep("x", 250), b = string.rep("y", 150) })
		end)
		Remote.configure({ maxPayloadSize = 20000 })
		task.wait(0.05)
		assertEquals(err, "payload_too_large", "the set is refused")
		assertEquals(#Remote.getState("state:total").a, 150, "and the client keeps the old value")
	end

	print("Test 26: private keys are still checked")
	do
		local st: any
		asServer(function()
			st = Remote.state("state:secret", { coins = 1, token = "s" }, { private = { "token" } })
		end)
		task.wait(0.05)
		local loop: any = {}
		loop.self = loop
		local err: any
		asServer(function()
			err = st.set({ coins = 2, token = loop })
		end)
		assertEquals(err, "payload_too_deep", "a self-referencing private value is refused")
		asServer(function()
			err = st.set({ coins = 3, token = math.huge })
		end)
		assertEquals(err, "payload_bad_number", "and so is a bad number")
		asServer(function()
			err = st.set({ coins = 4, token = "t" })
		end)
		task.wait(0.05)
		assertEquals(err, nil, "a good one goes through")
		assertEquals(Remote.getState("state:secret").coins, 4, "and arrives")
		assertEquals(Remote.getState("state:secret").token, nil, "without the private key")
	end

	print("Test 27: a deep watch hears key changes")
	do
		local heard = 0
		local stop = Rivue.watch(hudRef, function()
			heard += 1
		end, { deep = true })
		asServer(function()
			hud.set({ coins = 50 })
		end)
		task.wait(0.05)
		stop()
		assertEquals(heard, 1, "the watcher fires once")
		assertEquals(hudRef.value.coins, 50, "with the new value in place")
	end

	print("\n========== REMOTE STATE TESTS COMPLETE ==========\n")
end

return runTests
