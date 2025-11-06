--!strict
--!optimize 2
--!native

--[[
	Directives.luau
    ===============
	
	Directive system for custom element behaviors and v-model helpers.
	
	@module directives

	@author Rivue

	@version 1.0.0
	
	Type Definitions:
    -----------------

		type DirectiveHooks = {
			mounted: ((el: Instance, value: any) -> any)?,
			updated: ((el: Instance, value: any, cleanup: any) -> any)?,
			unmounted: ((el: Instance, cleanup: any) -> ())?
		}
		
		type Ref<T> = { value: T, _is_ref: true }
	
	Public API:
    -----------

		register(name: string, hooks: DirectiveHooks)
			'Registers a custom directive'
			
		get(name: string) -> DirectiveHooks?
			'Gets a registered directives hooks'
			
		vModelText(ref: Ref<string>) -> { Text: string, onTextChanged: function }
			'Two-way binding helper for text inputs'
			
		vModelProp(ref: Ref<any>, propName: string, eventName?: string) -> table
			'Generic two-way binding helper'
	
	Built-in Directives:
    --------------------

		focus - Auto-focuses an element when mounted
		click-outside - Triggers callback when clicking outside element
]]

type DirectiveHooks = {
	mounted: ((el: any, value: any) -> any)?,
	updated: ((el: any, value: any, cleanup: any) -> any)?,
	unmounted: ((el: any, cleanup: any) -> ())?,
}

type Ref<T> = { value: T, _is_ref: boolean }

local UserInputService = game:GetService("UserInputService")
local reactivity = require(script.Parent:WaitForChild("reactivity"))
local debugModule = require(script.Parent:WaitForChild("debug"))

