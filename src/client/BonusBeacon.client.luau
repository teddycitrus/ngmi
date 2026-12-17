--!strict
--------------------------------------------------------------------------------
-- BonusBeacon.client.luau
-- A gold, through-walls marker for the nearest bonus objective, alongside
-- DeskBeacon's marker for the main one.
--
-- Targets are parts the server tags "BonusTarget" (Night/DirectorPizza tags
-- the floor 2 pizza while it is out). Each carries BonusLabel (the marker's
-- text) and BonusDoneAttribute (a player attribute that, once true, means this
-- player is done with it). The marker hides while bonus objectives are toggled
-- off (local player attribute ShowBonus == false, set by ObjectivesUI), while
-- downed or turned, during cutscenes (Scriptable camera) and once close.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local TAG = "BonusTarget"
local COLOR = Color3.fromRGB(240, 184, 80)
local FLOAT_HEIGHT = 5
local FADE_DISTANCE = 7
local PILLAR_HEIGHT = 12
local RETARGET_SECONDS = 0.5
local FLOOR_PENALTY = 3 -- a stud of height counts this much when choosing

local player = Players.LocalPlayer

local pillar = Instance.new("Part")
pillar.Name = "BonusBeaconPillar"
pillar.Anchored = true
pillar.CanCollide = false
pillar.CanQuery = false
pillar.CanTouch = false
pillar.CastShadow = false
pillar.Material = Enum.Material.Neon
pillar.Color = COLOR
pillar.Transparency = 1
pillar.Size = Vector3.new(0.3, PILLAR_HEIGHT, 0.3)
pillar.Parent = workspace

local billboard = Instance.new("BillboardGui")
billboard.Name = "BonusBeaconLabel"
billboard.AlwaysOnTop = true
billboard.LightInfluence = 0
billboard.Enabled = false
billboard.Size = UDim2.new(0, 120, 0, 46)
billboard.StudsOffsetWorldSpace = Vector3.new(0, FLOAT_HEIGHT, 0)
billboard.Parent = pillar

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 22)
title.BackgroundTransparency = 1
title.FontFace = UITheme.Font.Bold
title.TextSize = 13
title.TextColor3 = COLOR
title.TextStrokeTransparency = 0.3
title.TextStrokeColor3 = Color3.new(0, 0, 0)
title.Parent = billboard

local distLabel = Instance.new("TextLabel")
distLabel.Size = UDim2.new(1, 0, 0, 18)
distLabel.Position = UDim2.new(0, 0, 0, 22)
distLabel.BackgroundTransparency = 1
distLabel.FontFace = UITheme.Font.Mono
distLabel.TextSize = 12
distLabel.TextColor3 = UITheme.Color.Text
distLabel.TextStrokeTransparency = 0.4
distLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
distLabel.Parent = billboard

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function wanted(): boolean
	return player:GetAttribute("ShowBonus") ~= false
		and player:GetAttribute("Downed") ~= true
		and player:GetAttribute("Turned") ~= true
end

local function nearest(from: Vector3): BasePart?
	local best: BasePart? = nil
	local bestCost = math.huge
	for _, inst in CollectionService:GetTagged(TAG) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(workspace) then
			local done = inst:GetAttribute("BonusDoneAttribute")
			if typeof(done) == "string" and player:GetAttribute(done) == true then
				continue
			end
			local d = inst.Position - from
			local cost = Vector3.new(d.X, 0, d.Z).Magnitude + math.abs(d.Y) * FLOOR_PENALTY
			if cost < bestCost then
				best, bestCost = inst, cost
			end
		end
	end
	return best
end

local target: BasePart? = nil
local sinceRetarget = RETARGET_SECONDS
local shown = false
local shownMeters: number? = nil

local function setShown(on: boolean)
	-- Compared against the live value: CutsceneHide also switches the label.
	if billboard.Enabled ~= on then
		billboard.Enabled = on
	end
	if shown ~= on then
		shown = on
		pillar.Transparency = if on then 0.6 else 1
	end
end

RunService.RenderStepped:Connect(function(dt: number)
	local root = rootPart()
	local camera = workspace.CurrentCamera
	if not root or (camera and camera.CameraType == Enum.CameraType.Scriptable) or not wanted() then
		setShown(false)
		return
	end

	sinceRetarget += dt
	if sinceRetarget >= RETARGET_SECONDS or (target and not target:IsDescendantOf(workspace)) then
		sinceRetarget = 0
		local part = nearest(root.Position)
		if part ~= target then
			target = part
			shownMeters = nil
			if part then
				billboard.Adornee = part
				pillar.CFrame = CFrame.new(part.Position + Vector3.new(0, PILLAR_HEIGHT / 2 + 1, 0))
				local label = part:GetAttribute("BonusLabel")
				title.Text = if typeof(label) == "string" then label else "BONUS"
			end
		end
	end

	local part = target
	if not part then
		setShown(false)
		return
	end
	local dist = (root.Position - part.Position).Magnitude
	if dist <= FADE_DISTANCE then
		setShown(false)
		return
	end
	setShown(true)
	local meters = math.floor(dist)
	if meters ~= shownMeters then
		shownMeters = meters
		distLabel.Text = string.format("%dm", meters)
	end
end)
