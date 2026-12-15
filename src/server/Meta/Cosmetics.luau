--!strict
--------------------------------------------------------------------------------
-- Meta/Cosmetics.luau
-- Puts a player's equipped swag on their character: the hoodie colour (torso
-- and arms in one colour, plus a folded hood on the back) and the lanyard (two
-- straps and a badge card on the chest). Four small welded parts at most, no
-- lights, no neon.
--
-- Applied when a character spawns and again when the profile loads or the
-- loadout changes. Turned players are left alone (Survival restyles them).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MetaConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MetaConfig"))
local Profile = require(script.Parent:WaitForChild("Profile"))

local FOLDER_NAME = "MetaSwag"
local BADGE_COLOR = Color3.fromRGB(232, 230, 222)
local SLEEVE_PARTS = {
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"RightUpperArm",
	"RightLowerArm",
	"Torso",
	"Left Arm",
	"Right Arm",
}

local Cosmetics = {}

local function piece(
	folder: Instance,
	torso: BasePart,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.Fabric
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.CFrame = torso.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = part
	weld.Parent = part
	part.Parent = folder
	return part
end

local function wearHoodie(character: Model, folder: Instance, torso: BasePart, color: Color3)
	-- A shirt texture would cover the colour, so the hoodie replaces it for
	-- this life; the avatar's own shirt is back on the next spawn.
	local shirt = character:FindFirstChildOfClass("Shirt")
	if shirt then
		shirt.ShirtTemplate = ""
	end
	local graphic = character:FindFirstChildOfClass("ShirtGraphic")
	if graphic then
		graphic.Graphic = ""
	end
	local bodyColors = character:FindFirstChildOfClass("BodyColors")
	if bodyColors then
		bodyColors.TorsoColor3 = color
		bodyColors.LeftArmColor3 = color
		bodyColors.RightArmColor3 = color
	end
	for _, name in SLEEVE_PARTS do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = color
		end
	end
	local size = torso.Size
	local hood = CFrame.new(0, size.Y / 2 - 0.12, size.Z / 2 + 0.12) * CFrame.Angles(math.rad(-20), 0, 0)
	piece(folder, torso, "Hood", Vector3.new(math.min(size.X * 0.6, 1.2), 0.55, 0.5), hood, color)
end

local function wearLanyard(folder: Instance, torso: BasePart, color: Color3)
	local size = torso.Size
	local front = -(size.Z / 2 + 0.03) -- characters face -Z
	local top = size.Y / 2
	local lean = math.rad(19.5)
	piece(
		folder,
		torso,
		"StrapL",
		Vector3.new(0.07, 0.95, 0.03),
		CFrame.new(-0.16, top - 0.5, front) * CFrame.Angles(0, 0, lean),
		color
	)
	piece(
		folder,
		torso,
		"StrapR",
		Vector3.new(0.07, 0.95, 0.03),
		CFrame.new(0.16, top - 0.5, front) * CFrame.Angles(0, 0, -lean),
		color
	)
	local badge = piece(
		folder,
		torso,
		"Badge",
		Vector3.new(0.42, 0.55, 0.04),
		CFrame.new(0, top - 1.15, front - 0.01),
		BADGE_COLOR
	)
	badge.Material = Enum.Material.SmoothPlastic
end

--- Dress the player's current character in their equipped swag. Yields
--- briefly while the character finishes loading.
function Cosmetics.apply(player: Player)
	local character = player.Character
	local data = Profile.get(player)
	if not character or not data or player:GetAttribute("Turned") == true then
		return
	end
	local hoodieId, lanyardId = data.equipped.hoodie, data.equipped.lanyard
	local signature = hoodieId .. "|" .. lanyardId
	if character:GetAttribute("SwagApplied") == signature then
		return
	end
	character:SetAttribute("SwagApplied", signature)

	local humanoid = character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	local torsoName = if humanoid.RigType == Enum.HumanoidRigType.R15 then "UpperTorso" else "Torso"
	local torso = character:WaitForChild(torsoName, 5)
	if not torso or not torso:IsA("BasePart") or character.Parent == nil then
		return
	end
	if character:GetAttribute("SwagApplied") ~= signature then
		return -- a newer loadout took over while this one waited
	end

	local old = character:FindFirstChild(FOLDER_NAME)
	if old then
		old:Destroy()
	end
	local hoodie = MetaConfig.find("hoodie", hoodieId)
	local lanyard = MetaConfig.find("lanyard", lanyardId)
	local hoodieColor = if hoodie then hoodie.color else nil
	local lanyardColor = if lanyard then lanyard.color else nil
	if not hoodieColor and not lanyardColor then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	if hoodieColor then
		wearHoodie(character, folder, torso, hoodieColor)
	end
	if lanyardColor then
		wearLanyard(folder, torso, lanyardColor)
	end
	folder.Parent = character
end

function Cosmetics.start()
	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			-- let the avatar's clothing and colours land first
			task.wait(0.5)
			Cosmetics.apply(player)
		end)
		if player.Character then
			task.spawn(Cosmetics.apply, player)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Profile.onChanged(function(player: Player)
		Cosmetics.apply(player)
	end)
end

return Cosmetics
