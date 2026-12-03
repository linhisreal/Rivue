--!nonstrict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

-- server set, client receive and UI reruns for typical UI states; rows are microseconds per update

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Rivue = require(ReplicatedStorage:WaitForChild("RivueUI"))
local Remote = require(ReplicatedStorage:WaitForChild("RivueRemote"))

const UPDATES = 300
const SLOTS = 100
const PLAYERS = 50
const OVERRIDES = 25

local clock: () -> number = (__realClock :: any) or os.clock

local receiveTime = 0
local stamp = 0
local hooked = false

--- client receive time is the gap between a listener before the library's own and one after it
local function hookReceive()
	if hooked then
		return
	end
	hooked = true
	local events = ReplicatedStorage:WaitForChild("RemoteEvents"):WaitForChild("Events") :: RemoteEvent
	events.OnClientEvent:Connect(function()
		stamp = clock()
	end)
	Remote.getState("bench:none")
	events.OnClientEvent:Connect(function()
		receiveTime += clock() - stamp
	end)
end

local function asServer(fn: () -> ())
	local isServer = RunService.IsServer
	RunService.IsServer = function()
		return true
	end
	fn()
	RunService.IsServer = isServer
end

local function report(tag: string, serverUs: number, clientUs: number, reruns: number, readers: number)
	print(string.format("BENCH %s-server-us %.1f %d", tag, serverUs, readers))
	print(string.format("BENCH %s-client-us %.1f %d", tag, clientUs, reruns))
end

local function scenario(tag: string, initial: any, keysRead: { string }, mutate: (any, number) -> any)
	local st
	asServer(function()
		st = Remote.state(`bench:{tag}`, initial)
	end)
	hookReceive()
	Remote.flush()
	task.wait()
	Remote.getState(`bench:{tag}`)
	local ref = Remote.useState(`bench:{tag}`)
	local runs = 0
	local readers = {}
	for _, key in keysRead do
		table.insert(
			readers,
			Rivue.computed(function()
				runs += 1
				local value = ref.value
				return value and value[key]
			end)
		)
	end
	for _, reader in readers do
		local _ = reader.value
	end
	local serverTime, clientTime, reruns = 0, 0, 0
	local value = initial
	for i = 1, UPDATES do
		value = mutate(value, i)
		local started = clock()
		asServer(function()
			st.set(value)
		end)
		serverTime += clock() - started
		receiveTime = 0
		Remote.flush()
		task.wait()
		started = clock()
		local before = runs
		for _, reader in readers do
			local _ = reader.value
		end
		reruns += runs - before
		clientTime += clock() - started + receiveTime
	end
	report(tag, serverTime / UPDATES * 1e6, clientTime / UPDATES * 1e6, math.round(reruns / UPDATES), #readers)
end

return function()
	print("\n========== STATE BENCHMARK ==========\n")

	scenario("hud", { coins = 0, hp = 100, level = 1, xp = 0 }, { "coins", "hp", "level", "xp" }, function(v, i)
		local nextValue = table.clone(v)
		nextValue.coins = i
		return nextValue
	end)

	local items, keys = {}, {}
	for i = 1, SLOTS do
		items[`slot{i}`] = { id = `item{i}`, name = `Item {i}`, count = i % 10, rarity = "common" }
		table.insert(keys, `slot{i}`)
	end
	scenario("inventory", items, keys, function(v, i)
		local nextValue = table.clone(v)
		local slot = `slot{i % SLOTS + 1}`
		nextValue[slot] = table.clone(nextValue[slot])
		nextValue[slot].count += 1
		return nextValue
	end)

	local everyone = {}
	for i = 1, PLAYERS do
		local fake = Instance.new("Folder")
		fake.Name = `Player{i}`
		table.insert(everyone, fake)
	end
	table.insert(everyone, Players.LocalPlayer)
	local getPlayers = Players.GetPlayers
	Players.GetPlayers = function()
		return everyone
	end
	local offers = {}
	for i = 1, SLOTS do
		offers[`offer{i}`] = { price = i * 10, stock = 5 }
	end
	local shop
	asServer(function()
		shop = Remote.state("bench:shop", offers)
		for i = 1, OVERRIDES do
			local own = table.clone(offers)
			own.offer1 = { price = 1, stock = i }
			shop.setFor(everyone[i], own)
		end
	end)
	Remote.flush()
	local started = clock()
	for i = 1, 50 do
		local nextValue = table.clone(offers)
		nextValue.offer2 = { price = 20, stock = i }
		asServer(function()
			shop.set(nextValue)
		end)
		Remote.flush()
	end
	report("shop", (clock() - started) / 50 * 1e6, 0, 0, 0)
	Players.GetPlayers = getPlayers

	print("\n========== STATE BENCHMARK COMPLETE ==========\n")
end
