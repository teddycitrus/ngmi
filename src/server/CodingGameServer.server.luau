--!strict
--------------------------------------------------------------------------------
-- CodingGameServer.server.luau
-- The team's shared project percentage (0 to 100), published as the player
-- attributes ProjectCompletion / FinalProjectCompletion and on the
-- CodingProgress remote for the HUD.
--
-- In a match (one night) the project is the commits shipped at terminals:
-- TerminalManager owns that, and this script only mirrors
-- ReplicatedStorage.Night Commits / CommitsNeeded into the percentage so older
-- readers keep working.
--
-- Day 2 desk coding is no longer part of a match. Its claim handler stays so
-- an admin jump to DAY2 does not error: a CodingTaskComplete is accepted from
-- a player at a desk, at most once per cooldown, and moves the project.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CodingTaskCompleteRemote = Remotes:WaitForChild("CodingTaskComplete") :: RemoteEvent
local CodingProgressRemote = Remotes:WaitForChild("CodingProgress") :: RemoteEvent

local Phase = GameConfig.Phase

type PlayerCodingState = {
	lastTaskTick: number, -- os.clock() of the last accepted task
	taskCount: number,
}

local TASK_COOLDOWN = 3.0 -- seconds between accepted Day 2 tasks
local DESK_PROXIMITY = 20 -- studs from a player desk to submit
local DESK_TAG: string = GameConfig.TAGS.PLAYER_DESK
local DAY2_TASKS_PER_PLAYER = 2
local MAX_TEAM = 4

local VALID_TASK_TYPES: { [string]: boolean } = {
	typing = true,
	bugfix = true,
	dependency = true,
}

local playerStates: { [Player]: PlayerCodingState } = {}
local currentPhase: number = Phase.LOBBY
local teamCompletion = 0
local teamFinal: number? = nil

local function stateOf(player: Player): PlayerCodingState
	local state = playerStates[player]
	if not state then
		state = { lastTaskTick = 0, taskCount = 0 }
		playerStates[player] = state
	end
	return state
end

local function publish(player: Player)
	player:SetAttribute("ProjectCompletion", teamCompletion)
	player:SetAttribute("FinalProjectCompletion", teamFinal)
end

--- Set the shared project and tell every teammate.
local function setTeamCompletion(value: number)
	teamCompletion = math.clamp(value, 0, 100)
	for _, player in Players:GetPlayers() do
		publish(player)
		CodingProgressRemote:FireClient(player, {
			completion = teamCompletion,
			blocked = false,
			taskCount = stateOf(player).taskCount,
		})
	end
end

local function isPlayerAtDesk(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false
	end
	for _, desk in CollectionService:GetTagged(DESK_TAG) do
		local part: BasePart? = nil
		if desk:IsA("BasePart") then
			part = desk
		elseif desk:IsA("Model") then
			part = desk.PrimaryPart
		end
		if part and (part.Position - root.Position).Magnitude <= DESK_PROXIMITY then
			return true
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Day 2 (admin only): desk task claims
--------------------------------------------------------------------------------
CodingTaskCompleteRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
	if currentPhase ~= Phase.DAY2 or typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: unknown }
	local taskType, score = data.taskType, data.score
	if typeof(taskType) ~= "string" or not VALID_TASK_TYPES[taskType] then
		return
	end
	if typeof(score) ~= "number" or score ~= score or score < 0 or score > 1 then
		return
	end
	local state = stateOf(player)
	local now = os.clock()
	if now - state.lastTaskTick < TASK_COOLDOWN or not isPlayerAtDesk(player) then
		return
	end
	state.lastTaskTick = now
	state.taskCount += 1
	local team = math.clamp(#Players:GetPlayers(), 1, MAX_TEAM)
	setTeamCompletion(teamCompletion + 100 / (DAY2_TASKS_PER_PLAYER * team))
end)

--------------------------------------------------------------------------------
-- Night: mirror the commits
--------------------------------------------------------------------------------
local function nightPercent(): number?
	local folder = ReplicatedStorage:FindFirstChild("Night")
	local done = folder and folder:GetAttribute("Commits")
	if typeof(done) ~= "number" then
		return nil
	end
	local needed = folder and folder:GetAttribute("CommitsNeeded")
	local target = if typeof(needed) == "number" and needed > 0 then needed else NightConfig.Project.commits
	return math.clamp(done / target, 0, 1) * 100
end

task.spawn(function()
	while true do
		task.wait(1)
		if currentPhase == Phase.NIGHT2 then
			local pct = nightPercent()
			if pct and math.abs(pct - teamCompletion) > 0.01 then
				setTeamCompletion(pct)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Phases
--------------------------------------------------------------------------------
local function isCodingPhase(phase: number): boolean
	return phase == Phase.DAY2 or phase == Phase.NIGHT2
end

ServerComm.bus("PhaseChanged").Event:Connect(function(newPhase: unknown)
	if typeof(newPhase) ~= "number" then
		return
	end
	local oldPhase = currentPhase
	currentPhase = newPhase

	-- Leaving the coding phases locks the project for the ending.
	if isCodingPhase(oldPhase) and not isCodingPhase(newPhase) then
		if oldPhase == Phase.NIGHT2 then
			teamCompletion = nightPercent() or teamCompletion
		end
		teamFinal = teamCompletion
		for _, player in Players:GetPlayers() do
			publish(player)
		end
	end

	-- A new match starts the project from scratch.
	if newPhase == Phase.LOBBY or newPhase == Phase.DAY1 or (newPhase == Phase.NIGHT2 and oldPhase == Phase.LOBBY) then
		teamFinal = nil
		for _, state in playerStates do
			state.taskCount = 0
		end
		setTeamCompletion(0)
	end
end)

Players.PlayerAdded:Connect(publish)
Players.PlayerRemoving:Connect(function(player: Player)
	playerStates[player] = nil
end)
for _, player in Players:GetPlayers() do
	publish(player)
end

print("[CodingGameServer] Ready.")
