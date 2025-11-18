--!strict
--!optimize 2
--!native

--[[
	Remote Communication
    ====================
	
	Client-side wrapper for RemoteEvents with request/response patterns.
	
	@module remote

	@author Rivue

	@version 1.0.0
	
	Type Definitions:
    -----------------

		type RemoteRequest = {
			action: string,
			payload: any,
			id: string?
		}
		
		type RemoteResponse = {
			id: string,
			ok: boolean,
			data: any?,
			error: string?
		}
	
	Public API:
    -----------

		request(actionName: string, payload: any, timeout?: number) -> (data?, error?)
			'Sends a request to server and waits for response'
			
		fire(actionName: string, payload: any)
			'Fires a one-way event to server (no response expected)'
			
		on(eventName: string, callback: (...any) -> ()) -> RBXScriptConnection
			'Listens for server events'
	
	Server Implementation:
    ----------------------

		The server must respond using the Response RemoteEvent:
		
		local requestEvent = ReplicatedStorage.RemoteEvents.Request
		local responseEvent = ReplicatedStorage.RemoteEvents.Response
		
		requestEvent.OnServerEvent:Connect(function(player, req)
			if req.action == "getData" then
				local data = { ... }
				responseEvent:FireClient(player, {
					id = req.id,
					ok = true,
					data = data
				})
			end
		end)
]]

type RemoteRequest = {
	action: string,
	payload: any,
	id: string?,
}

type RemoteResponse = {
	id: string,
	ok: boolean,
	data: any?,
	error: string?,
}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local debugModule = require(script.Parent:WaitForChild("debug"))

local Remote: any = {}
Remote.__index = Remote

--- Gets or creates the RemoteEvents folder in ReplicatedStorage
--- @return Folder -- RemoteEvents folder
local function getFolder(): Folder
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents") :: Folder?
	if not folder then
		local newFolder = Instance.new("Folder")
		newFolder.Name = "RemoteEvents"
		newFolder.Parent = ReplicatedStorage
		return newFolder
	end
	return folder
end

--- Gets or creates the Request RemoteEvent
--- @return RemoteEvent -- Request event for client->server communication
local function getRequestEvent(): RemoteEvent
	local folder = getFolder()
	local ev = folder:FindFirstChild("Request") :: RemoteEvent?
	if not ev then
		local newEv = Instance.new("RemoteEvent")
		newEv.Name = "Request"
		newEv.Parent = folder
		return newEv
	end
	return ev
end

--- Gets or creates the Response RemoteEvent
--- @return RemoteEvent -- Response event for server->client communication
local function getResponseEvent(): RemoteEvent
	local folder = getFolder()
	local ev = folder:FindFirstChild("Response") :: RemoteEvent?
	if not ev then
		local newEv = Instance.new("RemoteEvent")
		newEv.Name = "Response"
		newEv.Parent = folder
		return newEv
	end
	return ev
end

-- Payload validation helpers
local MAX_PAYLOAD_SIZE = 20000 -- 20KB limit

