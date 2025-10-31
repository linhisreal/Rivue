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

