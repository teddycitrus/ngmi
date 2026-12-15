--!strict
--------------------------------------------------------------------------------
-- MetaClient.client.luau
-- Client side of the Meta system outside the lobby menu (modules in Meta/):
--   * keeps the profile copy current (Meta/ProfileClient)
--   * MatchResults: the credits breakdown arrives when the night ends; the
--     results screen (Meta/Results) opens once the ending has finished, which
--     the Cinematics ending signals with the LocalPlayer attribute EndingDone
--     (or after 40 s without it). The cursor is unlocked while it is up.
--     "Back to lobby" uses the same request as the ending screens:
--     GameStateChanged { requestLobby = true } (server/LobbyReturn).
--   * LoreFound: opens the reader for the player who read a pickup, and shows
--     a one-line notice to teammates who were in range.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local LoreConfig = require(Shared:WaitForChild("LoreConfig"))
local CursorManager = require(Shared:WaitForChild("CursorManager"))

local MetaFolder = script.Parent:WaitForChild("Meta")
local ProfileClient = require(MetaFolder:WaitForChild("ProfileClient"))
local Results = require(MetaFolder:WaitForChild("Results"))
local LoreReader = require(MetaFolder:WaitForChild("LoreReader"))

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local GameStateChanged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("GameStateChanged") :: RemoteEvent

local ENDING_TIMEOUT = 40
local PHASE_DAY3 = 4 -- GameConfig.Phase.DAY3, the results phase

ProfileClient.start()

--------------------------------------------------------------------------------
-- Results screen
--------------------------------------------------------------------------------

local screen: Results.Screen? = nil
local waitId = 0

local function closeResults()
	waitId += 1 -- also cancels a screen still waiting for the ending
	local open = screen
	if open then
		screen = nil
		open.destroy()
		CursorManager.pop()
		-- the handoff is used up; the next night's ending sets it again
		LocalPlayer:SetAttribute("EndingDone", nil)
	end
end

local function showResults(payload: Results.Payload)
	closeResults()
	local mine = waitId
	local deadline = os.clock() + ENDING_TIMEOUT
	while os.clock() < deadline and LocalPlayer:GetAttribute("EndingDone") ~= true do
		task.wait(0.25)
		if waitId ~= mine then
			return
		end
	end
	LoreReader.close()
	CursorManager.push()
	screen = Results.show(PlayerGui, payload, function()
		GameStateChanged:FireServer({ requestLobby = true })
	end)
end

task.spawn(function()
	Net.remote("MatchResults").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.lines) == "table" and typeof(payload.total) == "number" then
			payload.level = if typeof(payload.level) == "number" then payload.level else 1
			payload.nightName = if typeof(payload.nightName) == "string" then payload.nightName else ""
			payload.hours = if typeof(payload.hours) == "number" then payload.hours else 0
			payload.balance = if typeof(payload.balance) == "number" then payload.balance else payload.total
			payload.outcome = if typeof(payload.outcome) == "string" then payload.outcome else "lost"
			showResults(payload :: Results.Payload)
		end
	end)
end)

-- The screen belongs to the results phase: any other phase (back in the lobby,
-- a new night) takes it down.
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 60)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(function(value: number)
			if value ~= PHASE_DAY3 then
				closeResults()
			end
		end)
	end
end)

--------------------------------------------------------------------------------
-- Lore
--------------------------------------------------------------------------------

task.spawn(function()
	Net.remote("LoreFound").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) ~= "table" or typeof(payload.id) ~= "string" then
			return
		end
		local entry = LoreConfig.get(payload.id)
		if not entry then
			return
		end
		if payload.reader == true then
			LoreReader.open(entry, payload.new == true)
		elseif payload.new == true then
			LoreReader.notice(entry)
		end
	end)
end)
