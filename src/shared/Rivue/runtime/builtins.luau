--!strict
--!optimize 2
--!native

--[[
	builtins.luau
	=============
	
	Built-in components: Suspense, KeepAlive, and async component loader.
	Provides Vue 3-compatible async handling and component caching.
	
	@module builtins
	@author Rivue
	@version 1.0.0
]]

local componentModule = require(script.Parent:WaitForChild("component"))
local hModule = require(script.Parent:WaitForChild("h"))
local reactivity = require(script.Parent:WaitForChild("reactivity"))

local h = hModule.h
local ref = reactivity.ref

type VNode = any
type ComponentDef = any

local builtins = {}

--[=[
	Suspense Component
	==================
	
	Handles async component loading with fallback UI.
	Tracks pending async operations and shows loading/error states.
	
	Props:
		fallback: VNode?  -- UI to show while loading
		timeout: number?  -- Timeout in milliseconds
	
	Usage:
		h(Rivue.Suspense, {
			fallback = h("TextLabel", { Text = "Loading..." })
		}, {
			h(AsyncComponent)
		})
]=]
builtins.Suspense = nil :: any -- Forward declaration

local function createSuspense()
	return {
		__is_component = true,
		__name = "Suspense",
		props = {
			fallback = { type = "table" },
			timeout = { type = "number", default = 5000 },
		},
		setup = function(props: any, context: any)
			local isLoading = ref(true)
			local error = ref(nil :: string?)
			local hasTimedOut = ref(false)
			local pendingCount = ref(0)

			-- Provide suspense context to children
			context.provide("suspense", {
				register = function()
					pendingCount.value = pendingCount.value + 1
					isLoading.value = true
				end,
				resolve = function()
					pendingCount.value = math.max(0, pendingCount.value - 1)
					if pendingCount.value == 0 then
						isLoading.value = false
					end
				end,
				reject = function(err: string)
					error.value = err
					isLoading.value = false
				end,
			})

			-- Setup timeout
			if props.timeout and props.timeout > 0 then
				task.delay(props.timeout / 1000, function()
					if isLoading.value then
						hasTimedOut.value = true
						error.value = "Timeout: Component took too long to load"
					end
				end)
			end

			-- Cleanup on unmount
			componentModule.onUnmounted(function()
				pendingCount.value = 0
				isLoading.value = false
			end)

			return function()
				-- Error state
				if error.value then
					return h("Frame", {
						Size = UDim2.fromScale(1, 1),
						BackgroundTransparency = 1,
					}, {
						h("TextLabel", {
							Size = UDim2.fromScale(1, 1),
							Text = "Error: " .. tostring(error.value),
							TextColor3 = Color3.fromRGB(255, 100, 100),
							BackgroundTransparency = 1,
							TextWrapped = true,
						}),
					})
				end

				-- Loading state
				if isLoading.value then
					return props.fallback
						or h("Frame", {
							Size = UDim2.fromScale(1, 1),
							BackgroundTransparency = 1,
						}, {
							h("TextLabel", {
								Size = UDim2.fromScale(1, 1),
								Text = "Loading...",
								TextColor3 = Color3.fromRGB(200, 200, 200),
								BackgroundTransparency = 1,
							}),
						})
				end

				-- Loaded state - render children
				return h("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
				}, context.slots)
			end
		end,
	}
end

builtins.Suspense = createSuspense()

--[=[
	KeepAlive Component
	===================
	
	Caches component instances to preserve state when toggling visibility.
	Implements LRU cache with configurable size limits.
	
	Props:
		include: { string }?  -- Component names to cache
		exclude: { string }?  -- Component names NOT to cache
		max: number?          -- Maximum cached instances
	
	Usage:
		h(Rivue.KeepAlive, { max = 10 }, {
			currentTab.value == "tab1" and h(Tab1) or h(Tab2)
		})
]=]
builtins.KeepAlive = nil :: any

