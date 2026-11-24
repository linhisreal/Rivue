--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Pool = require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("pool"))

local TestSupport = require(game:GetService("ReplicatedStorage"):WaitForChild("TestSupport"))
local assertEquals = TestSupport.assertEquals
local assertTrue = TestSupport.assertTrue
local assertNil = TestSupport.assertNil

local function runTests()
	print("\n========== POOL TEST SUITE ==========\n")

	print("Test 1: acquire() creates new instance when pool is empty")
	do
		Pool.clear()
		local frame = Pool.acquire("Frame")
		assertTrue(frame, "Should return an instance")
		assertTrue(frame:IsA("Frame"), "Should be a Frame instance")
	end

	print("Test 2: release() adds instance to pool")
	do
		Pool.clear()
		local frame = Pool.acquire("Frame")
		Pool.release(frame)
		assertTrue(#Pool.store["Frame"] == 1, "Should have 1 Frame in pool")
	end

	print("Test 3: acquire() reuses pooled instance")
	do
		Pool.clear()
		local frame1 = Pool.acquire("Frame")
		Pool.release(frame1)

		local _frame2 = Pool.acquire("Frame")
		assertTrue(#Pool.store["Frame"] == 0, "Pool should be empty after reuse")
	end

	print("Test 4: release() resets instance properties")
	do
		Pool.clear()
		local label = Pool.acquire("TextLabel") :: TextLabel
		label.Text = "Test Text"
		Pool.release(label)

		local reused = Pool.acquire("TextLabel") :: TextLabel
		assertEquals(reused.Text, Instance.new("TextLabel").Text, "Text should be reset to the default")
	end

	print("Test 5: clear() destroys pooled instances")
	do
		Pool.clear()
		-- five different Instances, since releasing each before the next acquire would reuse one
		local instances = {}
		for i = 1, 5 do
			instances[i] = Pool.acquire("Frame")
		end

		for i = 1, 5 do
			Pool.release(instances[i])
		end

		local frameStore = Pool.store["Frame"]
		assertTrue(frameStore ~= nil, "Frame store should exist")
		if frameStore then
			assertEquals(#frameStore, 5, "Should have 5 Frames in pool")
		end

		Pool.clear()
		local clearedStore = Pool.store["Frame"]
		assertTrue(clearedStore ~= nil, "Frame store should still exist after clear")
		if clearedStore then
			assertEquals(#clearedStore, 0, "Pool should be empty after clear")
		end
	end

	print("Test 6: Pool handles multiple types")
	do
		Pool.clear()
		local frame = Pool.acquire("Frame")
		local label = Pool.acquire("TextLabel")
		local button = Pool.acquire("TextButton")

		Pool.release(frame)
		Pool.release(label)
		Pool.release(button)

		assertTrue(Pool.store["Frame"], "Should have Frame pool")
		assertTrue(Pool.store["TextLabel"], "Should have TextLabel pool")
	end

	print("Test 7: release() clears Parent")
	do
		Pool.clear()
		local container = Instance.new("Folder")
		local frame = Pool.acquire("Frame")
		frame.Parent = container

		Pool.release(frame)
		assertTrue(frame.Parent == nil, "Parent should be cleared")
		container:Destroy()
	end

	print("Test 8: release() restores touched props to class defaults")
	do
		Pool.clear("TextLabel")
		local label = Pool.acquire("TextLabel") :: TextLabel
		local defaultSize = Instance.new("TextLabel").TextSize
		label.TextSize = defaultSize + 10
		Pool.release(label, { TextSize = true })
		local reused = Pool.acquire("TextLabel") :: TextLabel
		assertTrue(reused == label, "Should reuse the pooled instance")
		assertEquals(reused.TextSize, defaultSize, "Touched prop should be restored to its default")
		Pool.release(reused)
	end

	print("Test 9: Clear all children when releasing")
	do
		local frame = Pool.acquire("Frame")

		local child1 = Instance.new("TextLabel")
		child1.Parent = frame
		local child2 = Instance.new("ImageLabel")
		child2.Parent = frame

		Pool.release(frame)

		local reacquired = Pool.acquire("Frame")

		if reacquired == frame then
			assertEquals(#reacquired:GetChildren(), 0, "Released frame should have no children")
		end
	end

	print("Test 10: Reset image properties")
	do
		local imageLabel = Pool.acquire("ImageLabel") :: ImageLabel
		imageLabel.Image = "rbxassetid://123456"

		Pool.release(imageLabel)

		local reacquired = Pool.acquire("ImageLabel") :: ImageLabel
		if reacquired == imageLabel then
			assertEquals(reacquired.Image, Instance.new("ImageLabel").Image, "Image should be reset to the default")
		end
	end

	print("Test 11: Reset GuiObject properties")
	do
		local frame = Pool.acquire("Frame") :: Frame
		frame.LayoutOrder = 99
		frame.Visible = false
		frame.Size = UDim2.fromScale(1, 1)
		frame.Position = UDim2.fromScale(0.5, 0.5)

		Pool.release(frame)

		local reacquired = Pool.acquire("Frame") :: Frame
		if reacquired == frame then
			assertEquals(reacquired.LayoutOrder, 0, "LayoutOrder should be 0")
			assertEquals(reacquired.Visible, true, "Visible should be true")
			assertEquals(reacquired.Size, Instance.new("Frame").Size, "Size should be reset to the default")
			assertEquals(reacquired.Position, UDim2.new(0, 0, 0, 0), "Position should be reset")
		end
	end

	print("Test 12: Clear all attributes")
	do
		local frame = Pool.acquire("Frame")
		frame:SetAttribute("customAttr1", "value1")
		frame:SetAttribute("customAttr2", 42)
		frame:SetAttribute("customAttr3", true)

		Pool.release(frame)

		local reacquired = Pool.acquire("Frame")
		if reacquired == frame then
			local attrs = reacquired:GetAttributes()
			assertNil(next(attrs), "Attributes table should be empty")
		end
	end

	print("Test 13: restoreSnapshot() keeps the snapshotted instances usable")
	do
		Pool.clear()
		local frame = Pool.acquire("Frame")
		Pool.release(frame)
		Pool.restoreSnapshot(Pool.createSnapshot())
		assertEquals(Pool.acquire("Frame"), frame, "The restored Frame should be reused, not destroyed")

		Pool.release(frame)
		local snapshot = Pool.createSnapshot()
		local inUse = Pool.acquire("Frame")
		Pool.restoreSnapshot(snapshot)
		assertEquals(#Pool.store["Frame"], 0, "A Frame acquired after the snapshot shouldn't go back in the pool")
		Pool.release(inUse)
	end

	print("\n========== POOL TESTS COMPLETE ==========\n")
end

return runTests
