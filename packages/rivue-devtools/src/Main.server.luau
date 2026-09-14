--!nonstrict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

-- a plugin can't require the game's modules, so the runtime mirrors components into attributes

local Rivue = require(script.Parent:WaitForChild("RivueUI"))
local DevTools = require(script.Parent:WaitForChild("App"))

local self = plugin :: Plugin

local toolbar = self:CreateToolbar("Rivue")
local button = toolbar:CreateButton("DevTools", "Show the Rivue components on screen", "")
button.ClickableWhenViewportHidden = true

-- docked right and closed until opened; 340 x 520 when floating, never smaller than 260 x 240
-- (https://create.roblox.com/docs/reference/engine/classes/DockWidgetPluginGui)
local widget = self:CreateDockWidgetPluginGuiAsync(
	"RivueDevTools",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 340, 520, 260, 240)
)
widget.Title = `Rivue DevTools {Rivue.version}`

DevTools.setOpenScript(function(script, line)
	self:OpenScript(script, line)
end)
DevTools.setSettingsStore({
	get = function(key)
		return self:GetSetting(`RivueDevTools.{key}`)
	end,
	set = function(key, value)
		self:SetSetting(`RivueDevTools.{key}`, value)
	end,
})

local app = nil
local stop: (() -> ())? = nil
local function setOpen(open: boolean)
	button:SetActive(open)
	if open and not app then
		stop = DevTools.start()
		local created = Rivue.createApp(DevTools.App)
		created:mount(widget)
		app = created
	elseif not open and app then
		app:unmount()
		app = nil
		if stop then
			stop()
			stop = nil
		end
	end
end

button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	setOpen(widget.Enabled)
end)
setOpen(widget.Enabled)

self.Unloading:Connect(function()
	setOpen(false)
end)
