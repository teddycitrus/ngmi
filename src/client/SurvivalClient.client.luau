--!strict
--------------------------------------------------------------------------------
-- SurvivalClient.client.luau
-- Client half of the night's downed, revive and turned rules. The server
-- (SurvivalManager) owns the state and publishes it as player attributes:
-- Downed, BleedOutAt, Turned, UndoLeft. This script reacts to them:
--
--   * keeps the local Humanoid alive during NIGHT2 (the Dead state is off on
--     both sides, so 0 HP downs instead of killing)
--   * holds WalkSpeed at the crawl speed while downed and at the turned walk
--     and sprint speeds once turned (StaminaController keeps driving sprint)
--   * downed screen, Nimbus whispers, sounds (Survival/DownedScreen)
--   * solo undo: Z, or the UNDO touch button, while downed with UndoLeft > 0
--   * hides revive prompts from players who cannot revive
--   * starts pings (Survival/Pings) and the turned kit (Survival/Turned)
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Net = require(Shared:WaitForChild("Net"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local SurvivalFolder = script.Parent:WaitForChild("Survival")
local DownedScreen = require(SurvivalFolder:WaitForChild("DownedScreen"))
local Pings = require(SurvivalFolder:WaitForChild("Pings"))
local Turned = require(SurvivalFolder:WaitForChild("Turned"))

local player = Players.LocalPlayer

local CFG = NightConfig.Survival
local BASE_WALK: number = GameConfig.Player.walkSpeed
local SPRINT_WALK: number = GameConfig.Player.sprintSpeed
local UNDO_KEY = Enum.KeyCode.Z
local REVIVE_TAG = "RevivePrompt"

-- Nimbus, whispered to a downed player (docs/revamp-spec.md, section 7).
local LINE_DOWNED = "You're not going to make it. Let me finish that for you."
local LINE_OFFER = "Accept the terms?"
local LINE_TURNED = "Terms accepted."

local phaseValue: IntValue? = nil
local wasDowned = false
local wasTurned = false
local whisperToken = 0
local speedConn: RBXScriptConnection? = nil

local function isDowned(): boolean
	return player:GetAttribute("Downed") == true
end

local function isTurned(): boolean
	return player:GetAttribute("Turned") == true
end

local function nightActive(): boolean
	return phaseValue ~= nil and phaseValue.Value == GameConfig.Phase.NIGHT2
end

local function humanoidOf(): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

--------------------------------------------------------------------------------
-- Humanoid rules
--------------------------------------------------------------------------------

--- The speed this body should have right now, or nil to leave it alone.
local function speedFor(humanoid: Humanoid): number?
	local current = humanoid.WalkSpeed
	if current <= 0 then
		return nil -- frozen by a cutscene, a terminal or a conversation
	end
	if isDowned() then
		return CFG.downedCrawlSpeed
	end
	if isTurned() then
		if player:GetAttribute("Crouching") == true then
			return nil
		end
		return if player:GetAttribute("Sprinting") == true then CFG.turnedSprintSpeed else CFG.turnedWalkSpeed
	end
	return nil
end

local function enforceSpeed()
	local humanoid = humanoidOf()
	if not humanoid then
		return
	end
	local want = speedFor(humanoid)
	if want and math.abs(humanoid.WalkSpeed - want) > 0.01 then
		humanoid.WalkSpeed = want
	end
end

local function applyHumanoidRules()
	local humanoid = humanoidOf()
	if not humanoid then
		return
	end
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, not nightActive())
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, not isDowned())
	enforceSpeed()
end

local function onCharacter(character: Model)
	local found = character:WaitForChild("Humanoid", 10)
	if not (found and found:IsA("Humanoid")) then
		return
	end
	if speedConn then
		speedConn:Disconnect()
	end
	speedConn = found:GetPropertyChangedSignal("WalkSpeed"):Connect(enforceSpeed)
	applyHumanoidRules()
end

--- Back on their feet: put the walk speed back to what StaminaController
--- believes it is (it only writes on its own sprint transitions).
local function restoreHumanSpeed()
	local humanoid = humanoidOf()
	if not humanoid or humanoid.WalkSpeed <= 0 or isTurned() then
		return
	end
	if player:GetAttribute("Crouching") == true then
		return
	end
	humanoid.WalkSpeed = if player:GetAttribute("Sprinting") == true then SPRINT_WALK else BASE_WALK
end

--------------------------------------------------------------------------------
-- Revive prompts: only a standing human may use one, and never their own
--------------------------------------------------------------------------------

local function syncPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		local own = prompt:GetAttribute("OwnerUserId") == player.UserId
		prompt.Enabled = not own and not isDowned() and not isTurned()
	end
end

local function syncPrompts()
	for _, prompt in CollectionService:GetTagged(REVIVE_TAG) do
		syncPrompt(prompt)
	end
end

--------------------------------------------------------------------------------
-- Downed and turned
--------------------------------------------------------------------------------

local function whisper(caption: string)
	DownedScreen.whisper(caption)
	AudioPlayer.voice(caption, "nimbus", { volume = 0.9 })
end

local function onDownedChanged(silent: boolean?)
	local downed = isDowned()
	if downed == wasDowned then
		return
	end
	wasDowned = downed
	whisperToken += 1
	local token = whisperToken
	DownedScreen.setDowned(downed)
	applyHumanoidRules()
	syncPrompts()

	if downed then
		if not silent then
			if not AudioPlayer.play("sfx_downed") then
				AudioPlayer.play("sfx_body_fall")
			end
		end
		task.delay(1.2, function()
			if token == whisperToken and isDowned() then
				whisper(LINE_DOWNED)
			end
		end)
		task.delay(CFG.bleedOutSeconds * 0.55, function()
			if token == whisperToken and isDowned() then
				whisper(LINE_OFFER)
			end
		end)
	elseif not isTurned() then
		restoreHumanSpeed()
		if not silent then
			AudioPlayer.play("sfx_revive_done")
		end
	end
end

local function onTurnedChanged(silent: boolean?)
	local turned = isTurned()
	if turned == wasTurned then
		return
	end
	wasTurned = turned
	applyHumanoidRules()
	syncPrompts()
	if turned and not silent then
		whisper(LINE_TURNED)
		-- The downed screen may still be up for a frame; show the notice after.
		task.delay(0.3, function()
			if isTurned() then
				local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
				DownedScreen.notice("YOU TURNED", if touch then "" else "Click to swipe", 5)
			end
		end)
	elseif not turned then
		restoreHumanSpeed()
	end
end

local function requestUndo()
	local left = player:GetAttribute("UndoLeft")
	if isDowned() and type(left) == "number" and left > 0 then
		Net.remote("SoloUndo"):FireServer()
	end
end

--------------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------------

DownedScreen.onUndo = requestUndo

-- A downed or turned player can use no prompt (terminals, panels, items,
-- hiding), so hide them all instead of showing ones the server refuses.
-- Other scripts toggle the service too (the terminal UI restores it when its
-- session closes), so hold it off while the state lasts.
local ProximityPromptService = game:GetService("ProximityPromptService")
local promptsHeld = false
local function holdPrompts()
	local want = isDowned() or isTurned()
	if want then
		promptsHeld = true
		ProximityPromptService.Enabled = false
	elseif promptsHeld then
		promptsHeld = false
		ProximityPromptService.Enabled = true
	end
end
ProximityPromptService:GetPropertyChangedSignal("Enabled"):Connect(function()
	if promptsHeld and ProximityPromptService.Enabled then
		ProximityPromptService.Enabled = false
	end
end)
player:GetAttributeChangedSignal("Downed"):Connect(holdPrompts)
player:GetAttributeChangedSignal("Turned"):Connect(holdPrompts)

player:GetAttributeChangedSignal("Downed"):Connect(function()
	onDownedChanged(false)
end)
player:GetAttributeChangedSignal("Turned"):Connect(function()
	onTurnedChanged(false)
end)
player:GetAttributeChangedSignal("Sprinting"):Connect(enforceSpeed)
player:GetAttributeChangedSignal("Crouching"):Connect(enforceSpeed)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if not gameProcessed and input.KeyCode == UNDO_KEY then
		requestUndo()
	end
end)

CollectionService:GetInstanceAddedSignal(REVIVE_TAG):Connect(syncPrompt)
syncPrompts()

if player.Character then
	task.spawn(onCharacter, player.Character)
end
player.CharacterAdded:Connect(onCharacter)

task.spawn(function()
	local value = ReplicatedStorage:WaitForChild("CurrentPhase", 60)
	if value and value:IsA("IntValue") then
		phaseValue = value
		value.Changed:Connect(applyHumanoidRules)
		applyHumanoidRules()
	end
end)

-- Net.remote waits for the server to create the remote.
task.spawn(function()
	Net.remote("ReviveState").OnClientEvent:Connect(function(data: unknown)
		if type(data) == "table" then
			local reviver = (data :: any).reviver
			DownedScreen.setReviver(if type(reviver) == "string" then reviver else nil)
		end
	end)
end)

Pings.start()
Turned.start()

-- A late join or a script restart can find the state already set.
onDownedChanged(true)
onTurnedChanged(true)

print("[SurvivalClient] Ready")
