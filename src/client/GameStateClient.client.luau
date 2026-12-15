--!strict
--------------------------------------------------------------------------------
-- GameStateClient.client.luau
-- Client-side state listener for "Not Gonna Make It"
--
-- Listens to server remotes (GameStateChanged, PhaseTimerSync, EndingTrigger,
-- CorruptionStarted), maintains a local copy of the current phase and time,
-- and dispatches BindableEvents so other client systems (Camera, Lighting,
-- Audio, HUD) can react independently.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

--------------------------------------------------------------------------------
-- Remote references
--------------------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent
local PhaseTimerSync = Remotes:WaitForChild("PhaseTimerSync") :: RemoteEvent
local EndingTrigger = Remotes:WaitForChild("EndingTrigger") :: RemoteEvent
local CorruptionStartedRemote = Remotes:WaitForChild("CorruptionStarted") :: RemoteEvent
local CutsceneTrigger = Remotes:WaitForChild("CutsceneTrigger") :: RemoteEvent

--------------------------------------------------------------------------------
-- Local BindableEvents, created under this script so other client modules
-- can :WaitForChild() and connect to them.
--------------------------------------------------------------------------------
local function createBindable(name: string): BindableEvent
	local be = Instance.new("BindableEvent")
	be.Name = name
	be.Parent = script
	return be
end

local PhaseChanged = createBindable("PhaseChanged")
local CorruptionStarted = createBindable("CorruptionStarted")
local TimeUpdated = createBindable("TimeUpdated")

-- Expose for other client modules
local GameStateClient = {}
GameStateClient.PhaseChanged = PhaseChanged
GameStateClient.CorruptionStarted = CorruptionStarted
GameStateClient.TimeUpdated = TimeUpdated

--------------------------------------------------------------------------------
-- Local state
--------------------------------------------------------------------------------
local currentPhase: number = 0 -- LOBBY
local timeRemaining: number = 0
local gameClockTime: number = 18 -- default 6 PM
local isTransitioning: boolean = false

GameStateClient.currentPhase = currentPhase
GameStateClient.timeRemaining = timeRemaining
GameStateClient.gameClockTime = gameClockTime

--------------------------------------------------------------------------------
-- Clock formatting, converts a float hour to "HH:MM AM/PM"
--------------------------------------------------------------------------------
local function formatGameClock(hour: number): string
	local h = math.floor(hour) % 24
	local m = math.floor((hour % 1) * 60)
	local period = "AM"
	local displayHour = h

	if h == 0 then
		displayHour = 12
		period = "AM"
	elseif h < 12 then
		displayHour = h
		period = "AM"
	elseif h == 12 then
		displayHour = 12
		period = "PM"
	else
		displayHour = h - 12
		period = "PM"
	end

	return string.format("%d:%02d %s", displayHour, m, period)
end

GameStateClient.formatGameClock = formatGameClock

--------------------------------------------------------------------------------
-- Phase change handler
--------------------------------------------------------------------------------
local function onPhaseChanged(newPhase: number)
	local previousPhase = currentPhase
	currentPhase = newPhase
	GameStateClient.currentPhase = newPhase

	print("[GameStateClient] Phase changed:", previousPhase, "→", newPhase)

	-- Dispatch to all listeners via BindableEvent
	PhaseChanged:Fire(newPhase, previousPhase)

	--------------------------------------------------------------------
	-- DAY1 → DAY2: Sleep transition
	-- The server fires CutsceneTrigger with cutsceneId="Day1Sleep"
	-- but we also handle the phase change here for redundancy.
	--------------------------------------------------------------------
	if previousPhase == GameConfig.Phase.DAY1 and newPhase == GameConfig.Phase.DAY2 and not isTransitioning then
		task.spawn(function()
			isTransitioning = true
			-- The fade is primarily driven by the CutsceneTrigger handler,
			-- but if it hasn't fired yet we do a quick fade here.
			task.wait(0.1) -- small buffer
			isTransitioning = false
		end)
	end

	-- (Per-phase Lighting is owned entirely by LightingController, which uses the
	-- tuned LightingProfiles. We don't set lighting here, a second source just
	-- fights it and washed the night out.)
end

--------------------------------------------------------------------------------
-- Remote event connections
--------------------------------------------------------------------------------

-- GameStateChanged: { phase: string, matchId: string }
GameStateChanged.OnClientEvent:Connect(function(data: { [string]: any })
	local newPhase = data.phase :: number
	if newPhase ~= nil and newPhase ~= currentPhase then
		onPhaseChanged(newPhase)
	end
end)

-- PhaseTimerSync: { currentPhase: string, timeRemaining: number, gameClockTime: number }
PhaseTimerSync.OnClientEvent:Connect(function(data: { [string]: any })
	local serverPhase = data.currentPhase :: number
	timeRemaining = data.timeRemaining :: number
	gameClockTime = data.gameClockTime :: number

	GameStateClient.timeRemaining = timeRemaining
	GameStateClient.gameClockTime = gameClockTime

	-- Dispatch TimeUpdated for HUD clock display
	TimeUpdated:Fire(gameClockTime, timeRemaining, serverPhase)

	-- Safety: if server says we're in a different phase, catch up
	if serverPhase and serverPhase ~= currentPhase then
		onPhaseChanged(serverPhase)
	end
end)

-- CorruptionStarted: no payload (or empty table)
CorruptionStartedRemote.OnClientEvent:Connect(function()
	print("[GameStateClient] Corruption has begun!")
	CorruptionStarted:Fire()
end)

-- CutsceneTrigger: { cutscene: string }. Cutscenes are CutsceneManager's.
CutsceneTrigger.OnClientEvent:Connect(function(data: { [string]: any })
	if typeof(data) == "table" then
		print("[GameStateClient] Cutscene triggered:", data.cutscene)
	end
end)

-- EndingTrigger: { ending = "won" | "true" | "lost", projectCompletion, human,
-- inDemo, madeIt, level, hours, commits, commitsNeeded }. The ending itself is
-- CutsceneManager's and the results screen is Meta's; this only relays it to
-- client modules that listen on the EndingTriggered bindable.
EndingTrigger.OnClientEvent:Connect(function(data: { [string]: any })
	if typeof(data) ~= "table" then
		return
	end
	print("[GameStateClient] Ending triggered:", data.ending)

	local endingEvent = script:FindFirstChild("EndingTriggered") :: BindableEvent?
	if not endingEvent then
		endingEvent = createBindable("EndingTriggered")
	end
	(endingEvent :: BindableEvent):Fire(data.ending, data.projectCompletion, data)
end)

--------------------------------------------------------------------------------
-- Public accessor API for other client modules
--------------------------------------------------------------------------------

function GameStateClient.getPhase(): number
	return currentPhase
end

function GameStateClient.getTimeRemaining(): number
	return timeRemaining
end

function GameStateClient.getGameClock(): number
	return gameClockTime
end

function GameStateClient.getFormattedClock(): string
	return formatGameClock(gameClockTime)
end

function GameStateClient.isNight(): boolean
	return currentPhase == GameConfig.Phase.NIGHT2
end

return GameStateClient
