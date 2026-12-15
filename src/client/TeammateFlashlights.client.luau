--!strict
--------------------------------------------------------------------------------
-- TeammateFlashlights.client.luau
-- Teammates' flashlights. Each player's flashlight is a local rig
-- (FlashlightController, Flashlight/Rig) that nobody else sees; the server
-- mirrors its switch onto the character as "FlashlightOn"
-- (FlashlightReplicator). While that is true this draws a dim, shadowless
-- SpotLight from the other player's head, so a teammate's beam shows in the
-- dark. The local player's own rig is left alone. At most one light per other
-- player, well inside the light budget.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer

local ATTR = "FlashlightOn"
local LIGHT_NAME = "TeammateFlashlight"
local RANGE = 30
local BRIGHTNESS = 1.5
local ANGLE = 45
local COLOR = Color3.fromRGB(236, 204, 148) -- FlashlightController's beam

local function sync(character: Model)
	local head = character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local existing = head:FindFirstChild(LIGHT_NAME)
	if character:GetAttribute(ATTR) == true then
		if not existing then
			local light = Instance.new("SpotLight")
			light.Name = LIGHT_NAME
			light.Face = Enum.NormalId.Front
			light.Range = RANGE
			light.Brightness = BRIGHTNESS
			light.Angle = ANGLE
			light.Color = COLOR
			light.Shadows = false
			light.Parent = head
		end
	elseif existing then
		existing:Destroy()
	end
end

local function watchCharacter(character: Model)
	character:GetAttributeChangedSignal(ATTR):Connect(function()
		sync(character)
	end)
	-- The attribute can arrive before the head has streamed in.
	task.spawn(function()
		character:WaitForChild("Head", 10)
		if character.Parent then
			sync(character)
		end
	end)
end

local function watchPlayer(player: Player)
	if player == localPlayer then
		return
	end
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
