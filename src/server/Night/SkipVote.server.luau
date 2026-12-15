--!strict
--------------------------------------------------------------------------------
-- Night/SkipVote.server.luau
-- Majority skip vote for non-gameplay cutscenes (client/Cutscene/SkipVote).
--
-- A cutscene can be voted on only while its window is open here. The ending
-- window ("ending") opens on the MatchEnded bus, on the DAY3 phase and when
-- ReplicatedStorage.Night.Outcome is set, whichever comes first. Any other
-- server script can open one for a scene it starts:
--   ServerComm.bus("CutsceneOpen"):Fire(id, seconds)
--   ServerComm.bus("CutsceneClose"):Fire(id)
--
-- Remotes (Shared.Net):
--   CutsceneSkipVote  client -> server: id. One vote per player per window.
--                     server -> clients: { id, votes, needed }
--   CutsceneSkipped   server -> clients: id, once a majority has voted.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))

local ENDING_ID = "ending"
local ENDING_SECONDS = 90
local DAY3 = 4 -- GameConfig.Phase.DAY3
local MAX_WINDOW = 600

type Window = {
	votes: { [Player]: boolean },
	expires: number,
	skipped: boolean,
}

local voteRemote = Net.remote("CutsceneSkipVote")
local skippedRemote = Net.remote("CutsceneSkipped")

local windows: { [string]: Window } = {}

local function needed(): number
	return #Players:GetPlayers() // 2 + 1
end

local function count(window: Window): number
	local n = 0
	for player in window.votes do
		if player.Parent then
			n += 1
		else
			window.votes[player] = nil
		end
	end
	return n
end

local function live(id: string): Window?
	local window = windows[id]
	if window and os.clock() >= window.expires then
		windows[id] = nil
		return nil
	end
	return window
end

--- Publish the tally, and skip once a majority of the match's players voted.
local function tally(id: string, window: Window)
	local votes, need = count(window), needed()
	voteRemote:FireAllClients({ id = id, votes = votes, needed = need })
	if votes >= need and votes > 0 then
		window.skipped = true
		skippedRemote:FireAllClients(id)
	end
end

local function open(id: string, seconds: number)
	if live(id) then
		return -- already open (or already skipped) for this playthrough
	end
	local window: Window = { votes = {}, expires = os.clock() + seconds, skipped = false }
	windows[id] = window
	tally(id, window)
end

local function close(id: string)
	windows[id] = nil
end

voteRemote.OnServerEvent:Connect(function(player: Player, id: any)
	if typeof(id) ~= "string" or #id > 40 then
		return
	end
	local window = live(id)
	if not window or window.skipped or window.votes[player] then
		return
	end
	window.votes[player] = true
	tally(id, window)
end)
-- Nothing acts on client CutsceneSkipped fires; the listener drains the queue.
skippedRemote.OnServerEvent:Connect(function() end)

-- A voter leaving lowers the majority needed, which can complete a vote.
Players.PlayerRemoving:Connect(function(player: Player)
	task.defer(function()
		for id in windows do
			local window = live(id)
			if window and not window.skipped then
				window.votes[player] = nil
				if count(window) > 0 then
					tally(id, window)
				end
			end
		end
	end)
end)

ServerComm.bus("CutsceneOpen").Event:Connect(function(id: any, seconds: any)
	if typeof(id) == "string" then
		open(id, math.clamp(if typeof(seconds) == "number" then seconds else 60, 1, MAX_WINDOW))
	end
end)
ServerComm.bus("CutsceneClose").Event:Connect(function(id: any)
	if typeof(id) == "string" then
		close(id)
	end
end)

ServerComm.bus("MatchEnded").Event:Connect(function()
	open(ENDING_ID, ENDING_SECONDS)
end)
ServerComm.bus("PhaseChanged").Event:Connect(function(phase: any)
	if phase == DAY3 then
		open(ENDING_ID, ENDING_SECONDS)
	else
		table.clear(windows)
	end
end)

local function watchNight(night: Instance)
	local function check()
		local outcome = night:GetAttribute("Outcome")
		if typeof(outcome) == "string" and outcome ~= "" then
			open(ENDING_ID, ENDING_SECONDS)
		end
	end
	night:GetAttributeChangedSignal("Outcome"):Connect(check)
	check()
end
ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
	if child.Name == "Night" then
		watchNight(child)
	end
end)
local night = ReplicatedStorage:FindFirstChild("Night")
if night then
	watchNight(night)
end
