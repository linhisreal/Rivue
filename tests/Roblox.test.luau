--!strict
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rivue = require(ReplicatedStorage:WaitForChild("RivueUI"))
local CollectionService = game:GetService("CollectionService")

local TestSupport = require(game:GetService("ReplicatedStorage"):WaitForChild("TestSupport"))
local assertEquals = TestSupport.assertEquals
local assertTrue = TestSupport.assertTrue
local assertError = TestSupport.assertError

local function runTests()
	print("\n========== ROBLOX UTILS TEST SUITE ==========\n")

	print("Test 1: attributeRef creates reactive attribute binding")
	do
		local instance = Instance.new("Folder")
		instance:SetAttribute("testValue", 42)
		local attrRef = Rivue.attributeRef(instance, "testValue")
		assertEquals(attrRef.value, 42, "Should read initial attribute value")
		instance:Destroy()
	end

	print("Test 2: attributeRef syncs changes from attribute to ref")
	do
		local instance = Instance.new("Folder")
		instance.Parent = workspace
		instance:SetAttribute("counter", 0)

		local refValue = nil
		local TestComponent = Rivue.defineComponent({
			name = "AttrSyncTest",
			setup = function()
				local attrRef = Rivue.attributeRef(instance, "counter")

				Rivue.watch(attrRef, function(newVal)
					refValue = newVal
				end)

				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local container = Instance.new("Folder")
		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)

		task.wait(0.2)
		instance:SetAttribute("counter", 10)
		task.wait(0.3)

		assertEquals(refValue, 10, "Should sync attribute changes to ref")

		app:unmount()
		container:Destroy()
		instance:Destroy()
	end

	print("Test 3: attributeRef syncs changes from ref to attribute")
	do
		local instance = Instance.new("Folder")
		instance.Parent = workspace
		instance:SetAttribute("value", 100)

		local TestComponent = Rivue.defineComponent({
			name = "RefToAttrTest",
			setup = function()
				local attrRef = Rivue.attributeRef(instance, "value")

				Rivue.onMounted(function()
					attrRef.value = 200
				end)

				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local container = Instance.new("Folder")
		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.1)

		assertEquals(instance:GetAttribute("value"), 200, "Attribute should sync with ref changes")

		app:unmount()
		container:Destroy()
		instance:Destroy()
	end

	print("Test 4: attributeRef applies default value")
	do
		local instance = Instance.new("Folder")
		local attrRef = Rivue.attributeRef(instance, "newAttr", 999)
		assertEquals(attrRef.value, 999, "Should apply default value")
		assertEquals(instance:GetAttribute("newAttr"), 999, "Should set attribute to default")
		instance:Destroy()
	end

	print("Test 5: useTag detects tagged instances")
	do
		local container = Instance.new("Folder")
		container.Parent = workspace -- CollectionService needs the instances to be in workspace
		local detected = {}

		local TestComponent = Rivue.defineComponent({
			name = "TagTest",
			setup = function()
				Rivue.useTag("TestTag", function(inst)
					table.insert(detected, inst.Name)
					return nil
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.1)

		local obj1 = Instance.new("Part")
		obj1.Name = "Tagged1"
		obj1.Parent = container
		CollectionService:AddTag(obj1, "TestTag")
		task.wait(0.2)

		assertTrue(#detected > 0, "Should detect tagged instance")
		assertTrue(detected[1] == "Tagged1", "Should call callback with correct instance")

		app:unmount()
		container:Destroy()
	end

	print("Test 6: useTag cleanup on tag removal")
	do
		local container = Instance.new("Folder")
		container.Parent = workspace -- CollectionService needs the instances to be in workspace
		local cleanedUp = false

		local TestComponent = Rivue.defineComponent({
			name = "TagCleanupTest",
			setup = function()
				Rivue.useTag("CleanupTag", function()
					return function()
						cleanedUp = true
					end
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.1)

		local obj = Instance.new("Part")
		obj.Parent = container
		CollectionService:AddTag(obj, "CleanupTag")
		task.wait(0.2)

		CollectionService:RemoveTag(obj, "CleanupTag")
		task.wait(0.2)

		assertTrue(cleanedUp, "Should call cleanup on tag removal")

		app:unmount()
		container:Destroy()
	end

	print("Test 7: onRenderStepped executes each frame")
	do
		local container = Instance.new("Folder")
		local frameCount = 0

		local TestComponent = Rivue.defineComponent({
			name = "RenderSteppedTest",
			setup = function()
				Rivue.onRenderStepped(function()
					frameCount += 1
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.3)

		assertTrue(frameCount >= 3, "Should execute multiple times per frame")

		app:unmount()
		container:Destroy()
	end

	print("Test 8: onHeartbeat executes regularly")
	do
		local container = Instance.new("Folder")
		local heartbeatCount = 0

		local TestComponent = Rivue.defineComponent({
			name = "HeartbeatTest",
			setup = function()
				Rivue.onHeartbeat(function()
					heartbeatCount += 1
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.3)

		assertTrue(heartbeatCount >= 3, "Should execute multiple heartbeats")

		app:unmount()
		container:Destroy()
	end

	print("Test 9: onStepped executes with time parameters")
	-- Stepped is a physics step, and Open Cloud sessions run with physics off
	if _G.__CLOUD then
		print("  skipped: no physics steps in Open Cloud")
	else
		local container = Instance.new("Folder")
		local steppedCount = 0
		local receivedTime = false

		local TestComponent = Rivue.defineComponent({
			name = "SteppedTest",
			setup = function()
				Rivue.onStepped(function(stepTime, dt)
					steppedCount += 1
					if stepTime == time() and type(dt) == "number" then
						receivedTime = true
					end
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.3)

		assertTrue(steppedCount >= 3, "Should execute multiple steps")
		assertTrue(receivedTime, "Should receive the current step's time and deltaTime")

		app:unmount()
		container:Destroy()
	end

	print("Test 10: RunService hooks auto-disconnect on unmount")
	do
		local container = Instance.new("Folder")
		local heartbeatCount = 0

		local TestComponent = Rivue.defineComponent({
			name = "AutoDisconnectTest",
			setup = function()
				Rivue.onHeartbeat(function()
					heartbeatCount += 1
				end)
				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.1)
		local countBeforeUnmount = heartbeatCount

		app:unmount()
		task.wait(0.1)

		assertTrue(heartbeatCount == countBeforeUnmount, "Should stop executing after unmount")

		container:Destroy()
	end

	print("Test 11: attributeRef reactivity triggers watchers")
	do
		local instance = Instance.new("Folder")
		instance.Parent = workspace
		instance:SetAttribute("reactive", 1)
		local watchTriggered = false

		local TestComponent = Rivue.defineComponent({
			name = "WatchTest",
			setup = function()
				local attrRef = Rivue.attributeRef(instance, "reactive")

				Rivue.watch(attrRef, function()
					watchTriggered = true
				end)

				Rivue.onMounted(function()
					task.wait(0.05)
					attrRef.value = 2
				end)

				return function()
					return Rivue.h("Frame", {})
				end
			end,
		})

		local container = Instance.new("Folder")
		local renderer =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("renderer"))
		local app = renderer.createApp(Rivue.h(TestComponent, {}))
		app:mount(container)
		task.wait(0.15)

		assertTrue(watchTriggered, "Should trigger watcher on ref change")

		app:unmount()
		container:Destroy()
		instance:Destroy()
	end

	print("ViewportModel camera fits the model")
	do
		local builtins =
			require(ReplicatedStorage:WaitForChild("RivueUI"):WaitForChild("runtime"):WaitForChild("builtins")) :: any
		local eye, target = builtins.viewportCamera(Vector3.new(0, 0, 0), Vector3.new(2, 2, 2), 90, 0, 0, 1)
		assertTrue(target == Vector3.new(0, 0, 0), "the camera looks at the model's centre")
		assertTrue(math.abs(eye.Z - math.sqrt(12) / 2) < 1e-6, "far enough back for the model to fill the view")
		assertTrue(math.abs(eye.X) < 1e-6 and math.abs(eye.Y) < 1e-6, "angle 0, pitch 0 looks straight on")
		local side = builtins.viewportCamera(Vector3.new(0, 0, 0), Vector3.new(2, 2, 2), 90, 90, 0, 2)
		assertTrue(math.abs(side.X - math.sqrt(12)) < 1e-6, "angle turns the camera, distance moves it back")
	end

	if not __OFFLINE then
		print("ViewportModel frames a part")
		do
			local part = Instance.new("Part")
			part.Size = Vector3.new(4, 2, 1)
			local container = Instance.new("Folder")
			local app = Rivue.createApp(Rivue.h(Rivue.ViewportModel, { model = part, Name = "Preview" }))
			app:mount(container)
			local frame = container:FindFirstChild("Preview") :: ViewportFrame
			assertTrue(frame:FindFirstChildOfClass("Part") ~= nil, "the model is cloned into the frame")
			assertTrue(frame.CurrentCamera ~= nil, "the frame gets its own camera")
			app:unmount()
			part:Destroy()
		end

		print("Keybinds, translations and scrolling need engine input: skipped in Studio")
	else
		print("useKeybind")
		do
			local pressed = 0
			local enabled = Rivue.ref(true)
			local scope = Rivue.effectScope()
			scope:run(function()
				Rivue.useKeybind({ Enum.KeyCode.Escape, Enum.KeyCode.ButtonB }, function()
					pressed += 1
				end, { enabled = enabled })
			end)
			__pressKey(Enum.KeyCode.Escape)
			__pressKey(Enum.KeyCode.ButtonB)
			assertEquals(pressed, 2, "each bound key runs the callback")
			enabled.value = false
			Rivue.nextTick()
			__pressKey(Enum.KeyCode.Escape)
			assertEquals(pressed, 2, "disabled keybinds don't run")
			enabled.value = true
			Rivue.nextTick()
			__pressKey(Enum.KeyCode.Escape)
			assertEquals(pressed, 3, "enabled again")
			scope:stop()
			__pressKey(Enum.KeyCode.Escape)
			assertEquals(pressed, 3, "unbound when the scope stops")
		end

		print("useLocale and useTranslator")
		do
			__translations["en-us"] = { greeting = "Hi {name}" }
			__translations["fr-fr"] = { greeting = "Salut {name}" }
			local player = game:GetService("Players").LocalPlayer :: any
			local t = Rivue.useTranslator()
			task.wait()
			assertEquals(t("greeting", { name = "Ada" }), "Hi Ada", "translates once loaded")
			assertEquals(t("missing"), "missing", "a missing key returns the key")
			local seen = ""
			local scope = Rivue.effectScope()
			scope:run(function()
				Rivue.watchEffect(function()
					seen = t("greeting", { name = "Ada" })
				end)
			end)
			player.LocaleId = "fr-fr"
			task.wait()
			assertEquals(Rivue.useLocale().value, "fr-fr", "useLocale follows the player's language")
			task.wait()
			Rivue.nextTick()
			assertEquals(seen, "Salut Ada", "text using t() updates when the language changes")
			player.LocaleId = "en-us"
			task.wait()
			scope:stop()
		end

		print("useScroll")
		do
			local reachedEnd = 0
			local scroll
			local Feed = Rivue.defineComponent({
				name = "ScrollFeed",
				setup = function()
					local frame = Rivue.useTemplateRef("frame")
					scroll = Rivue.useScroll(frame, {
						threshold = 50,
						onReachEnd = function()
							reachedEnd += 1
						end,
					})
					return {}
				end,
				render = function()
					return Rivue.h("ScrollingFrame", { ref = "frame", Name = "Feed" })
				end,
			})
			local container = Instance.new("Folder")
			local app = Rivue.createApp(Feed)
			app:mount(container)
			Rivue.nextTick()
			local frame = container:FindFirstChild("Feed") :: any
			assertEquals(reachedEnd, 1, "an empty list is already at its end, so it asks for more")
			reachedEnd = 0
			frame.AbsoluteWindowSize = Vector2.new(100, 100)
			frame.AbsoluteCanvasSize = Vector2.new(100, 1000)
			frame.CanvasPosition = Vector2.new(0, 400)
			task.wait()
			assertEquals(scroll.position.value.Y, 400, "position follows the frame")
			assertEquals(reachedEnd, 0, "not near the end yet")
			frame.CanvasPosition = Vector2.new(0, 860)
			task.wait()
			assertEquals(reachedEnd, 1, "onReachEnd runs within the threshold of the end")
			frame.CanvasPosition = Vector2.new(0, 870)
			task.wait()
			assertEquals(reachedEnd, 1, "and only once until the player scrolls away")
			scroll.scrollTo(0)
			task.wait()
			assertEquals(frame.CanvasPosition.Y, 0, "scrollTo moves the frame")
			assertEquals(scroll.atEnd.value, false, "no longer at the end")
			scroll.scrollToEnd()
			task.wait()
			assertEquals(frame.CanvasPosition.Y, 900, "scrollToEnd goes to the bottom")
			assertEquals(reachedEnd, 2, "reaching the end again calls onReachEnd again")
			app:unmount()
		end
	end

	print("Test 12: Prevent infinite loops on attribute change")
	do
		local instance = Instance.new("Part")
		instance:SetAttribute("testValue", 10)

		local attrRef = Rivue.attributeRef(instance, "testValue", 0)

		local updateCount = 0
		Rivue.watch(attrRef, function()
			updateCount += 1
		end)

		instance:SetAttribute("testValue", 20)
		task.wait(0.05)
		instance:SetAttribute("testValue", 30)
		task.wait(0.05)

		assertTrue(updateCount < 10, "Update count should be reasonable (not infinite)")
		assertEquals(attrRef.value, 30, "Ref should sync with attribute")

		instance:Destroy()
	end

	print("Test 13: Prevent infinite loops on ref change")
	do
		local instance = Instance.new("Part")
		instance:SetAttribute("testValue", 10)

		local attrRef = Rivue.attributeRef(instance, "testValue", 0)

		local attributeChangeCount = 0
		local conn = instance:GetAttributeChangedSignal("testValue"):Connect(function()
			attributeChangeCount += 1
		end)

		attrRef.value = 20
		task.wait(0.05)
		attrRef.value = 30
		task.wait(0.05)

		assertTrue(attributeChangeCount < 10, "Attribute changes should be reasonable (not infinite)")
		assertEquals(instance:GetAttribute("testValue"), 30, "Attribute should sync with ref")

		conn:Disconnect()
		instance:Destroy()
	end

	print("Test 14: Bidirectional sync without loops")
	do
		local instance = Instance.new("Part")
		instance:SetAttribute("counter", 0)

		local attrRef = Rivue.attributeRef(instance, "counter", 0)

		attrRef.value = 5
		task.wait(0.05)
		assertEquals(instance:GetAttribute("counter"), 5, "Attribute should sync from ref")

		instance:SetAttribute("counter", 10)
		task.wait(0.05)
		assertEquals(attrRef.value, 10, "Ref should sync from attribute")

		attrRef.value = 15
		task.wait(0.05)
		assertEquals(instance:GetAttribute("counter"), 15, "Should sync both ways cleanly")

		instance:Destroy()
	end

	print("Test 15: Handle default values correctly")
	do
		local instance = Instance.new("Part")

		local attrRef = Rivue.attributeRef(instance, "newAttr", 42)

		assertEquals(attrRef.value, 42, "Should use default value")

		task.wait(0.05)
		assertEquals(instance:GetAttribute("newAttr"), 42, "Attribute should be set to default")

		instance:Destroy()
	end

	print("Test 16: Validate parameters")
	do
		assertError(function()
			Rivue.attributeRef(nil :: any, "attr", 0)
		end, "Should error on nil instance")

		assertError(function()
			Rivue.attributeRef(Instance.new("Part"), "", 0)
		end, "Should error on empty attribute name")
	end

	print("Test 17: Cleanup connections on component unmount")
	do
		local instance = Instance.new("Part")
		instance:SetAttribute("testValue", 10)

		local cleanedUp = false

		local TestComponent = Rivue.defineComponent({
			setup = function()
				local _attrRef = Rivue.attributeRef(instance, "testValue", 0)

				Rivue.onUnmounted(function()
					cleanedUp = true
				end)

				return function()
					return Rivue.h("Frame")
				end
			end,
		})

		local Players = game:GetService("Players")
		local gui = Instance.new("ScreenGui")
		-- no local player on a server, so the ScreenGui stays unparented
		gui.Parent = if Players.LocalPlayer then Players.LocalPlayer:WaitForChild("PlayerGui") else nil

		local app = Rivue.createApp(Rivue.h(TestComponent))
		app:mount(gui)

		task.wait(0.05)

		app:unmount()
		task.wait(0.05)

		assertEquals(cleanedUp, true, "Should cleanup on unmount")
		instance:Destroy()
		gui:Destroy()
	end

	print("\n========== ROBLOX UTILS TESTS COMPLETE ==========\n")
end

return runTests
