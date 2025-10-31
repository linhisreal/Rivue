--!strict
--!optimize 2

--[[
	Hyperscript.luau
    ================
	
	Provides functions for creating virtual DOM nodes (VNodes).
	
	@module h

	@author Rivue
    
	@version 1.0.0
	
	Type Definitions:
    -----------------

		type VNode = {
			type: string | table | (props: table) -> VNode,
			props: { [string]: any }?,
			children: { VNode | string | (() -> VNode) },
			key: any?,
			_uid: {}
		}
	
	Public API:
    -----------
    
		h(type, props?, children?) -> VNode
			'Creates a virtual node representing a UI element'
			
		hIf(condition: boolean, vnode: VNode?) -> VNode?
			'Conditional rendering helper'
			
		hFor<T>(list: { T }, mapper: (T, number) -> VNode?) -> { VNode }
			'List rendering helper'
]]

type VNode = {
	type: string | any,
	props: { [string]: any }?,
	children: { any },
	key: any?,
	_uid: number | {},
}

local debugModule = require(script.Parent:WaitForChild("debug"))
local utils = require(script.Parent:WaitForChild("utils"))

--- Normalizes children to an array format
--- @param children any -- Child nodes (can be string, number, table, function, or nil)
--- @return { any } -- Normalized array of children
local function nomalizeChildren(children: any): { any }
	if children == nil then
		return {}
	end
	local t = type(children)
	if t == "string" or t == "number" then
		return { tostring(children) }
	end
	if t == "table" then
		return children
	end
	if t == "function" then
		return { children }
	end
	return { tostring(children) }
end

