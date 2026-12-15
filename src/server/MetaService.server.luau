--!strict
--------------------------------------------------------------------------------
-- MetaService.server.luau
-- Starts the Meta system (server/Meta): what a player keeps between nights.
-- Runs on lobby servers and on match servers alike.
--
--   Profile      saved profile, player attributes Stack / KeyboardPack / Credits
--   Shop         ShopRequest RemoteFunction (buy, equip)
--   Credits      MatchEnded payout, MatchResults remote
--   Cosmetics    hoodie and lanyard on the character
--   LorePickups  three lore phones per night, LoreFound remote
--   Leaderboard  wins and best Overtime, read once a minute on the lobby
--
-- ProfileSync (server -> client):
--   { type = "profile", profile = <snapshot> }      on load and every change
--   { type = "leaderboard", wins = rows, overtime = rows }
-- ProfileSync (client -> server): asks for both again; affects only the
-- sender and is rate limited.
--
-- On a match server the party's night ladder level and loadouts arrive in the
-- teleport data (Lobby/Launcher). The level is written to the ServerComm
-- folder attribute NightLevel for the Director.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local Net = require(Shared:WaitForChild("Net"))

local ServerRole = require(script.Parent:WaitForChild("ServerRole"))
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))
local Meta = script.Parent:WaitForChild("Meta")
local Profile = require(Meta:WaitForChild("Profile"))
local Shop = require(Meta:WaitForChild("Shop"))
local Credits = require(Meta:WaitForChild("Credits"))
local Cosmetics = require(Meta:WaitForChild("Cosmetics"))
local LorePickups = require(Meta:WaitForChild("LorePickups"))
local Leaderboard = require(Meta:WaitForChild("Leaderboard"))

local SYNC_COOLDOWN = 3

local ProfileSync = Net.remote("ProfileSync")

local function sendProfile(player: Player)
	local snapshot = Profile.snapshot(player)
	if snapshot and player.Parent then
		ProfileSync:FireClient(player, { type = "profile", profile = snapshot })
	end
end

local function boardsPayload(): { [string]: any }
	local boards = Leaderboard.boards()
	return { type = "leaderboard", wins = boards.wins, overtime = boards.overtime }
end

Profile.onChanged(function(player: Player)
	sendProfile(player)
end)
Profile.start()
Shop.start()
Credits.start()
Cosmetics.start()
LorePickups.start()

local lastSync: { [Player]: number } = {}
ProfileSync.OnServerEvent:Connect(function(player: Player)
	local now = os.clock()
	if now - (lastSync[player] or -math.huge) < SYNC_COOLDOWN then
		return
	end
	lastSync[player] = now
	sendProfile(player)
	if ServerRole.isLobbyServer then
		ProfileSync:FireClient(player, boardsPayload())
	end
end)
Players.PlayerRemoving:Connect(function(player: Player)
	lastSync[player] = nil
end)

if ServerRole.isLobbyServer then
	Leaderboard.start(function()
		ProfileSync:FireAllClients(boardsPayload())
	end)
end

--------------------------------------------------------------------------------
-- Match server: night level and loadouts from the lobby
--------------------------------------------------------------------------------

if ServerRole.isMatchServer then
	local function readJoinData(player: Player)
		local ok, joinData = pcall(function()
			return player:GetJoinData()
		end)
		if not ok or typeof(joinData) ~= "table" then
			return
		end
		local join = joinData :: any
		-- only teleports from this place (the lobby's Launcher) count
		if join.SourcePlaceId ~= nil and join.SourcePlaceId ~= game.PlaceId then
			return
		end
		local data = join.TeleportData
		if typeof(data) ~= "table" then
			return
		end
		local level = data.nightLevel
		if typeof(level) == "number" and level == level then
			local folder = ServerComm.folder()
			if folder:GetAttribute("NightLevel") == nil then
				folder:SetAttribute("NightLevel", math.clamp(math.floor(level), 1, MetaConfig.MAX_NIGHT))
			end
		end
		local loadouts = data.loadouts
		if typeof(loadouts) == "table" then
			Profile.provisional(player, loadouts[tostring(player.UserId)])
		end
	end
	Players.PlayerAdded:Connect(readJoinData)
	for _, player in Players:GetPlayers() do
		readJoinData(player)
	end
end

print("[MetaService] Profiles, shop, credits, cosmetics and lore ready")
