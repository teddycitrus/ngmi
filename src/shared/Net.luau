--!strict
--------------------------------------------------------------------------------
-- Net.luau
-- Remotes added by the All-Nighter systems. The server creates each one on
-- first use under ReplicatedStorage.Remotes (the Rojo-defined folder); clients
-- wait for it. New remotes go through here instead of default.project.json so
-- several systems can add theirs without touching one shared file.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

local function folder(): Instance
	return ReplicatedStorage:WaitForChild("Remotes")
end

local function get(name: string, className: string): Instance
	local parent = folder()
	if RunService:IsServer() then
		local found = parent:FindFirstChild(name)
		if found and found.ClassName == className then
			return found
		end
		local made = Instance.new(className)
		made.Name = name
		made.Parent = parent
		return made
	end
	return parent:WaitForChild(name)
end

function Net.remote(name: string): RemoteEvent
	return get(name, "RemoteEvent") :: RemoteEvent
end

function Net.func(name: string): RemoteFunction
	return get(name, "RemoteFunction") :: RemoteFunction
end

return Net
