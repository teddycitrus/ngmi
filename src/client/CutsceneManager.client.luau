--!strict
--------------------------------------------------------------------------------
-- CutsceneManager.client.luau
-- Routes the server's cutscene remotes to the scenes in Cutscene/:
--
--   EndingTrigger { ending = "won" | "true" | "lost" }   Cutscene/Endings
--   CutsceneTrigger { cutscene = "opening" }             Shared.OpeningCinematic
--   CutsceneTrigger { cutscene = "sleep" }               Cutscene/Sleep
--   Shared.PlayIntro (BindableEvent, lobby button)       Cutscene/LobbyIntro
--
-- "opening" and "sleep" belong to Day 1, which no match passes through; they
-- stay for the admin panel. The old "nightTransition" scene is gone: the
-- night now opens in play (NightCinematics.client), and a server that still
-- fires it is ignored.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local OpeningCinematic = require(Shared:WaitForChild("OpeningCinematic"))
local CutsceneFolder = script.Parent:WaitForChild("Cutscene")
local Common = require(CutsceneFolder:WaitForChild("Common"))
local Endings = require(CutsceneFolder:WaitForChild("Endings"))
local LobbyIntro = require(CutsceneFolder:WaitForChild("LobbyIntro"))
local Sleep = require(CutsceneFolder:WaitForChild("Sleep"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CutsceneTrigger = Remotes:WaitForChild("CutsceneTrigger") :: RemoteEvent
local EndingTrigger = Remotes:WaitForChild("EndingTrigger") :: RemoteEvent
local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- The lobby's "Watch the opening" button fires this. Whichever side runs
-- first creates it; nothing yields between the find and the create.
local function introEvent(): BindableEvent
	local found = Shared:FindFirstChild("PlayIntro")
	if found and found:IsA("BindableEvent") then
		return found
	end
	local made = Instance.new("BindableEvent")
	made.Name = "PlayIntro"
	made.Parent = Shared
	return made
end
introEvent().Event:Connect(function()
	LobbyIntro.play()
end)

CutsceneTrigger.OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	if data.cutscene == "sleep" then
		Sleep.play()
	elseif data.cutscene == "opening" then
		OpeningCinematic.play(data, {
			playerGui = playerGui :: PlayerGui,
			disableControls = Common.disableControls,
			enableControls = Common.enableControls,
			resetLens = Common.resetLens,
			getCutsceneBlur = Common.getBlur,
			motionBlur = Common.motionBlur,
		})
	end
end)

-- "bad" and "good" are the names the three-day game used.
local ENDING: { [string]: Endings.Kind } = {
	won = "won",
	good = "won",
	["true"] = "true",
	lost = "lost",
	bad = "lost",
}

EndingTrigger.OnClientEvent:Connect(function(data: any)
	local kind = if typeof(data) == "table" then ENDING[tostring(data.ending)] else nil
	if not kind then
		return
	end
	-- The server sends the team's outcome to everyone, with how this player
	-- came out of it: one who turned or missed the demo room did not make it.
	if data.madeIt == false then
		kind = "lost"
	end
	Endings.play(kind)
end)

-- Any phase change away from the results closes an ending screen and gives
-- its cursor back; a leaked hold would pin the camera in third person.
GameStateChanged.OnClientEvent:Connect(function(data: any)
	if typeof(data) == "table" and typeof(data.phase) == "number" then
		Endings.onPhase(data.phase)
	end
end)
-- CurrentPhase covers a late joiner. Only the ending close hangs off the
-- phase: the keynote opening is fired by the server (CutsceneTrigger) to the
-- players present, so a late joiner never replays it and just gets gameplay.
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(Endings.onPhase)
	end
end)
