--!strict
--[[
    FlashlightController.client.luau
    Phone flashlight system with battery drain and NGMI EMF interference.

    Every human starts the night with the flashlight. It is taken away when
    the night's modifier is "lights_out" (ReplicatedStorage.Night attribute
    Modifier, mirrored by the server as the player attribute HasFlashlight)
    and for a Turned player; a Downed player can't switch it on. The LIGHT
    touch button shows only while the preferred input is touch.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Rig = require(script.Parent:WaitForChild("Flashlight"):WaitForChild("Rig"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local FlashlightToggle = Remotes:WaitForChild("FlashlightToggle") :: RemoteEvent
local FlashlightRecharge = Remotes:WaitForChild("FlashlightRecharge") :: RemoteEvent
local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- ============================================================
-- CONFIGURATION
-- ============================================================
local CONFIG = {
	-- A point light from the camera (Flashlight/Rig). It lights everything
	-- around the player out to `range`, then fades over a fringe beyond it;
	-- without it only the rig's short glow is left, a few studs. A dull warm
	-- tint, like a phone LED through a scuffed cover, not a white torch.
	range = 13,
	brightness = 2.2,
	color = Color3.fromRGB(236, 204, 148),
	batteryMax = 100,
	-- A full charge lasts 80 seconds (100 / 1.25). There is NO passive
	-- recharge, the only way to top up is to consume a Battery item.
	drainRate = 100 / 80, -- per second when on: 80 s of light on a full charge
	lowBatteryThreshold = 20,
	reactivateThreshold = 10,
	emfInterferenceRange = 25,
	toggleKey = Enum.KeyCode.F,
}

-- ============================================================
-- STATE
-- ============================================================
local isNight2 = false
local flashlightOn = false
local battery = CONFIG.batteryMax
local batteryDead = false
local spotlight: PointLight? = nil
local blinkUntil = 0 -- os.clock() until which a battery blink holds the light dark
local emitterPart: Part? = nil
local updateConnection: RBXScriptConnection? = nil
local mobileButton: TextButton? = nil
local batteryFill: Frame? = nil
local batteryValue: TextLabel? = nil

-- Forward declaration: toggleFlashlight is defined below but referenced by the
-- UI button handlers created above it.
local toggleFlashlight: () -> ()

--- False on a lights_out night and for a Turned player.
local function hasFlashlight(): boolean
	if player:GetAttribute("HasFlashlight") == false or player:GetAttribute("Turned") == true then
		return false
	end
	local night = ReplicatedStorage:FindFirstChild("Night")
	return not (night and night:GetAttribute("Modifier") == "lights_out")
end

-- ============================================================
-- FLASHLIGHT RIG (Flashlight/Rig)
-- ============================================================
local function destroyRig()
	Rig.destroy()
	emitterPart, spotlight = nil, nil
end

local function createRig()
	local parts = Rig.create(CONFIG)
	emitterPart, spotlight = parts.emitter, parts.light
end

-- ============================================================
-- MOBILE UI
-- ============================================================
local function setMobileButtonState(state: "off" | "on" | "dead")
	if not mobileButton then
		return
	end
	if state == "on" then
		mobileButton.BackgroundColor3 = UITheme.Color.Text
		mobileButton.BackgroundTransparency = 0.1
		mobileButton.TextColor3 = UITheme.Color.Surface
	else
		mobileButton.BackgroundColor3 = UITheme.Color.Surface
		mobileButton.BackgroundTransparency = UITheme.Alpha.Surface
		mobileButton.TextColor3 = if state == "dead" then UITheme.Color.Danger else UITheme.Color.Text
	end
end

local function syncMobileButton()
	if mobileButton then
		mobileButton.Visible = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	end
end

local function createMobileUI()
	if mobileButton then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FlashlightUI"
	gui.DisplayOrder = 20
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui

	local btn = Instance.new("TextButton")
	btn.Name = "FlashlightToggle"
	btn.AutoButtonColor = false
	btn.AnchorPoint = Vector2.new(0, 1)
	btn.Size = UDim2.fromOffset(52, 52)
	btn.Position = UDim2.new(0, UITheme.Margin, 1, -(UITheme.Margin + 72))
	btn.BorderSizePixel = 0
	btn.Text = "LIGHT"
	btn.TextSize = 11
	btn.FontFace = UITheme.Font.Bold
	btn.Parent = gui
	UITheme.corner(btn, 26)
	UITheme.outline(btn)
	mobileButton = btn
	setMobileButtonState("off")
	syncMobileButton()

	btn.Activated:Connect(function()
		toggleFlashlight()
	end)
end

-- Battery meter for every platform, stacked above StaminaController's energy
-- meter in the bottom-left corner.
local function createBatteryUI()
	local gui = playerGui:FindFirstChild("FlashlightUI") :: ScreenGui?
	if not gui then
		gui = Instance.new("ScreenGui")
	end
	local flashGui = gui :: ScreenGui
	flashGui.Name = "FlashlightUI"
	flashGui.DisplayOrder = 20
	flashGui.ResetOnSpawn = false
	flashGui.IgnoreGuiInset = true
	flashGui.Enabled = true
	flashGui.Parent = playerGui

	if not batteryFill then
		local meter = UITheme.meter(flashGui, "Battery", 180)
		meter.root.Name = "BatteryMeter"
		meter.root.AnchorPoint = Vector2.new(0, 1)
		meter.root.Position = UDim2.new(0, UITheme.Margin, 1, -(UITheme.Margin + 34))
		batteryValue = meter.value
		batteryFill = meter.fill
	end
end

-- ============================================================
-- TOGGLE LOGIC
-- ============================================================
-- Fires AudioManager's switch click. Looked up per press so load order between
-- the two LocalScripts doesn't matter.
local function playClick(isOn: boolean)
	local audio = script.Parent:FindFirstChild("AudioManager")
	local event = audio and audio:FindFirstChild("PlayFlashlightClick")
	if event and event:IsA("BindableEvent") then
		event:Fire(isOn)
	end
end

function toggleFlashlight()
	if not isNight2 or not hasFlashlight() then
		return
	end

	if not flashlightOn then
		-- Turn on
		if player:GetAttribute("Downed") == true then
			return
		end
		if batteryDead and battery < CONFIG.reactivateThreshold then
			playClick(true) -- The switch still clicks; the dead cell just gives nothing
			return -- Must recharge first
		end
		playClick(true)
		batteryDead = false
		flashlightOn = true

		if not emitterPart or not emitterPart.Parent then
			createRig()
		end
		if spotlight then
			spotlight.Enabled = true
		end

		-- Update mobile button
		setMobileButtonState("on")
	else
		-- Turn off
		playClick(false)
		flashlightOn = false
		if spotlight then
			spotlight.Enabled = false
		end

		setMobileButtonState("off")
	end

	FlashlightToggle:FireServer(flashlightOn)
end

-- ============================================================
-- UPDATE LOOP
-- ============================================================
local flickerAccum = 0
-- the battery level the meter last showed; the meter only changes with it
local shownBattery: number? = nil

-- Live mirror of GetTagged("NGMI"), so the per-frame EMF check does not
-- allocate a fresh array every frame.
local ngmiSet: { [Instance]: true } = {}
for _, ngmi in CollectionService:GetTagged("NGMI") do
	ngmiSet[ngmi] = true
end
CollectionService:GetInstanceAddedSignal("NGMI"):Connect(function(ngmi)
	ngmiSet[ngmi] = true
end)
CollectionService:GetInstanceRemovedSignal("NGMI"):Connect(function(ngmi)
	ngmiSet[ngmi] = nil
end)

local function startUpdateLoop()
	updateConnection = RunService.Heartbeat:Connect(function(dt: number)
		if not isNight2 then
			return
		end

		-- Battery management
		if flashlightOn then
			battery = math.max(0, battery - CONFIG.drainRate * dt)
			if battery <= 0 then
				batteryDead = true
				flashlightOn = false
				if spotlight then
					spotlight.Enabled = false
				end
				setMobileButtonState("dead")
				FlashlightToggle:FireServer(false)
			end
		end
		-- No passive recharge: the battery only refills when a Battery item
		-- is consumed (see FlashlightRecharge below).

		-- Update battery UI
		if batteryFill and battery ~= shownBattery then
			shownBattery = battery
			local pct = battery / CONFIG.batteryMax
			batteryFill.Size = UDim2.new(pct, 0, 1, 0)
			local color = if pct > 0.5
				then UITheme.Color.Text
				elseif pct > 0.2 then UITheme.Color.Warn
				else UITheme.Color.Danger
			batteryFill.BackgroundColor3 = color
			if batteryValue then
				batteryValue.Text = string.format("%d%%", math.floor(pct * 100 + 0.5))
				batteryValue.TextColor3 = if pct > 0.5 then UITheme.Color.Dim else color
			end
		end

		-- Flashlight effects
		if flashlightOn and spotlight and spotlight.Parent then
			local pct = battery / CONFIG.batteryMax
			local now = os.clock()

			-- Output sags as the cell drains: full down to 40%, then easing to
			-- 55% at empty, so a dying phone FEELS dimmer before it flickers.
			local baseBrightness = CONFIG.brightness * (if pct > 0.4 then 1 else 0.55 + 0.45 * (pct / 0.4))

			-- Brownout below 35%: a slow Perlin waver, plus random hard blinks
			-- (sometimes a double blink) that get far more frequent once the
			-- battery is under the low threshold.
			if pct < 0.35 then
				local depth = 1 - pct / 0.35
				baseBrightness *= 1 - 0.18 * depth * (0.5 + 0.5 * math.noise(now * 2.5, 7.3))

				local blinksPerSecond = if battery < CONFIG.lowBatteryThreshold then 1.6 else 0.15
				if now >= blinkUntil and math.random() < blinksPerSecond * dt then
					blinkUntil = now + 0.04 + math.random() * 0.1
					if math.random() < 0.35 then
						-- Double blink: back on briefly, then off again.
						local second = blinkUntil + 0.06
						task.delay(second - now, function()
							blinkUntil = math.max(blinkUntil, os.clock() + 0.05 + math.random() * 0.08)
						end)
					end
				end
				if now < blinkUntil then
					baseBrightness *= 0.08
				end
			end
			spotlight.Brightness = baseBrightness

			-- NGMI EMF interference
			local character = player.Character
			if character then
				local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if rootPart then
					local nearestDist = math.huge
					for ngmi in ngmiSet do
						if ngmi:IsA("Model") then
							local ngmiRoot = ngmi:FindFirstChild("HumanoidRootPart") or ngmi.PrimaryPart
							if ngmiRoot and ngmiRoot:IsA("BasePart") then
								local dist = (ngmiRoot.Position - rootPart.Position).Magnitude
								if dist < nearestDist then
									nearestDist = dist
								end
							end
						end
					end

					if nearestDist < CONFIG.emfInterferenceRange then
						local interference = 1 - (nearestDist / CONFIG.emfInterferenceRange)
						flickerAccum += dt * (1 + interference * 5)
						if flickerAccum > 0.05 then
							flickerAccum = 0
							if math.random() < interference * 0.6 then
								local sickly = Color3.fromRGB(
									255,
									math.floor(245 - interference * 100),
									math.floor(225 - interference * 150)
								)
								spotlight.Brightness = math.random() * baseBrightness * 0.3
								spotlight.Color = sickly
							else
								spotlight.Brightness = baseBrightness
								spotlight.Color = CONFIG.color
							end
						end
					else
						if battery >= CONFIG.lowBatteryThreshold then
							spotlight.Brightness = baseBrightness
							spotlight.Color = CONFIG.color
						end
					end
				end
			end
		end
	end)
end

-- ============================================================
-- INPUT
-- ============================================================
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == CONFIG.toggleKey then
		toggleFlashlight()
	end
end)

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(syncMobileButton)

-- ============================================================
-- LOADOUT (lights_out nights and Turned players have no flashlight)
-- ============================================================
local function syncLoadout()
	local has = hasFlashlight()
	local flashGui = playerGui:FindFirstChild("FlashlightUI")
	if flashGui and flashGui:IsA("ScreenGui") then
		flashGui.Enabled = isNight2 and has
	end
	if not has and flashlightOn then
		flashlightOn = false
		if spotlight then
			spotlight.Enabled = false
		end
		setMobileButtonState("off")
		FlashlightToggle:FireServer(false)
	end
end
player:GetAttributeChangedSignal("HasFlashlight"):Connect(syncLoadout)
player:GetAttributeChangedSignal("Turned"):Connect(syncLoadout)
local function watchNight(child: Instance)
	if child.Name == "Night" then
		child:GetAttributeChangedSignal("Modifier"):Connect(syncLoadout)
		syncLoadout()
	end
end
ReplicatedStorage.ChildAdded:Connect(watchNight)
for _, child in ReplicatedStorage:GetChildren() do
	watchNight(child)
end

-- ============================================================
-- BATTERY RECHARGE (consuming a Battery item)
-- ============================================================
FlashlightRecharge.OnClientEvent:Connect(function()
	battery = CONFIG.batteryMax
	batteryDead = false
	-- Pop the spotlight back to full brightness if it's currently on.
	if flashlightOn and spotlight then
		spotlight.Brightness = CONFIG.brightness
		spotlight.Color = CONFIG.color
	end
	if not flashlightOn then
		setMobileButtonState("off")
	end
end)

-- ============================================================
-- PHASE LISTENER
-- ============================================================
-- The phase arrives from the remote and from ReplicatedStorage.CurrentPhase
-- (which covers a late joiner). Entering or leaving the night runs once.
local function onPhase(phase: unknown)
	if typeof(phase) ~= "number" or (phase == 3) == isNight2 then
		return
	end
	if phase == 3 then -- NIGHT2
		isNight2 = true
		battery = CONFIG.batteryMax
		batteryDead = false
		createRig()
		createMobileUI()
		createBatteryUI()
		syncLoadout()
		if not updateConnection then
			startUpdateLoop()
		end
	else
		isNight2 = false
		if flashlightOn then
			FlashlightToggle:FireServer(false)
		end
		flashlightOn = false
		destroyRig()
		local flashGui = playerGui:FindFirstChild("FlashlightUI")
		if flashGui and flashGui:IsA("ScreenGui") then
			flashGui.Enabled = false
		end
		if updateConnection then
			updateConnection:Disconnect()
			updateConnection = nil
		end
	end
end
GameStateChanged.OnClientEvent:Connect(function(data: { phase: number })
	if typeof(data) == "table" then
		onPhase(data.phase)
	end
end)
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(onPhase)
		onPhase(phaseValue.Value)
	end
end)

-- The rig follows the camera (not the character), so it survives respawns. Just
-- rebuild it if it somehow went missing, and restore the on-state.
player.CharacterAdded:Connect(function()
	if not isNight2 then
		return
	end
	if not emitterPart or not emitterPart.Parent then
		createRig()
	end
	if flashlightOn and spotlight then
		spotlight.Enabled = true
	end
end)

print("[FlashlightController] Initialized - press F to toggle (Night 2 only)")
