--!strict
--------------------------------------------------------------------------------
-- DeskBeacon.client.luau
-- A personal, through-walls marker for where the local player should work.
--
--   * In the evening (before midnight) it first marks the player's own desk
--     (AssignedDeskId) until they have stood near it (local attribute
--     FoundDesk), then the nearest terminal until the evening commit is in.
--   * During the night it points at the nearest terminal on a powered floor
--     (models tagged "Terminal" by TerminalManager, attribute Floor, gated by
--     workspace FloorPower<n>). It hides while the player is typing, downed or
--     turned, when no floor has power, and once every commit is shipped.
--   * On the daytime phases (admin only now) it marks the player's assigned
--     desk (AssignedDeskId), as before.
--
-- Built on the client, so each player only sees their own marker: a
-- BillboardGui label with the distance and a thin neon column. Both keep the
-- names CutsceneHide looks for.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local DESK_TAG = GameConfig.TAGS.PLAYER_DESK
local TERMINAL_TAG = "Terminal"
local Phase = GameConfig.Phase

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local GameStateChanged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("GameStateChanged") :: RemoteEvent

local FLOAT_HEIGHT = 6 -- studs above the target the label floats
local FADE_DISTANCE = 6 -- within this the marker hides (you're there)
local PILLAR_HEIGHT = 14
local RETARGET_SECONDS = 0.5
local FLOOR_PENALTY = 3 -- a stud of height counts this much when choosing a terminal
local DESK_COLOR = Color3.fromRGB(90, 200, 255)
local TERMINAL_COLOR = Color3.fromRGB(90, 255, 140)

--------------------------------------------------------------------------------
-- The marker (built once, moved between targets)
--------------------------------------------------------------------------------
local pillar = Instance.new("Part")
pillar.Name = "DeskBeaconPillar"
pillar.Anchored = true
pillar.CanCollide = false
pillar.CanQuery = false
pillar.CanTouch = false
pillar.CastShadow = false
pillar.Material = Enum.Material.Neon
pillar.Transparency = 1
pillar.Size = Vector3.new(0.4, PILLAR_HEIGHT, 0.4)
pillar.Parent = workspace

local billboard = Instance.new("BillboardGui")
billboard.Name = "DeskBeaconLabel"
billboard.AlwaysOnTop = true
billboard.LightInfluence = 0
billboard.Enabled = false
billboard.Size = UDim2.new(0, 130, 0, 52)
billboard.StudsOffsetWorldSpace = Vector3.new(0, FLOAT_HEIGHT, 0)
billboard.Parent = pillar

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, 0, 0, 26)
title.BackgroundTransparency = 1
title.Text = ""
title.FontFace = UITheme.Font.Bold
title.TextSize = 13
title.TextStrokeTransparency = 0.3
title.TextStrokeColor3 = Color3.new(0, 0, 0)
title.Parent = billboard

local distLabel = Instance.new("TextLabel")
distLabel.Name = "Distance"
distLabel.Size = UDim2.new(1, 0, 0, 20)
distLabel.Position = UDim2.new(0, 0, 0, 26)
distLabel.BackgroundTransparency = 1
distLabel.Text = ""
distLabel.FontFace = UITheme.Font.Mono
distLabel.TextSize = 12
distLabel.TextColor3 = UITheme.Color.Text
distLabel.TextStrokeTransparency = 0.4
distLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
distLabel.Parent = billboard

--------------------------------------------------------------------------------
-- Targets
--------------------------------------------------------------------------------
local phase: number? = nil -- unknown until the first GameStateChanged

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function partOf(inst: Instance, childName: string?): BasePart?
	if inst:IsA("BasePart") then
		return inst
	elseif inst:IsA("Model") then
		local named = if childName then inst:FindFirstChild(childName) else nil
		if named and named:IsA("BasePart") then
			return named
		end
		return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
	end
	return nil
end

local function assignedDesk(): BasePart?
	local deskId = player:GetAttribute("AssignedDeskId")
	if deskId == nil then
		return nil
	end
	for _, desk in CollectionService:GetTagged(DESK_TAG) do
		if desk:GetAttribute("DeskId") == deskId then
			return partOf(desk)
		end
	end
	return nil
end

local function projectDone(): boolean
	local folder = ReplicatedStorage:FindFirstChild("Night")
	local done = folder and folder:GetAttribute("Commits")
	local needed = folder and folder:GetAttribute("CommitsNeeded")
	return typeof(done) == "number" and typeof(needed) == "number" and needed > 0 and done >= needed
end

local function nearestTerminal(from: Vector3): BasePart?
	local best: BasePart? = nil
	local bestCost = math.huge
	for _, terminal in CollectionService:GetTagged(TERMINAL_TAG) do
		local floor = terminal:GetAttribute("Floor")
		if typeof(floor) == "number" and workspace:GetAttribute("FloorPower" .. floor) ~= false then
			local part = partOf(terminal, "Desk")
			if part then
				local d = part.Position - from
				local cost = Vector3.new(d.X, 0, d.Z).Magnitude + math.abs(d.Y) * FLOOR_PENALTY
				if cost < bestCost then
					best, bestCost = part, cost
				end
			end
		end
	end
	return best
end

local function nightNumber(name: string): number?
	local folder = ReplicatedStorage:FindFirstChild("Night")
	local value = folder and folder:GetAttribute(name)
	return if typeof(value) == "number" then value else nil
end

--- Before midnight: the desk first, then a terminal until main is frozen.
local function eveningTarget(from: Vector3): (BasePart?, string, Color3)
	if player:GetAttribute("FoundDesk") ~= true then
		local desk = assignedDesk()
		if desk and (desk.Position - from).Magnitude <= NightConfig.Evening.deskFoundRange then
			player:SetAttribute("FoundDesk", true)
		elseif desk then
			return desk, "YOUR DESK", DESK_COLOR
		end
	end
	if (nightNumber("Commits") or 0) >= NightConfig.Evening.commitCap or playerGui:FindFirstChild("TerminalUI") then
		return nil, "", TERMINAL_COLOR
	end
	return nearestTerminal(from), "TERMINAL", TERMINAL_COLOR
end

--- What to point at right now, with its label and colour.
local function pickTarget(from: Vector3): (BasePart?, string, Color3)
	local hour = nightNumber("Hour")
	if phase == Phase.NIGHT2 and hour ~= nil and hour < 0 then
		return eveningTarget(from)
	end
	if #CollectionService:GetTagged(TERMINAL_TAG) > 0 then
		if
			player:GetAttribute("Downed") == true
			or player:GetAttribute("Turned") == true
			or projectDone()
			or playerGui:FindFirstChild("TerminalUI")
		then
			return nil, "", TERMINAL_COLOR
		end
		return nearestTerminal(from), "TERMINAL", TERMINAL_COLOR
	end
	if phase == nil or phase == Phase.DAY1 or phase == Phase.DAY2 then
		return assignedDesk(), "YOUR DESK", DESK_COLOR
	end
	return nil, "", DESK_COLOR
end

-- The phase arrives from the remote and from ReplicatedStorage.CurrentPhase,
-- which also covers a late joiner whose remote fired before this script ran.
local function onPhase(value: unknown)
	if typeof(value) ~= "number" or value == phase then
		return
	end
	player:SetAttribute("FoundDesk", nil) -- every night starts lost
	phase = value
end
GameStateChanged.OnClientEvent:Connect(function(data: unknown)
	if typeof(data) == "table" then
		onPhase((data :: any).phase)
	end
end)
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(onPhase)
		onPhase(phaseValue.Value)
	end
end)

--------------------------------------------------------------------------------
-- Update
--------------------------------------------------------------------------------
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
		pillar.Transparency = if on then 0.55 else 1
	end
end

RunService.RenderStepped:Connect(function(dt: number)
	local root = rootPart()
	local camera = workspace.CurrentCamera
	if not root or (camera and camera.CameraType == Enum.CameraType.Scriptable) then
		setShown(false)
		return
	end

	sinceRetarget += dt
	if sinceRetarget >= RETARGET_SECONDS or (target and not target.Parent) then
		sinceRetarget = 0
		local part, text, color = pickTarget(root.Position)
		if part ~= target then
			target = part
			shownMeters = nil
			if part then
				billboard.Adornee = part
				pillar.CFrame = CFrame.new(part.Position + Vector3.new(0, PILLAR_HEIGHT / 2 + 1.5, 0))
			end
		end
		if title.Text ~= text then
			title.Text = text
		end
		title.TextColor3 = color
		pillar.Color = color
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
