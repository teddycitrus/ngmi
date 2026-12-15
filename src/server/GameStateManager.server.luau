--!strict
--------------------------------------------------------------------------------
-- GameStateManager.server.luau
-- Central server-side game controller for "Not Gonna Make It".
--
-- A match is one night: LOBBY, then NIGHT2 (the All-Nighter, 11:58 PM to
-- 6:00 AM, run by Night/Director), then DAY3 (results). DAY1 and DAY2 stay in
-- the state machine for the admin panel only; no match passes through them.
--
-- This script owns the phase and the match roster. Everything inside the
-- night (clock, hours, storm, outcome) belongs to Night/Director, which
-- calls back here when the outcome is decided.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local ServerRole = require(script.Parent:WaitForChild("ServerRole"))
local BadgeManager = require(script.Parent:WaitForChild("BadgeManager"))
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))

local Night = script.Parent:WaitForChild("Night")
local Director = require(Night:WaitForChild("Director"))
local Desks = require(Night:WaitForChild("DirectorDesks"))
local Bootstrap = require(Night:WaitForChild("DirectorBootstrap"))

local Phase = GameConfig.Phase

--------------------------------------------------------------------------------
-- Remote references (created by Rojo from default.project.json)
--------------------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent
local PhaseTimerSync = Remotes:WaitForChild("PhaseTimerSync") :: RemoteEvent
local CorruptionStarted = Remotes:WaitForChild("CorruptionStarted") :: RemoteEvent
local CutsceneTrigger = Remotes:WaitForChild("CutsceneTrigger") :: RemoteEvent
local EndingTrigger = Remotes:WaitForChild("EndingTrigger") :: RemoteEvent
local AdminCommand = Remotes:WaitForChild("AdminCommand") :: RemoteEvent

--------------------------------------------------------------------------------
-- Server-internal phase bus
-- The other server subsystems each learn the phase a different way, so the
-- phase is published through all of them:
--   ServerStorage.ServerComm.PhaseChanged  (BindableEvent, number)
--   ReplicatedStorage.CurrentPhase         (IntValue, also read by clients)
--   GameStateChanged:FireClient            (RemoteEvent)
--------------------------------------------------------------------------------
local serverComm = ServerComm.folder()
local PhaseChangedBus = ServerComm.bus("PhaseChanged")
local CorruptionBus = ServerComm.bus("CorruptionTriggered")
local StartMatchBus = ServerComm.bus("StartMatch")
local AdvanceBus = ServerComm.bus("RequestAdvance")
-- PowerManager's flicker bus. The storm (Night/DirectorStorm) fires it now;
-- created here so a listener that waits for it at load still finds it.
ServerComm.bus("SabotageTriggered")

local CurrentPhaseValue: IntValue
do
	local existing = ReplicatedStorage:FindFirstChild("CurrentPhase")
	if existing and existing:IsA("IntValue") then
		CurrentPhaseValue = existing
	else
		local iv = Instance.new("IntValue")
		iv.Name = "CurrentPhase"
		iv.Value = Phase.LOBBY
		iv.Parent = ReplicatedStorage
		CurrentPhaseValue = iv
	end
end

--- Publish a phase change to every server subsystem. Leaving the night halts
--- the Director; the lobby also puts the Night folder back to its defaults.
local function publishPhase(phase: number)
	if phase ~= Phase.NIGHT2 then
		Director.stop()
	end
	if phase == Phase.LOBBY then
		Director.reset()
	end
	CurrentPhaseValue.Value = phase
	PhaseChangedBus:Fire(phase)
end

--------------------------------------------------------------------------------
-- Match state
--------------------------------------------------------------------------------
export type MatchState = {
	matchId: string,
	players: { Player },
	currentPhase: number,
	phaseStartTime: number, -- os.clock() when the phase began
	phaseTimer: number, -- seconds remaining in the phase
	gameTime: number, -- in-game clock hour (0 to 24)
	corruptionTriggered: boolean,
	ended: boolean,
}

local activeMatch: MatchState? = nil
local matchCounter = 0

local GameStateManager = {}

local function generateMatchId(): string
	matchCounter += 1
	return "match_" .. tostring(matchCounter) .. "_" .. tostring(math.floor(os.clock()))
end

--- In-game clock hour for the admin-only day phases (linear over the phase).
local function computeGameClock(phase: number, elapsed: number): number
	local clockInfo = GameConfig.PhaseTimeRanges[phase]
	if not clockInfo then
		return 12
	end
	local duration = GameConfig.PhaseDuration[phase]
	if not duration or duration <= 0 then
		return clockInfo.Start
	end
	local t = math.clamp(elapsed / duration, 0, 1)
	local endH = if clockInfo.End < clockInfo.Start then clockInfo.End + 24 else clockInfo.End
	return (clockInfo.Start + (endH - clockInfo.Start) * t) % 24
end

local function fireToAll(remote: RemoteEvent, match: MatchState, ...: any)
	for _, player in match.players do
		remote:FireClient(player, ...)
	end
end

--------------------------------------------------------------------------------
-- Endings (DAY3)
-- The Director decided the outcome; each player is told it, plus how they
-- personally came out of the night.
--------------------------------------------------------------------------------
local function fireEndings(match: MatchState)
	match.ended = true
	local results = Director.lastResults()
	local outcome = if results then results.outcome else "lost"
	local needed = if results then math.max(results.commitsNeeded, 1) else 1
	local completion = if results then math.clamp(results.commits / needed * 100, 0, 100) else 0
	local won = outcome == "won" or outcome == "true"

	for _, player in match.players do
		if not player.Parent then
			continue
		end
		local entry = results and results.players[player]
		local human = if entry then entry.human else player:GetAttribute("Turned") ~= true
		local inDemo = if entry then entry.inDemo else false
		local madeIt = won and human and inDemo
		if madeIt then
			BadgeManager.award(player, GameConfig.BADGES.trueEnding)
		elseif not human then
			BadgeManager.award(player, GameConfig.BADGES.becameNGMI)
		end
		print("[GameState] Ending for", player.Name, "is", outcome, "made it:", madeIt)
		EndingTrigger:FireClient(player, {
			ending = outcome, -- "won", "true" or "lost"
			projectCompletion = completion,
			human = human,
			inDemo = inDemo,
			madeIt = madeIt,
			level = if results then results.level else 1,
			hours = if results then results.hours else 0,
			commits = if results then results.commits else 0,
			commitsNeeded = needed,
		})
	end
end

--------------------------------------------------------------------------------
-- Phase transitions
--------------------------------------------------------------------------------
local function transitionTo(match: MatchState, newPhase: number)
	print("[GameState] Phase", match.currentPhase, "to", newPhase)
	match.currentPhase = newPhase
	match.phaseStartTime = os.clock()
	match.phaseTimer = GameConfig.PhaseDuration[newPhase] or 0
	if newPhase == Phase.DAY2 then
		match.corruptionTriggered = false
	end

	fireToAll(GameStateChanged, match, { phase = newPhase, matchId = match.matchId })
	publishPhase(newPhase)

	if newPhase == Phase.DAY3 then
		fireEndings(match)
	end
end

--- Start the night: the Night folder is fresh before any system hears
--- NIGHT2, every player stands at their desk, then the clock runs.
local function beginNight(match: MatchState)
	match.ended = false
	Director.prepare(match.players)
	-- Runs inline when the desks already exist (the usual case), so players
	-- are at their desks before the phase goes out.
	task.spawn(function()
		Desks.assign(match.players)
		if activeMatch == match and not match.ended then
			Desks.place(match.players)
		end
	end)
	transitionTo(match, Phase.NIGHT2)
	Director.start(function(_results: Director.Results)
		if activeMatch == match and match.currentPhase == Phase.NIGHT2 then
			transitionTo(match, Phase.DAY3)
		end
	end)
end

--- Admin-only DAY1 to DAY2: roll the sleep cutscene, hold DAY1 until the
--- client has the player asleep (CutsceneManager.playSleepCutscene), then DAY2.
local function beginDay2WithCutscene(match: MatchState)
	task.spawn(function()
		fireToAll(CutsceneTrigger, match, { cutscene = "sleep" })
		task.wait(9)
		if activeMatch == match and not match.ended then
			transitionTo(match, Phase.DAY2)
		end
	end)
end

--------------------------------------------------------------------------------
-- Main loop
--------------------------------------------------------------------------------
local lastSyncTime = 0
local SYNC_INTERVAL = 1

RunService.Heartbeat:Connect(function(dt: number)
	local match = activeMatch
	if not match or match.ended or match.currentPhase == Phase.LOBBY then
		return
	end
	local phase = match.currentPhase
	local elapsed = os.clock() - match.phaseStartTime

	if phase == Phase.NIGHT2 then
		-- The Director keeps the night's clock and ends the night itself.
		match.gameTime = Director.clock()
		match.phaseTimer = Director.timeRemaining()
	else
		match.phaseTimer = math.max(0, (GameConfig.PhaseDuration[phase] or 0) - elapsed)
		match.gameTime = computeGameClock(phase, elapsed)
	end

	-- Admin-only DAY2: corruption at the halfway point.
	if phase == Phase.DAY2 and not match.corruptionTriggered and elapsed >= GameConfig.DAY2_CORRUPTION_START then
		match.corruptionTriggered = true
		fireToAll(CorruptionStarted, match)
		CorruptionBus:Fire()
	end

	lastSyncTime += dt
	if lastSyncTime >= SYNC_INTERVAL then
		lastSyncTime -= SYNC_INTERVAL
		fireToAll(PhaseTimerSync, match, {
			currentPhase = phase,
			timeRemaining = math.max(0, math.floor(match.phaseTimer)),
			gameClockTime = match.gameTime,
		})
	end
end)

--------------------------------------------------------------------------------
-- Match lifecycle
--------------------------------------------------------------------------------
local function createMatch(players: { Player }): MatchState?
	-- Never run two matches at once on a single server.
	if activeMatch or #players == 0 then
		return nil
	end
	local match: MatchState = {
		matchId = generateMatchId(),
		players = players,
		currentPhase = Phase.LOBBY,
		phaseStartTime = os.clock(),
		phaseTimer = 0,
		gameTime = 18,
		corruptionTriggered = false,
		ended = false,
	}
	activeMatch = match
	print("[GameState] Match", match.matchId, "created with", #players, "player(s)")
	return match
end

--- Start a new match with the given players: straight into the night.
function GameStateManager.startMatch(players: { Player })
	local match = createMatch(players)
	if match then
		beginNight(match)
	end
end

function GameStateManager.endMatch()
	if activeMatch then
		print("[GameState] Match", activeMatch.matchId, "ended")
		activeMatch.ended = true
		activeMatch = nil
	end
end

Players.PlayerRemoving:Connect(function(player: Player)
	local match = activeMatch
	if not match then
		return
	end
	local idx = table.find(match.players, player)
	if idx then
		table.remove(match.players, idx)
	end
	if #match.players == 0 then
		-- Nobody left in it: the world goes back to the lobby for whoever
		-- is still on this server.
		GameStateManager.endMatch()
		publishPhase(Phase.LOBBY)
	end
end)

-- Reserved match server: the party is teleported in and the night starts once
-- everyone has loaded. A late party member joins it in progress.
if ServerRole.isMatchServer then
	Bootstrap.run({
		hasMatch = function(): boolean
			return activeMatch ~= nil
		end,
		start = GameStateManager.startMatch,
		join = function(player: Player)
			local match = activeMatch
			if not match or match.ended or table.find(match.players, player) then
				return
			end
			table.insert(match.players, player)
			print("[GameState]", player.Name, "joined match", match.matchId, "in progress")
			GameStateChanged:FireClient(player, { phase = match.currentPhase, matchId = match.matchId })
			task.spawn(function()
				Desks.assign(match.players)
				if activeMatch == match and match.currentPhase == Phase.NIGHT2 and player.Parent then
					Desks.place({ player })
				end
			end)
		end,
		resync = function(player: Player)
			local match = activeMatch
			if match and not match.ended and table.find(match.players, player) then
				GameStateChanged:FireClient(player, { phase = match.currentPhase, matchId = match.matchId })
			end
		end,
	})
end

-- Match start requests from LobbyManager: the players that filled the queue.
StartMatchBus.Event:Connect(function(players: { Player })
	if typeof(players) == "table" then
		GameStateManager.startMatch(players)
	end
end)

-- Objective-driven advancement of the admin-only day phases
-- (ProgressionManager): DAY1, sleep cutscene, DAY2, then the night.
AdvanceBus.Event:Connect(function()
	local match = activeMatch
	if not match or match.ended then
		return
	end
	if match.currentPhase == Phase.DAY1 then
		beginDay2WithCutscene(match)
	elseif match.currentPhase == Phase.DAY2 then
		beginNight(match)
	end
end)

--------------------------------------------------------------------------------
-- Return to Lobby (LobbyReturn validated the sender: in DAY3, or dead). On a
-- same-server match every player shares one phase and one world, so a single
-- player can't leave on their own: the request ends the match for everyone
-- once it is over (DAY3) or once nobody else in it is left alive.
--------------------------------------------------------------------------------
--- End the match for everyone in it and put them back in the lobby.
local function returnToLobby(match: MatchState)
	local roster = table.clone(match.players)
	GameStateManager.endMatch()
	-- Every subsystem resets on LOBBY, and CurrentPhase replicates 0.
	publishPhase(Phase.LOBBY)
	for _, p in roster do
		if p.Parent then
			GameStateChanged:FireClient(p, { phase = Phase.LOBBY })
			-- Same SpawnLocations a player joins on (Venue/Builder), lobby UI on top.
			p:LoadCharacter()
		end
	end
end

local function anyoneElseAlive(match: MatchState, except: Player): boolean
	-- At night a downed human's health is pinned at 1, so the Survival
	-- attributes decide, not health alone.
	for _, p in match.players do
		local humanoid = p ~= except and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
		local out = p:GetAttribute("Downed") == true or p:GetAttribute("Turned") == true
		if humanoid and humanoid.Health > 0 and not out then
			return true
		end
	end
	return false
end

ServerComm.bus("RequestLobby").Event:Connect(function(player: Player)
	local match = activeMatch
	if not (match and typeof(player) == "Instance" and table.find(match.players, player)) then
		return
	end
	if match.currentPhase ~= Phase.DAY3 and anyoneElseAlive(match, player) then
		return
	end
	print("[GameState]", player.Name, "ended match", match.matchId, "back to the lobby")
	returnToLobby(match)
end)

--------------------------------------------------------------------------------
-- Admin / testing commands (gated by DebugConfig.isAdmin)
--   { cmd = "setPhase", phase }       jump to a phase
--   { cmd = "skipHour" }              night clock to the next hour
--   { cmd = "setNightLevel", level }  night ladder level 1 to 6
--------------------------------------------------------------------------------
local function isValidPhase(phase: any): boolean
	return type(phase) == "number" and table.find(GameConfig.PHASE_ORDER, phase) ~= nil
end

--- Force the match to a phase. Spins up a match with everyone present if none
--- is running (testing solo in Studio), and clears `ended` so skipping keeps
--- working after DAY3.
local function adminSetPhase(targetPhase: number)
	local match = activeMatch
	if not match then
		if targetPhase == Phase.LOBBY then
			return
		end
		if targetPhase == Phase.NIGHT2 then
			GameStateManager.startMatch(Players:GetPlayers())
			return
		end
		match = createMatch(Players:GetPlayers())
		if not match then
			return
		end
		if targetPhase == Phase.DAY2 then
			-- DAY2 systems expect DAY1 to have run, but not its opening ceremony.
			serverComm:SetAttribute("SkipOpening", true)
			transitionTo(match, Phase.DAY1)
		end
	end

	match.ended = false
	if match.currentPhase == targetPhase then
		return
	end
	if targetPhase == Phase.LOBBY then
		returnToLobby(match)
	elseif targetPhase == Phase.NIGHT2 then
		beginNight(match)
	elseif targetPhase == Phase.DAY2 then
		beginDay2WithCutscene(match)
	elseif targetPhase == Phase.DAY3 and Director.isRunning() then
		Director.finishNow() -- decides the outcome as if the clock ran out
	else
		transitionTo(match, targetPhase)
	end
end

AdminCommand.OnServerEvent:Connect(function(player: Player, payload: any)
	if not DebugConfig.isAdmin(player) then
		warn("[GameState] Rejected admin command from non-admin", player.Name)
		return
	end
	if typeof(payload) ~= "table" then
		return
	end
	if payload.cmd == "setPhase" and isValidPhase(payload.phase) then
		print("[GameState] Admin", player.Name, "setPhase", payload.phase)
		adminSetPhase(payload.phase)
	elseif payload.cmd == "skipHour" then
		print("[GameState] Admin", player.Name, "skipHour")
		Director.skipHour()
	elseif payload.cmd == "setNightLevel" and type(payload.level) == "number" then
		print("[GameState] Admin", player.Name, "setNightLevel", payload.level)
		Director.setLevel(payload.level)
	end
end)

return GameStateManager
