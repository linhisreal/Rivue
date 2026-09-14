--!nonstrict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local TweenService = game:GetService("TweenService")

local Highlight = {}

local overlay: ScreenGui? = nil
local box: Frame? = nil
local conns: { RBXScriptConnection } = {}
local parentOverride: Instance? = nil

--- tests mount the overlay somewhere they can look at it
function Highlight.setParent(parent: Instance?)
	parentOverride = parent
end

local function container(): Instance?
	if parentOverride then
		return parentOverride
	end
	local ok, coreGui = pcall(game.GetService, game, "CoreGui")
	return if ok then coreGui else nil
end

local function disconnect()
	for _, conn in conns do
		conn:Disconnect()
	end
	table.clear(conns)
end

function Highlight.hide()
	disconnect()
	if overlay then
		overlay:Destroy()
		overlay = nil
		box = nil
	end
end

--- only GuiObjects on a ScreenGui have a screen position, so anything else (a SurfaceGui, a
--- Folder root) is skipped rather than outlined in the wrong place
function Highlight.show(target: Instance)
	Highlight.hide()
	if not target:IsA("GuiObject") then
		return
	end
	local screen = target.Parent
	while screen and not screen:IsA("LayerCollector") do
		screen = screen.Parent
	end
	local parent = container()
	if not (screen and screen:IsA("ScreenGui")) or not parent then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "RivueDevToolsHighlight"
	gui.DisplayOrder = 2 ^ 31 - 1
	gui.IgnoreGuiInset = screen.IgnoreGuiInset
	gui.ResetOnSpawn = false

	local frame = Instance.new("Frame")
	frame.Name = "Outline"
	frame.BackgroundColor3 = Color3.fromRGB(31, 111, 235)
	frame.BackgroundTransparency = 0.85
	frame.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(31, 111, 235)
	stroke.Thickness = 2
	stroke.Parent = frame
	frame.Parent = gui

	local guiObject = target :: GuiObject
	local function place()
		frame.Position = UDim2.fromOffset(guiObject.AbsolutePosition.X, guiObject.AbsolutePosition.Y)
		frame.Size = UDim2.fromOffset(guiObject.AbsoluteSize.X, guiObject.AbsoluteSize.Y)
	end
	place()
	table.insert(conns, guiObject:GetPropertyChangedSignal("AbsolutePosition"):Connect(place))
	table.insert(conns, guiObject:GetPropertyChangedSignal("AbsoluteSize"):Connect(place))
	table.insert(
		conns,
		guiObject.AncestryChanged:Connect(function()
			if not guiObject:IsDescendantOf(game) then
				Highlight.hide()
			end
		end)
	)

	gui.Parent = parent
	overlay = gui
	box = frame
end

function Highlight.current(): Frame?
	return box
end

local flashes: ScreenGui? = nil

function Highlight.flash(target: Instance)
	if not target:IsA("GuiObject") then
		return
	end
	local parent = container()
	if not parent then
		return
	end
	if not flashes or flashes.Parent == nil then
		local gui = Instance.new("ScreenGui")
		gui.Name = "RivueDevToolsUpdates"
		gui.DisplayOrder = 2 ^ 31 - 2
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.Parent = parent
		flashes = gui
	end
	local guiObject = target :: GuiObject
	local frame = Instance.new("Frame")
	frame.Name = "Flash"
	frame.BackgroundTransparency = 1
	frame.Position = UDim2.fromOffset(guiObject.AbsolutePosition.X, guiObject.AbsolutePosition.Y)
	frame.Size = UDim2.fromOffset(guiObject.AbsoluteSize.X, guiObject.AbsoluteSize.Y)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(126, 232, 192)
	stroke.Thickness = 2
	stroke.Parent = frame
	frame.Parent = flashes
	TweenService:Create(stroke, TweenInfo.new(0.6), { Transparency = 1 }):Play()
	task.delay(0.6, function()
		frame:Destroy()
	end)
end

function Highlight.clearFlashes()
	if flashes then
		flashes:Destroy()
		flashes = nil
	end
end

return Highlight
