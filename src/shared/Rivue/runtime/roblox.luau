--!strict
--!optimize 2
--!native

--[[
	roblox.luau
	===========
	
	Roblox-specific reactive utilities that integrate native Roblox APIs
	with the Rivue's reactivity system.
	
	@module roblox
	
	@author Rivue
	
	@version 1.0.0
	
	Public API:
	-----------
	
        attributeRef(instance: Instance, attributeName: string, defaultValue?: T) -> Ref<T>
            Creates a reactive reference to an Instance attribute that syncs bidirectionally.
            Changes to ref.value update the attribute, attribute changes update ref.value.
            
        useTag(tagName: string, onAdded: (instance: Instance) -> (() -> ())?) -> ()
            Registers callbacks 'for' instances with a CollectionService tag.
            Returns cleanup 'function' from onAdded callback 'for' automatic cleanup.
            Must be called during component setup().
            
        onRenderStepped(callback: (deltaTime: number) -> ()) -> ()
            Registers a callback 'for' RunService.RenderStepped event.
            Auto-disconnects on component unmount. Must be called during setup().
            
        onHeartbeat(callback: (deltaTime: number) -> ()) -> ()
            Registers a callback 'for' RunService.Heartbeat event.
            Auto-disconnects on component unmount. Must be called during setup().
            
        onStepped(callback: (time: number, deltaTime: number) -> ()) -> ()
            Registers a callback 'for' RunService.Stepped event.
            Auto-disconnects on component unmount. Must be called during setup().
	
	Usage Examples:
	---------------
	
        -- Attribute reactivity
        local health = Rivue.attributeRef(character, "Health", 100)
        watch(health, function(newHealth)
            print("Health changed:", newHealth)
        end)
        
        -- CollectionService integration
        Rivue.useTag("Enemy", function(enemy)
            print("Enemy spawned:", enemy.Name)
            return function()
                print("Enemy despawned:", enemy.Name)
            end
        end)
        
        -- RunService hooks
        Rivue.onRenderStepped(function(dt)
            -- Update camera or UI every frame
        end)
	
	Implementation Notes:
	---------------------
	
	- attributeRef creates a two-way binding with GetAttributeChangedSignal
	- useTag automatically handles tag addition/removal during component lifecycle
	- RunService hooks auto-disconnect on component unmount via onUnmounted
	- All utilities require being called during component setup() for proper cleanup
]]

local reactivity = require(script.Parent:WaitForChild("reactivity"))
local componentAPI = require(script.Parent:WaitForChild("component"))
local debugModule = require(script.Parent:WaitForChild("debug"))
local utils = require(script.Parent:WaitForChild("utils"))

