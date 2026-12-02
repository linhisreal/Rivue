--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local codec = require(ReplicatedStorage:WaitForChild("RivueRemote"):WaitForChild("codec")) :: any

const RUNS = 5
const SNAPSHOTS = 10000

local clock: () -> number = (__realClock :: any) or os.clock

local SNAPSHOT = {
	id = "integer 1..99",
	hp = "integer 0..1000",
	ammo = "integer 0..30",
	cf = "CFrame -4096..4096 step 0.01",
	running = "boolean",
	crouching = "boolean",
	weapon = "AK47|M4|Pistol",
}

local function median(values: { number }): number
	local sorted = table.clone(values)
	table.sort(sorted)
	return sorted[math.ceil(#sorted / 2)]
end

local function measure(name: string, body: () -> ())
	local times, heaps = {}, {}
	for run = 0, RUNS do
		local heapBefore = collectgarbage("count")
		local started = clock()
		body()
		local elapsed = (clock() - started) * 1000
		if run > 0 then
			table.insert(times, elapsed)
			table.insert(heaps, collectgarbage("count") - heapBefore)
		end
	end
	print(string.format("BENCH %s %.3f %.1f", name, median(times), median(heaps)))
end

return function()
	print("\n========== CODEC BENCHMARK ==========\n")
	local c = codec.compile(SNAPSHOT)
	local weapons = { "AK47", "M4", "Pistol" }
	local snapshots = table.create(SNAPSHOTS)
	for i = 1, SNAPSHOTS do
		snapshots[i] = {
			id = i % 99 + 1,
			hp = i % 1000,
			ammo = i % 31,
			cf = CFrame.new(i % 4000, 10, -(i % 3000), 0.1, 0.7, 0.1, 0.7),
			running = i % 2 == 0,
			crouching = i % 5 == 0,
			weapon = weapons[i % 3 + 1],
		}
	end

	local w = codec.writer()
	measure("codec-pack-snapshot", function()
		w:reset()
		for _, snapshot in snapshots do
			c.pack(w, snapshot)
		end
	end)

	local packed = w:finish()
	local values, instances = table.clone(w.values), table.clone(w.instances)
	measure("codec-unpack-snapshot", function()
		local r = codec.reader(packed, values, instances)
		for _ = 1, SNAPSHOTS do
			c.unpack(r)
		end
	end)

	local RunService = game:GetService("RunService") :: any
	local Remote = require(ReplicatedStorage:WaitForChild("RivueRemote")) :: any
	local isServer = RunService.IsServer
	RunService.IsServer = function()
		return true
	end
	local Snap = Remote.event("bench:snapshot", SNAPSHOT)
	measure("remote-sendall-snapshot", function()
		for i, snapshot in snapshots do
			Snap.sendAll(snapshot)
			if i % 30 == 0 then
				Remote.flush()
			end
		end
		Remote.flush()
	end)
	RunService.IsServer = isServer

	print("\n========== CODEC BENCHMARK COMPLETE ==========\n")
end
