--!strict
--------------------------------------------------------------------------------
-- Night/DirectorBootstrap.luau
-- Reserved match-server bootstrap. On a reserved server the matched party is
-- teleported in to play at once: wait for the whole party to arrive and for
-- every client to report its venue loaded, then start the night once. A party
-- member who loads in after that joins the night in progress.
--
-- GameStateManager calls run() only on a match server. On a lobby server or
-- in Studio matches are started by LobbyManager through the StartMatch bus.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DirectorBootstrap = {}

export type Hooks = {
	hasMatch: () -> boolean,
	start: (players: { Player }) -> (),
	join: (player: Player) -> (),
	-- re-send the running match's phase to a player whose client just loaded
	resync: (player: Player) -> (),
}

local MATCH_START_GRACE = 0.5 -- seconds after the whole party has loaded
local MAX_PARTY_WAIT = 20 -- stop waiting for a party member who never arrives
local MAX_LOAD_WAIT = 60 -- start anyway if someone's client never reports loaded

function DirectorBootstrap.run(hooks: Hooks)
	-- Clients fire ClientReady from their loading screen once the venue and
	-- its assets have loaded. The night only starts when everyone has.
	local ClientReady = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ClientReady") :: RemoteEvent
	local loaded: { [Player]: boolean } = {}
	local resynced: { [Player]: boolean } = {}

	-- The lobby sends the party size along as teleport data.
	local expectedPartySize = 1
	local firstArrival: number? = nil
	local startScheduled = false

	local function readPartySize(player: Player)
		local ok, joinData = pcall(function()
			return player:GetJoinData()
		end)
		local teleportData = ok and typeof(joinData) == "table" and (joinData :: any).TeleportData
		local size = typeof(teleportData) == "table" and (teleportData :: any).queueSize
		if typeof(size) == "number" then
			expectedPartySize = math.max(expectedPartySize, math.clamp(math.floor(size), 1, 4))
		end
	end

	local function startNow()
		if hooks.hasMatch() then
			return
		end
		local present = Players:GetPlayers()
		if #present > 0 then
			hooks.start(present)
		end
	end

	local function scheduleStart()
		if hooks.hasMatch() or startScheduled then
			return
		end
		local present = Players:GetPlayers()
		if #present < expectedPartySize then
			return
		end
		for _, p in present do
			if not loaded[p] then
				return
			end
		end
		startScheduled = true
		task.delay(MATCH_START_GRACE, startNow)
	end

	local function onPlayer(player: Player)
		if hooks.hasMatch() then
			hooks.join(player)
			return
		end
		readPartySize(player)
		if not firstArrival then
			firstArrival = os.clock()
			-- a missing party member: go with whoever made it, once they load
			task.delay(MAX_PARTY_WAIT, function()
				expectedPartySize = math.min(expectedPartySize, math.max(#Players:GetPlayers(), 1))
				scheduleStart()
			end)
			task.delay(MAX_LOAD_WAIT, startNow)
		end
		scheduleStart()
	end

	ClientReady.OnServerEvent:Connect(function(player: Player)
		-- A late joiner's phase remote fired at PlayerAdded, before its client
		-- scripts were listening. Its loading screen is done now: send it again.
		if hooks.hasMatch() and not resynced[player] then
			resynced[player] = true
			hooks.resync(player)
		end
		if loaded[player] then
			return
		end
		loaded[player] = true
		scheduleStart()
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		loaded[player] = nil
		resynced[player] = nil
		-- the one holding everyone up may have just left
		task.defer(scheduleStart)
	end)

	Players.PlayerAdded:Connect(onPlayer)
	for _, existing in Players:GetPlayers() do
		task.spawn(onPlayer, existing)
	end
end

return DirectorBootstrap
