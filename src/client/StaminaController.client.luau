--!strict
--------------------------------------------------------------------------------
-- StaminaController.client.luau
-- Sprint + energy system for Not Gonna Make It.
--
-- Responsibilities:
--   * Draw an energy bar in the bottom-left corner of the screen
--   * Sprint while Shift (or the touch RUN button) is held and energy remains
--   * Regenerate energy when not sprinting (after a short delay)
--   * Drive the player's WalkSpeed between the walk / sprint values
--   * Publish a "Sprinting" attribute on the LocalPlayer so CameraController can
--     switch its sway from gentle (walk) to rapid (sprint)
--   * Drain slower after the player ate the evening pizza (AtePizza)
--   * Refill energy to full when the server reports an energy drink was used
--     (EnergyRefilled remote, fired by InventoryManager)
--   * C or the touch CROUCH button toggles crouch: slower walk, no sprint.
--     Publishes "Crouching" on the LocalPlayer and replicates it to the
--     character via the CrouchState remote so CharacterAnimator can pose the
--     body for everyone
--   * Touch buttons (RUN, CROUCH, PEEK left / right), shown only while
--     UserInputService.PreferredInput is Touch. The peek buttons publish the
--     LocalPlayer attribute "PeekInput" (-1 left, 0 none, 1 right) for the
--     camera's corner peek to read.
--
-- Design notes:
--   * This script is the authority on the local character's WalkSpeed for normal
--     movement. It only writes WalkSpeed on sprint-state transitions, and never
--     overrides an external freeze (e.g. NPCDialogue sets WalkSpeed = 0), so
--     scripted cutscene/dialogue locks keep working.
--   * WalkSpeed set on the client replicates to the server, which is exactly how
--     the NGMI AI "hears" sprinting players (it checks WalkSpeed > base).
--   * A Downed player (player attribute) crawls and cannot sprint or crouch; a
--     Turned player walks and sprints at the NightConfig.Survival speeds.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local NightConfig = require(ReplicatedStorage.Shared:WaitForChild("NightConfig"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local EnergyRefilled = Remotes:WaitForChild("EnergyRefilled") :: RemoteEvent
local CrouchState = Remotes:WaitForChild("CrouchState") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

--------------------------------------------------------------------------------
-- Tunables
--------------------------------------------------------------------------------

local MAX_ENERGY = 100
local DRAIN_PER_SEC = 22 -- ~4.5 seconds of sprint from full
local REGEN_PER_SEC = 14
local REGEN_DELAY = 0.8 -- seconds after sprinting before energy starts refilling
local MIN_ENERGY_TO_START = 8 -- must have at least this much to begin sprinting again

local BASE_WALK = GameConfig.Player.walkSpeed -- 16
local SPRINT_WALK = GameConfig.Player.sprintSpeed -- 24
local CROUCH_WALK = 6

local CROUCH_KEY = Enum.KeyCode.C
-- Standing up needs this much free space above the head, or the player stays
-- down (no popping up through a desk).
local STAND_CLEARANCE = 2.2

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

local energy: number = MAX_ENERGY
local sprintHeld: boolean = false
local isSprinting: boolean = false
local timeSinceSprint: number = 0
local isCrouching: boolean = false

local function isDowned(): boolean
	return player:GetAttribute("Downed") == true
end

local function isTurned(): boolean
	return player:GetAttribute("Turned") == true
end

--- Walking speed for the state the player is in (crouch aside).
local function baseWalk(): number
	if isDowned() then
		return NightConfig.Survival.downedCrawlSpeed
	elseif isTurned() then
		return NightConfig.Survival.turnedWalkSpeed
	end
	return BASE_WALK
end

local function sprintWalk(): number
	return if isTurned() then NightConfig.Survival.turnedSprintSpeed else SPRINT_WALK
end

--------------------------------------------------------------------------------
-- Energy Bar UI (bottom-left corner)
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "StaminaHUD"
gui.DisplayOrder = 15
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = playerGui

-- Hairline meter in the bottom-left corner; FlashlightController stacks its
-- battery meter directly above this one.
local meter = UITheme.meter(gui, "Energy", 180)
local frame = meter.root
frame.Name = "EnergyFrame"
frame.AnchorPoint = Vector2.new(0, 1)
frame.Position = UDim2.new(0, UITheme.Margin, 1, -UITheme.Margin)
local barFill = meter.fill

--------------------------------------------------------------------------------
-- UI update
--------------------------------------------------------------------------------

local FULL_COLOR = UITheme.Color.Text
local LOW_COLOR = UITheme.Color.Danger
local SPRINT_COLOR = UITheme.Color.Warn

local shownPct: number? = nil -- last value written to the fill and the attribute

local function updateBar()
	local pct = math.clamp(energy / MAX_ENERGY, 0, 1)
	if pct ~= shownPct then
		shownPct = pct
		barFill.Size = UDim2.new(pct, 0, 1, 0)

		-- Publish alongside the existing "Sprinting" attribute so other client systems
		-- (HUD/Winded's out-of-breath look) can read exhaustion without duplicating
		-- the sprint model or reaching into this script.
		player:SetAttribute("Energy", pct)
	end

	if pct < 0.25 then
		barFill.BackgroundColor3 = LOW_COLOR
	elseif isSprinting then
		barFill.BackgroundColor3 = SPRINT_COLOR
	else
		barFill.BackgroundColor3 = FULL_COLOR
	end
end

--------------------------------------------------------------------------------
-- Character / humanoid helpers
--------------------------------------------------------------------------------

local function getHumanoid(): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Humanoid")
end

--- Apply (or release) the sprint state, writing WalkSpeed and the shared attribute.
local function setSprintState(on: boolean)
	isSprinting = on
	player:SetAttribute("Sprinting", on)

	local humanoid = getHumanoid()
	if not humanoid then
		return
	end

	if on then
		humanoid.WalkSpeed = sprintWalk()
	else
		-- Never override an external freeze (dialogue/cutscene sets WalkSpeed = 0)
		if humanoid.WalkSpeed > 0 then
			humanoid.WalkSpeed = if isCrouching then CROUCH_WALK else baseWalk()
		end
	end
end

-- Set once the touch buttons exist; shows the crouch toggle's state.
local syncCrouchButton = function() end

--- True when there is room above the character to stand back up.
local function hasStandClearance(): boolean
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if not head then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Model }
	return workspace:Raycast(head.Position, Vector3.new(0, STAND_CLEARANCE, 0), params) == nil
end

--- Enter or leave crouch. Writes WalkSpeed under the same freeze rule as sprint.
local function setCrouchState(on: boolean)
	if on == isCrouching then
		return
	end
	if on and (isDowned() or isTurned()) then
		return
	end
	if not on and not hasStandClearance() then
		return
	end
	isCrouching = on
	syncCrouchButton()
	if on and isSprinting then
		setSprintState(false)
	end
	player:SetAttribute("Crouching", on)
	CrouchState:FireServer(on)

	local humanoid = getHumanoid()
	if humanoid and humanoid.WalkSpeed > 0 and not isSprinting then
		humanoid.WalkSpeed = if on then CROUCH_WALK else baseWalk()
	end
end

--------------------------------------------------------------------------------
-- Per-frame sprint / energy logic
--------------------------------------------------------------------------------

RunService.Heartbeat:Connect(function(dt: number)
	local humanoid = getHumanoid()
	local moving = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1
	-- Detect an external freeze: WalkSpeed pinned to 0 while we aren't sprinting
	local frozen = humanoid ~= nil and humanoid.WalkSpeed <= 0 and not isSprinting

	local wantSprint = sprintHeld
		and moving
		and energy > 0
		and humanoid ~= nil
		and not frozen
		and not isCrouching
		and not isDowned()

	-- Once depleted, require a small buffer before sprint can re-engage
	if not isSprinting and energy < MIN_ENERGY_TO_START then
		wantSprint = false
	end

	if wantSprint then
		if not isSprinting then
			setSprintState(true)
		end
		-- a slice of the evening pizza (Night/DirectorPizza) lasts the night
		local drain = if player:GetAttribute("AtePizza") == true
			then DRAIN_PER_SEC * NightConfig.Pizza.drainScale
			else DRAIN_PER_SEC
		energy = math.max(0, energy - drain * dt)
		timeSinceSprint = 0
		if energy <= 0 then
			setSprintState(false)
		end
	else
		if isSprinting then
			setSprintState(false)
		end
		timeSinceSprint += dt
		if timeSinceSprint >= REGEN_DELAY and energy < MAX_ENERGY then
			energy = math.min(MAX_ENERGY, energy + REGEN_PER_SEC * dt)
		end
	end

	updateBar()
end)

--------------------------------------------------------------------------------
-- Input: Shift held to sprint, C to crouch
--------------------------------------------------------------------------------

local function isSprintKey(input: InputObject): boolean
	return input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if isSprintKey(input) then
		sprintHeld = true
	elseif input.KeyCode == CROUCH_KEY then
		setCrouchState(not isCrouching)
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	-- Always clear on key-up (even if gameProcessed) so sprint never sticks
	if isSprintKey(input) then
		sprintHeld = false
	end
end)

-- Touch: a cluster of round buttons above the jump button, shown only while
-- the player is using touch (it follows them switching to a keyboard and
-- back). InventoryUI adds its USE button to the same cluster (column 0, row 1).
local touchGui = Instance.new("ScreenGui")
touchGui.Name = "SprintTouch"
touchGui.DisplayOrder = 20
touchGui.ResetOnSpawn = false
touchGui.IgnoreGuiInset = true
touchGui.Parent = playerGui

local TOUCH_SIZE = 64
local TOUCH_STEP = 72

--- A round button at (column, row) of the cluster; column 0 is the right edge,
--- row 0 sits just above the jump button.
local function touchButton(name: string, text: string, column: number, row: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AutoButtonColor = false
	b.AnchorPoint = Vector2.new(1, 1)
	b.Size = UDim2.fromOffset(TOUCH_SIZE, TOUCH_SIZE)
	b.Position = UDim2.new(1, -(UITheme.Margin + 12 + column * TOUCH_STEP), 1, -(170 + row * TOUCH_STEP))
	b.BorderSizePixel = 0
	b.BackgroundColor3 = UITheme.Color.Surface
	b.BackgroundTransparency = UITheme.Alpha.Surface
	b.TextColor3 = UITheme.Color.Text
	b.Text = text
	b.TextSize = 12
	b.FontFace = UITheme.Font.Bold
	b.Parent = touchGui
	UITheme.corner(b, TOUCH_SIZE / 2)
	UITheme.outline(b)
	return b
end

local function setLit(b: TextButton, on: boolean)
	b.BackgroundColor3 = if on then UITheme.Color.Text else UITheme.Color.Surface
	b.TextColor3 = if on then UITheme.Color.Surface else UITheme.Color.Text
end

--- Call `changed` with true while a finger holds the button.
local function holdButton(b: TextButton, changed: (boolean) -> ())
	b.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			setLit(b, true)
			changed(true)
		end
	end)
	b.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			setLit(b, false)
			changed(false)
		end
	end)
end

local sprintButton = touchButton("Sprint", "RUN", 0, 0)
holdButton(sprintButton, function(on: boolean)
	sprintHeld = on
end)

local crouchButton = touchButton("Crouch", "CROUCH", 1, 0)
crouchButton.TextSize = 11
crouchButton.Activated:Connect(function()
	setCrouchState(not isCrouching)
end)
syncCrouchButton = function()
	setLit(crouchButton, isCrouching)
end

-- Corner peek. The camera owns the lean itself; these only say which way.
local peekLeft, peekRight = false, false
local function publishPeek()
	player:SetAttribute("PeekInput", (if peekRight then 1 else 0) - (if peekLeft then 1 else 0))
end
holdButton(touchButton("PeekLeft", "< PEEK", 2, 1), function(on: boolean)
	peekLeft = on
	publishPeek()
end)
holdButton(touchButton("PeekRight", "PEEK >", 1, 1), function(on: boolean)
	peekRight = on
	publishPeek()
end)
publishPeek()

local function syncTouchButtons()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	touchGui.Enabled = touch
	if not touch then
		-- a finger that was down when the keyboard took over never lifts
		sprintHeld = false
		setLit(sprintButton, false)
		peekLeft, peekRight = false, false
		publishPeek()
	end
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(syncTouchButtons)
syncTouchButtons()

-- Going down or turning changes which speeds apply, and ends a crouch.
local function onConditionChanged()
	if isCrouching and (isDowned() or isTurned()) then
		isCrouching = false
		syncCrouchButton()
		player:SetAttribute("Crouching", false)
		CrouchState:FireServer(false)
	end
	if isSprinting then
		setSprintState(false)
	end
	local humanoid = getHumanoid()
	if humanoid and humanoid.WalkSpeed > 0 then
		humanoid.WalkSpeed = baseWalk()
	end
end
player:GetAttributeChangedSignal("Downed"):Connect(onConditionChanged)
player:GetAttributeChangedSignal("Turned"):Connect(onConditionChanged)

--------------------------------------------------------------------------------
-- Character lifecycle: reset base speed and sprint state on (re)spawn
--------------------------------------------------------------------------------

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.WalkSpeed = baseWalk()
	isSprinting = false
	player:SetAttribute("Sprinting", false)
	-- A fresh character always spawns standing.
	isCrouching = false
	syncCrouchButton()
	player:SetAttribute("Crouching", false)
end

if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end
player.CharacterAdded:Connect(onCharacterAdded)

--------------------------------------------------------------------------------
-- Energy drink used: refill stamina to full
--------------------------------------------------------------------------------

EnergyRefilled.OnClientEvent:Connect(function()
	energy = MAX_ENERGY
	updateBar()

	-- Quick green flash on the bar as feedback
	local prevColor = barFill.BackgroundColor3
	barFill.BackgroundColor3 = UITheme.Color.Good
	TweenService:Create(barFill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), {
		BackgroundColor3 = prevColor,
	}):Play()
end)

player:SetAttribute("Sprinting", false)
updateBar()
