--!strict
-- NimbusHello.luau
-- Once a night, after the first hours, a monitor the player is looking at
-- types a line to them by name ("hi <DisplayName>."). When they have read it,
-- it adds "i read your commits." and the screen cuts back to its code.
--
-- Client only, nothing on the server: each player gets their own monitor at
-- their own moment, and nobody else sees it. The name is the player's own
-- Roblox display name, already moderated by Roblox.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local NimbusHello = {}

local SCREEN_TAG = GameConfig.TAGS.EMISSIVE_SCREEN
local MIN_DIST, MAX_DIST = 7, 26 -- studs from the camera
local IN_VIEW_DOT = 0.8 -- the screen is somewhere ahead
local READ_DOT = 0.96 -- the player is looking right at it
local READ_SECONDS = 1.1
local GIVE_UP_SECONDS = 12 -- not read by then: it quietly goes back to code
local TYPE_STEP = 0.075
local INK = Color3.fromRGB(120, 170, 255)
local PAPER = Color3.fromRGB(6, 9, 20)

local shown = false
local active: BasePart? = nil

local function blocked(): boolean
	local p = Players.LocalPlayer
	return p:GetAttribute("Downed") == true or p:GetAttribute("Turned") == true or p:GetAttribute("Hiding") == true
end

local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	local char = Players.LocalPlayer.Character
	if char then
		table.insert(ignore, char)
	end
	-- people stay in: a screen behind someone's head is not a screen you can read
	for _, name in { "AtmosphereDust", "AtmosphereGroundFog" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	params.FilterDescendantsInstances = ignore
	return params
end

--- A screen in view with a clear line to its lit face, and which face that is
--- (1 = Front, -1 = Back).
local function findScreen(): (BasePart?, number)
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Custom or blocked() then
		return nil, 0
	end
	local eye = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	local params = rayParams()
	local best: BasePart?, bestSide, bestScore = nil, 0, -1
	for _, inst in CollectionService:GetTagged(SCREEN_TAG) do
		if inst:IsA("BasePart") and inst.Size.X >= 1 and inst.Size.Y >= 0.7 then
			local to = inst.Position - eye
			local dist = to.Magnitude
			if dist >= MIN_DIST and dist <= MAX_DIST and math.abs(to.Y) < 8 then
				local dot = to.Unit:Dot(look)
				local side = if inst.CFrame.LookVector:Dot(-to) > 0 then 1 else -1
				-- the lit face has to point at the player, not just be near
				local facing = (inst.CFrame.LookVector * side):Dot(-to.Unit)
				if dot > IN_VIEW_DOT and facing > 0.5 and dot > bestScore then
					local hit = workspace:Raycast(eye, to, params)
					if not hit or hit.Instance == inst or (hit.Position - inst.Position).Magnitude < 0.9 then
						best, bestSide, bestScore = inst, side, dot
					end
				end
			end
		end
	end
	return best, bestSide
end

--- A thin black panel over the screen's lit face with a terminal on it.
local function overlay(screen: BasePart, side: number): (Part, TextLabel)
	local part = Instance.new("Part")
	part.Name = "NimbusHello"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = PAPER
	part.Size = Vector3.new(screen.Size.X, screen.Size.Y, 0.02)
	part.CFrame = screen.CFrame * CFrame.new(0, 0, -side * (screen.Size.Z / 2 + 0.04))

	local gui = Instance.new("SurfaceGui")
	gui.Face = if side == 1 then Enum.NormalId.Front else Enum.NormalId.Back
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.Parent = part

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = PAPER
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.07, 0.1)
	label.Size = UDim2.fromScale(0.86, 0.8)
	label.FontFace = Font.fromEnum(Enum.Font.Code)
	label.TextColor3 = INK
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = ""
	label.Parent = bg

	local size = Instance.new("UITextSizeConstraint")
	size.MaxTextSize = 64
	size.Parent = label

	part.Parent = workspace
	return part, label
end

local function typeInto(label: TextLabel, before: string, line: string, screen: BasePart)
	for i = 1, #line do
		label.Text = before .. line:sub(1, i) .. "_"
		if i % 2 == 1 then
			AudioPlayer.playAny("sfx_key_laptop_", { parent = screen, volume = 0.35 })
		end
		task.wait(TYPE_STEP + math.random() * 0.05)
	end
	label.Text = before .. line
end

local function run(screen: BasePart, side: number)
	active = screen
	local part, label = overlay(screen, side)
	local name = Players.LocalPlayer.DisplayName
	local first = "hi " .. string.lower(name) .. "."
	label.Text = "_"
	task.wait(0.6)
	typeInto(label, "", first, screen)

	-- wait for the player to actually read it
	local looked, started = 0, os.clock()
	local read = false
	while os.clock() - started < GIVE_UP_SECONDS and part.Parent do
		local cam = workspace.CurrentCamera
		if cam and not blocked() then
			local to = (part.Position - cam.CFrame.Position).Unit
			if to:Dot(cam.CFrame.LookVector) > READ_DOT then
				looked += RunService.RenderStepped:Wait()
			else
				RunService.RenderStepped:Wait()
			end
		else
			RunService.RenderStepped:Wait()
		end
		if looked >= READ_SECONDS then
			read = true
			break
		end
	end

	if read then
		shown = true
		task.wait(0.8)
		typeInto(label, first .. "\n", "i read your commits.", screen)
		task.wait(1.8)
		AudioPlayer.playAny("sfx_ngmi_glitch_", { parent = screen, volume = 0.5 })
		for _ = 1, 3 do
			label.Visible = not label.Visible
			task.wait(0.06 + math.random() * 0.06)
		end
	end
	part:Destroy()
	active = nil
end

--- Look for a screen for up to `window` seconds and play once a night. A
--- screen that is never read does not count; the next one gets a turn.
function NimbusHello.attempt(window: number)
	if shown or active then
		return
	end
	local deadline = os.clock() + window
	task.spawn(function()
		while not shown and os.clock() < deadline do
			if not active then
				local screen, side = findScreen()
				if screen then
					run(screen, side)
					if not shown then
						task.wait(20) -- unread: give it a rest before the next screen
					end
				end
			end
			task.wait(0.5)
		end
	end)
end

function NimbusHello.reset()
	shown = false
	local part = workspace:FindFirstChild("NimbusHello")
	if part then
		part:Destroy()
	end
end

return NimbusHello
