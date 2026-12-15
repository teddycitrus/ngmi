--!strict
--------------------------------------------------------------------------------
-- Survival/Turned.luau
-- Client side of a turned player (player attribute "Turned"):
--   * swipe on click, gamepad R2 or the SWIPE touch button. The server picks
--     the target and answers on TurnedSwipe with whether it landed.
--   * humans who are sprinting glow through walls for a moment (the hunter
--     hears them run). Sprinting is read from the "Sprinting" attribute where
--     it is visible and from how fast the body is moving otherwise.
--   * the transformation sound, for whoever turns.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Net = require(Shared:WaitForChild("Net"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local CFG = NightConfig.Survival
-- Halfway between a human's walk and sprint: faster than this is running.
local RUN_SPEED: number = (GameConfig.Player.walkSpeed + GameConfig.Player.sprintSpeed) / 2
local SIGHT_LINGER = 1.5 -- seconds a runner stays lit after slowing down
local SIGHT_TICK = 0.2

local Turned = {}

local swipeRemote: RemoteEvent? = nil
local lastSwipe = 0
local seenUntil: { [Player]: number } = {}
local highlights: { [Player]: Highlight } = {}
local sightFolder: Folder? = nil

local function isTurned(): boolean
	return player:GetAttribute("Turned") == true
end

local function swipe()
	local remote = swipeRemote
	if not (remote and isTurned()) then
		return
	end
	local now = os.clock()
	if now - lastSwipe < CFG.turnedSwipeCooldown then
		return
	end
	lastSwipe = now
	remote:FireServer()
	AudioPlayer.playAny("sfx_ngmi_swipe_", { volume = 0.5 })
end

local function buildTouchButton()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SwipeTouch"
	gui.DisplayOrder = 20
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui

	-- Left of StaminaController's RUN button.
	local button = Instance.new("TextButton")
	button.Name = "Swipe"
	button.AutoButtonColor = false
	button.AnchorPoint = Vector2.new(1, 1)
	button.Size = UDim2.fromOffset(72, 72)
	button.Position = UDim2.new(1, -(UITheme.Margin + 12 + 76), 1, -166)
	button.BorderSizePixel = 0
	button.BackgroundColor3 = UITheme.Color.Surface
	button.BackgroundTransparency = UITheme.Alpha.Surface
	button.TextColor3 = UITheme.Color.Danger
	button.Text = "SWIPE"
	button.TextSize = 12
	button.FontFace = UITheme.Font.Bold
	button.Parent = gui
	UITheme.corner(button, 36)
	UITheme.outline(button)
	button.Activated:Connect(swipe)

	local function sync()
		gui.Enabled = UserInputService.PreferredInput == Enum.PreferredInput.Touch and isTurned()
	end
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(sync)
	player:GetAttributeChangedSignal("Turned"):Connect(sync)
	sync()
end

--------------------------------------------------------------------------------
-- Runners glow
--------------------------------------------------------------------------------

local function clearSight()
	for other, highlight in highlights do
		highlight:Destroy()
		highlights[other] = nil
	end
	table.clear(seenUntil)
end

local function isRunning(other: Player, root: BasePart): boolean
	if other:GetAttribute("Downed") == true or other:GetAttribute("Hiding") == true then
		return false
	end
	if other:GetAttribute("Sprinting") == true then
		return true
	end
	local v = root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude > RUN_SPEED
end

local function updateSight()
	if not isTurned() then
		if next(highlights) ~= nil then
			clearSight()
		end
		return
	end
	local now = os.clock()
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local human = other:GetAttribute("Turned") ~= true
		if human and character and root and root:IsA("BasePart") and isRunning(other, root) then
			seenUntil[other] = now + SIGHT_LINGER
		end

		local lit = human and character ~= nil and (seenUntil[other] or 0) > now
		local highlight = highlights[other]
		if lit and character then
			if not highlight then
				local f = sightFolder
				if not (f and f.Parent) then
					f = Instance.new("Folder")
					f.Name = "TurnedSight"
					f.Parent = workspace
					sightFolder = f
				end
				highlight = Instance.new("Highlight")
				highlight.Name = "Runner"
				highlight.FillColor = UITheme.Color.Danger
				highlight.FillTransparency = 0.65
				highlight.OutlineColor = UITheme.Color.Danger
				highlight.OutlineTransparency = 0.1
				highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				highlight.Parent = f
				highlights[other] = highlight
			end
			if highlight.Adornee ~= character then
				highlight.Adornee = character
			end
		elseif highlight then
			highlight:Destroy()
			highlights[other] = nil
		end
	end
end

--------------------------------------------------------------------------------
-- Turning sound
--------------------------------------------------------------------------------

local function watchTurn(other: Player)
	other:GetAttributeChangedSignal("Turned"):Connect(function()
		if other:GetAttribute("Turned") ~= true then
			return
		end
		if other == player then
			AudioPlayer.play("sfx_turn_transform", { volume = 0.9 })
			return
		end
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root then
			AudioPlayer.play("sfx_turn_transform", { parent = root, maxDistance = 90 })
		end
	end)
end

function Turned.start()
	buildTouchButton()

	-- Net.remote waits for the server to create the remote.
	task.spawn(function()
		local remote = Net.remote("TurnedSwipe")
		swipeRemote = remote
		remote.OnClientEvent:Connect(function(hit: unknown)
			if hit == true then
				AudioPlayer.playAny("sfx_ngmi_hit_", { volume = 0.7 })
			end
		end)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			swipe()
		end
	end)

	local since = 0
	RunService.Heartbeat:Connect(function(dt: number)
		since += dt
		if since >= SIGHT_TICK then
			since = 0
			updateSight()
		end
	end)

	for _, other in Players:GetPlayers() do
		watchTurn(other)
	end
	Players.PlayerAdded:Connect(watchTurn)
	Players.PlayerRemoving:Connect(function(other: Player)
		seenUntil[other] = nil
		local highlight = highlights[other]
		if highlight then
			highlight:Destroy()
			highlights[other] = nil
		end
	end)
end

return Turned
