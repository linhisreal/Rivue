-- SimpleApp.luau - Simplified working version
--!optimize 2
--!native

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rivue = require(ReplicatedStorage:WaitForChild("Rivue"))

local h = Rivue.h
local defineComponent = Rivue.defineComponent
local ref = Rivue.ref
local reactive = Rivue.reactive
local computed = Rivue.computed

-- Simple Counter Component
local Counter = defineComponent({
	name = "Counter",
	setup = function()
		local state = reactive({ count = 0 })
		local double = computed(function()
			return state.count * 2
		end)

		local inc = function()
			print("[INC] Button clicked! Current count:", state.count)
			local oldValue = state.count
			state.count = state.count + 1
			local newValue = state.count
			print("[INC] After increment - old:", oldValue, "new:", newValue)
			print("[INC] Are they different?", oldValue ~= newValue)
		end

		local dec = function()
			print("[DEC] Button clicked! Current count:", state.count)
			local oldValue = state.count
			state.count = state.count - 1
			local newValue = state.count
			print("[DEC] After decrement - old:", oldValue, "new:", newValue)
			print("[DEC] Are they different?", oldValue ~= newValue)
		end

		return function()
			return h("Frame", {
				Size = UDim2.new(1, -20, 0, 120),
				Position = UDim2.fromOffset(10, 40),
				BackgroundColor3 = Color3.fromRGB(50, 50, 60),
				BorderSizePixel = 2,
				BorderColor3 = Color3.fromRGB(100, 100, 120),
			}, {
				-- Title
				h("TextLabel", {
					key = "counter-title",
					Size = UDim2.new(1, 0, 0, 30),
					Position = UDim2.fromOffset(0, 5),
					BackgroundTransparency = 1,
					Text = "Counter Demo",
					TextColor3 = Color3.fromRGB(220, 220, 255),
					TextSize = 18,
					Font = Enum.Font.SourceSansBold,
					TextXAlignment = Enum.TextXAlignment.Center,
				}),
				-- Count Display
				h("TextLabel", {
					key = "counter-display",
					Size = UDim2.new(1, -20, 0, 25),
					Position = UDim2.fromOffset(10, 40),
					BackgroundColor3 = Color3.fromRGB(30, 30, 40),
					BorderSizePixel = 1,
					BorderColor3 = Color3.fromRGB(80, 80, 100),
					Text = "Count: " .. tostring(state.count) .. "  |  Double: " .. tostring(double.value),
					TextColor3 = Color3.fromRGB(150, 200, 255),
					TextSize = 16,
					Font = Enum.Font.SourceSans,
					TextXAlignment = Enum.TextXAlignment.Center,
				}),
				-- Decrement Button
				h("TextButton", {
					key = "dec-btn",
					Size = UDim2.new(0.5, -15, 0, 35),
					Position = UDim2.fromOffset(10, 75),
					BackgroundColor3 = Color3.fromRGB(200, 60, 60),
					BorderSizePixel = 1,
					BorderColor3 = Color3.fromRGB(150, 40, 40),
					Text = "- Decrement",
					TextColor3 = Color3.new(1, 1, 1),
					TextSize = 16,
					Font = Enum.Font.SourceSansBold,
					onClick = dec,
				}),
				-- Increment Button
				h("TextButton", {
					key = "inc-btn",
					Size = UDim2.new(0.5, -15, 0, 35),
					Position = UDim2.new(0.5, 5, 0, 75),
					BackgroundColor3 = Color3.fromRGB(60, 180, 100),
					BorderSizePixel = 1,
					BorderColor3 = Color3.fromRGB(40, 140, 70),
					Text = "+ Increment",
					TextColor3 = Color3.new(1, 1, 1),
					TextSize = 16,
					Font = Enum.Font.SourceSansBold,
					onClick = inc,
				}),
			})
		end
	end,
})

-- Simple List Item
local Item = defineComponent({
	name = "ListItem",
	setup = function(props)
		return function()
			return h("TextLabel", {
				Size = UDim2.new(1, -20, 0, 30),
				BackgroundColor3 = Color3.fromRGB(60, 60, 70),
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(90, 90, 110),
				Text = "  • " .. (props.name or "Item"),
				TextColor3 = Color3.fromRGB(230, 230, 245),
				TextSize = 15,
				Font = Enum.Font.SourceSans,
				TextXAlignment = Enum.TextXAlignment.Left,
			})
		end
	end,
})

-- Main App
local SimpleApp = defineComponent({
	name = "SimpleApp",
	setup = function()
		local items = ref({
			{ id = 1, name = "Apple" },
			{ id = 2, name = "Banana" },
			{ id = 3, name = "Cherry" },
		})
		local input = ref("")

		local add = function()
			local oldTbl = items.value
			local newId = #oldTbl + 1
			local newName = input.value ~= "" and input.value or ("Item " .. tostring(newId))
			-- Create a new array to trigger reactivity
			-- NOTE: Numeric iteration is the standard pattern for reactive arrays.
			-- See docs/RUNTIME_REFERENCE.md "Iterating Reactive Arrays" section.
			local newTbl = {}
			for i = 1, #oldTbl do
				table.insert(newTbl, oldTbl[i])
			end
			table.insert(newTbl, { id = newId, name = newName })
			items.value = newTbl
			input.value = ""
			print("Added item:", newName)
		end

