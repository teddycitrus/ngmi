--!strict
--------------------------------------------------------------------------------
-- ItemFX.client.luau
-- Sounds for item events the server announces on the ItemFX remote
-- (InventoryManager). For now that is one: a thrown rubber duck landing, which
-- squeaks at the duck in 3D. Silent until the sfx_duck_squeak_ clips exist.
--------------------------------------------------------------------------------

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local ItemFX = Net.remote("ItemFX")

local function squeak(pos: Vector3, part: Instance?)
	local parent: Instance
	if part and part:IsA("BasePart") and part.Parent then
		parent = part
	else
		-- the duck is not streamed in here; squeak from where it landed
		local anchor = Instance.new("Attachment")
		anchor.WorldPosition = pos
		anchor.Parent = workspace.Terrain
		Debris:AddItem(anchor, 4)
		parent = anchor
	end
	AudioPlayer.playAny("sfx_duck_squeak_", { parent = parent, volume = 1.4, maxDistance = 90 })
end

ItemFX.OnClientEvent:Connect(function(data: any)
	if typeof(data) == "table" and data.k == "duck" and typeof(data.pos) == "Vector3" then
		squeak(data.pos, data.part)
	end
end)
