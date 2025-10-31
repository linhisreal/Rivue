--!strict
--!optimize 2

--[[
	renderer.luau
    =============

	Virtual DOM renderer with efficient diffing, lifecycle management, and advanced features
	including transitions, directives, keyed children, Teleport, and Suspense.
	
	Type Definitions:
    -----------------

        type VNode = {
            type: string | ComponentDef | ((props: any) -> VNode),
            props: { [string]: any }?,
            children: { VNode | string }?,
            key: any?,
            el: Instance?,
            _instance: ComponentInstance?,
            _conns: { [string]: RBXScriptConnection }?,
            _dirs: { [string]: any }?
        }
	
        type PoolOptions = {
            usePool: boolean?
        }
        
        type TransitionConfig = {
            tweenInfo: TweenInfo?,
            info: TweenInfo?,
            enterGoals: { [string]: any }?,
            leaveGoals: { [string]: any }?,
            goals: { [string]: any }?,
            enter: boolean?,
            leave: boolean?
        }
        
        type App = {
            mount: (self: App, container: Instance) -> any,
            unmount: (self: App) -> (),
            rerender: (self: App, newRoot: VNode?) -> any,
            swapRoot: (self: App, newRoot: VNode) -> any,
            mountToPlayerGui: (self: App, player: Player) -> ()
        }
	
	Public API:
    -----------

        createApp(rootVNode: VNode, opts: { usePool: boolean? }?) -> App
            Creates a new application instance with the given root virtual node.
            Options:
            - usePool: Enable instance pooling for performance (default: false)
            
            Returns App object with mount/unmount/rerender capabilities.
        
        patch(oldVNode: VNode?, newVNode: VNode?, container: Instance, poolOpt: PoolOptions?) -> ()
            Core diffing algorithm that reconciles virtual DOM changes with Roblox instances.
            - Mounts new nodes when oldVNode is nil
            - Unmounts nodes when newVNode is nil
            - Updates existing nodes when types match
            - Replaces nodes when types differ
        
        unmountVNode(vnode: VNode?, poolOpt: PoolOptions?) -> ()
            Recursively unmounts a virtual node tree:
            - Disconnects event listeners
            - Runs unmounted lifecycle hooks
            - Cleans up directive connections
            - Returns pooled instances or destroys them
	
	Implementation Features:
    ------------------------

	1. Event Handling:
		- Aliased event names (onClick → Activated/MouseButton1Click)
		- Dynamic event connection with fallback detection
		- Special TextBox handling (onTextChanged via PropertyChangedSignal)
		- Automatic connection cleanup on prop changes
	
	2. Property Patching:
		- Per-property connection replacement strategy
		- Class capability checking with caching
		- Case-insensitive property name matching
		- Special handling for Text, Name, and layout properties
	
	3. Directives:
		- mounted/unmounted lifecycle hooks for custom directives
		- Connection state tracked in vnode._dirs
		- Applied before other props for proper initialization
	
	4. TextBox Preservation:
		- Preserves text, selection, and focus state during updates
		- Prevents input interruption during reactive updates
	
	5. Transitions:
		- Enter/leave animations using TweenService
		- Configurable tween info and goal properties
		- Blocks until transition completes
	
	6. Instance Pooling:
		- Opt-in per-app via createApp options
		- Reuses instances for better performance
		- Respects pool for release but never pools ScreenGui
	
	7. Keyed Children:
		- Efficiently diffs children using keys
		- Reuses DOM nodes by key matching
		- Handles mixed keyed/unkeyed children
		- Maintains LayoutOrder for UIListLayout compatibility
	
	8. Teleport Support:
		- Renders children to different container
		- Dynamic target resolution via function props
		- Enables portal-like behavior
	
	9. Suspense/Async:
		- Handles async render functions with __async flag
		- Shows fallback during promise resolution
		- Defers mount until data is ready
	
	10. Component Rendering:
		- Setup and render lifecycle
		- Error boundaries via fallback prop
		- State isolation per instance
	
	Usage Example:
    --------------

        -- Create and mount app
        local app = createApp(h("ScreenGui", {}, {
            h("TextLabel", { Text = "Hello!" })
        }), { usePool = true })
        
        app:mount(game.Players.LocalPlayer:WaitForChild("PlayerGui"))
        
        -- Update with new tree
        app:rerender(h("ScreenGui", {}, {
            h("TextLabel", { Text = "Updated!" })
        }))
        
        -- Unmount
        app:unmount()
	
	Performance Notes:
    ------------------
	
	- Event connections are replaced only when handler changes
	- Property cache reduces reflection overhead
	- Keyed children minimize DOM thrashing
	- Instance pooling reduces allocation cost
	- TextBox preservation avoids focus loss
	- pcall wrapping ensures error resilience
	
	Architecture Notes:
    -------------------
	
	The renderer follows a reconciliation algorithm similar to React:
	1. Mount phase: Create DOM from VNode tree
	2. Update phase: Diff old/new VNodes and patch differences
	3. Unmount phase: Clean up resources and destroy instances
	
	Each VNode tracks its corresponding Roblox Instance, event connections,
	and directive state. Component VNodes track their ComponentInstance.
	The diffing algorithm preserves instances when possible and only
	creates/destroys as needed.
]]

-- renderer.luau
-- Renderer with per-prop connection replacement, directives hooks, Teleport, Suspense, keyed children, TextBox preservation, transitions, pool opt-in

local componentAPI = require(script.Parent:WaitForChild("component"))
local _reactivity = require(script.Parent:WaitForChild("reactivity"))
local Pool = require(script.Parent:WaitForChild("pool"))
local _utils = require(script.Parent:WaitForChild("utils"))
local directives = require(script.Parent:WaitForChild("directives"))

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local debugModule = require(script.Parent:WaitForChild("debug"))

local eventAlias: { [string]: { string } } = {
	onClick = { "Activated", "MouseButton1Click" },
	onActivated = { "Activated" },
	onMouseButton1Click = { "MouseButton1Click" },
	onTouched = { "Touched" },
}

-- Event signal cache to reduce reflection overhead
local eventSignalCache: { [string]: { [string]: string? } } = {}

local _isString = function(x)
	return type(x) == "string"
end

local _isFunction = function(x)
	return type(x) == "function"
end

local _isTable = function(x)
	return type(x) == "table"
end

local classPropCache = {}
--- Checks if an Instance class has a specific property (cached)
--- @param inst any -- Instance to check
--- @param prop any -- Property name
--- @return boolean -- True if property exists
local function classHasProp(inst, prop)
	if not inst or not inst.ClassName then
		return false
	end

	local cn = inst.ClassName
	classPropCache[cn] = classPropCache[cn] or {}
	local cache = classPropCache[cn]

	if cache[prop] ~= nil then
		return cache[prop]
	end

	local ok, has = pcall(function()
		return inst[prop] ~= nil
	end)

	cache[prop] = ok and has
	return cache[prop]
end

--- Attempts to get an RBXScriptSignal from an Instance
--- @param inst Instance -- Instance to get signal from
--- @param evName string -- Signal/event name
--- @return RBXScriptSignal? -- Signal if found, nil otherwise
local function tryGetSignal(inst: Instance, evName: string): RBXScriptSignal?
	if (inst :: any)[evName] and typeof((inst :: any)[evName]) == "RBXScriptSignal" then
		return (inst :: any)[evName]
	end

	local ok, signal = pcall(function()
		return inst:GetPropertyChangedSignal(evName)
	end)

	if ok and signal then
		return signal :: RBXScriptSignal
	end

	return nil
end

--- Connects an event handler to an Instance event with aliasing support
--- @param inst Instance -- Instance to connect to
--- @param propName string -- Event prop name (e.g., 'onClick')
--- @param handler (...any) -> () -- Event handler function
--- @return RBXScriptConnection? -- Connection if successful, nil otherwise
local function connectEvent(inst: Instance, propName: string, handler: (...any) -> ()): RBXScriptConnection?
	if type(propName) ~= "string" or type(handler) ~= "function" then
		return nil
	end

	local className = inst.ClassName

	-- Check cache first
	if not eventSignalCache[className] then
		eventSignalCache[className] = {}
	end

	local classCache = eventSignalCache[className]

	-- If we've cached the signal name for this prop on this class, use it directly
	if classCache[propName] then
		local cachedSignalName = classCache[propName]
		if cachedSignalName then
			local signal = tryGetSignal(inst, cachedSignalName)
			if signal then
				return signal:Connect(function(...)
					pcall(handler, ...)
				end)
			end
		end
		-- If cache says nil, we already tried and failed
		return nil
	end

	local aliases = eventAlias[propName]
	local names: { string } = {}

	if aliases then
		for _, n in ipairs(aliases) do
			table.insert(names, n)
		end
	else
		local eventName = propName:match("^on(.+)")
		if eventName then
			table.insert(names, eventName)
			table.insert(names, eventName:sub(1, 1):upper() .. eventName:sub(2))
		end
	end

	for _, evName in ipairs(names) do
		local signal = tryGetSignal(inst, evName)
		if signal then
			-- Cache the successful signal name
			classCache[propName] = evName
			return signal:Connect(function(...)
				pcall(handler, ...)
			end)
		end
	end

	-- Cache that we couldn't find a signal
	classCache[propName] = nil
	return nil
end

--- Sets a property on an Instance, handling events, directives, and special cases
--- @param inst any -- Instance to set property on
--- @param key any -- Property key
--- @param value any -- Property value
--- @param vnode any -- VNode containing connection/directive state
--- @return
local function setProp(inst, key, value, vnode)
	vnode._conns = vnode._conns or {}
	vnode._dirs = vnode._dirs or {}

	if key == "__directives" and type(value) == "table" then
		for _, d in ipairs(value) do
			local hook = directives.get(d.name)

			if hook and hook.mounted and inst then
				local res = hook.mounted(inst, d.value)
				vnode._dirs[d.name] = res
			end
		end

		return
	end

	if type(key) == "string" and key:sub(1, 2) == "on" and type(value) == "function" then
		if vnode._conns[key] and vnode._conns[key].Disconnect then
			pcall(function()
				vnode._conns[key]:Disconnect()
			end)

			vnode._conns[key] = nil
		end

		if key == "onTextChanged" then
			local ok, conn = pcall(function()
				return inst:GetPropertyChangedSignal("Text"):Connect(function()
					pcall(value, inst.Text)
				end)
			end)

			if ok and conn then
				vnode._conns[key] = conn
				return
			end
		end

		local conn = connectEvent(inst, key, value)

		if conn then
			vnode._conns[key] = conn
			return
		end

		if classHasProp(inst, key) and type(inst[key]) == "function" then
			pcall(function()
				inst[key](inst, value)
			end)

			return
		end

		return
	end

	if classHasProp(inst, key) then
		local ok, err = pcall(function()
			inst[key] = value
		end)

		if not ok then
			debugModule.log("Renderer", "Failed to set prop " .. tostring(key) .. ": " .. tostring(err))
		end

		return
	end

	local k2 = key:sub(1, 1):upper() .. key:sub(2)

	if classHasProp(inst, k2) then
		local ok, err = pcall(function()
			inst[k2] = value
		end)

		if not ok then
			debugModule.log("Renderer", "Failed to set prop " .. tostring(k2) .. ": " .. tostring(err))
		end

		return
	end

	if
		(key == "text" or key == "Text") and (inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox"))
	then
		inst.Text = value
		return
	end

	-- Avoid referencing global _G; use Studio mode warnings instead
	if RunService and RunService:IsStudio() then
		debugModule.log("Renderer", "Unknown prop", { key = key, className = inst.ClassName or "Instance" })
	end
end

