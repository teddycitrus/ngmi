--!strict
--------------------------------------------------------------------------------
-- Survival/Transitions.luau
-- The three moves of the night's survival rules, and what each does to the
-- body, the player attributes and the server buses:
--
--   goDown  human  -> downed   Downed, BleedOutAt, crawl speed, revive prompt,
--                              bus PlayerDowned
--   revive  downed -> human    reviveHealth, bus PlayerRevived, Stat "revive"
--                              (unpaid when a turned player did the downing)
--   turn    downed -> turned   Turned, NGMI look, bus PlayerTurned
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Net = require(Shared:WaitForChild("Net"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))

local State = require(script.Parent:WaitForChild("State"))
local Turned = require(script.Parent:WaitForChild("Turned"))
local Revive = require(script.Parent:WaitForChild("Revive"))

local ReviveState = Net.remote("ReviveState")

local CFG = NightConfig.Survival
local BASE_WALK: number = GameConfig.Player.walkSpeed
local REVIVE_GRACE = 2 -- seconds a revived player cannot be downed again
local REVIVE_SLACK = 4 -- studs past reviveRange the server still accepts

local Transitions = {}

--- Held while downed; above 0 so the Humanoid stays alive.
Transitions.DOWNED_HEALTH = 1
local DOWNED_HEALTH = Transitions.DOWNED_HEALTH

local function removePrompt(st: State.Entry)
	local prompt = st.prompt
	st.prompt = nil
	st.reviver = nil
	if prompt then
		prompt:Destroy()
	end
end

local function tellReviveState(player: Player, st: State.Entry)
	local reviver = st.reviver
	ReviveState:FireClient(player, { reviver = if reviver then reviver.DisplayName else nil })
end

--------------------------------------------------------------------------------
-- Transitions
--------------------------------------------------------------------------------

local revive: (Player, Player?) -> ()

local function canRevive(player: Player, other: Player): boolean
	if other == player or not State.isStanding(other) then
		return false
	end
	local a, b = State.rootOf(player), State.rootOf(other)
	return a ~= nil and b ~= nil and (a.Position - b.Position).Magnitude <= CFG.reviveRange + REVIVE_SLACK
end

local function addPrompt(player: Player, st: State.Entry)
	removePrompt(st)
	local root = State.rootOf(player)
	if not root then
		return
	end
	local prompt: ProximityPrompt
	prompt = Revive.prompt(player, root, function(other: Player, holding: boolean)
		if st.prompt ~= prompt or not st.downed then
			return
		end
		if holding and canRevive(player, other) then
			st.reviver = other
			tellReviveState(player, st)
		elseif not holding and st.reviver == other then
			st.reviver = nil
			tellReviveState(player, st)
		end
	end, function(other: Player)
		if State.active and st.prompt == prompt and st.downed and canRevive(player, other) then
			revive(player, other)
		end
	end)
	st.prompt = prompt
end

--- Health, speed and the revive prompt of a downed body. Also run on a fresh
--- character if the old one was lost while its owner was downed.
local function applyDownedBody(player: Player, st: State.Entry)
	local humanoid = State.humanoidOf(player)
	if humanoid then
		humanoid.Sit = false
		humanoid.Health = DOWNED_HEALTH
		humanoid.WalkSpeed = CFG.downedCrawlSpeed
	end
	addPrompt(player, st)
end

local function applyTurnedBody(player: Player)
	local humanoid = State.humanoidOf(player)
	if humanoid then
		humanoid.Health = humanoid.MaxHealth
		humanoid.WalkSpeed = CFG.turnedWalkSpeed
	end
	local character = player.Character
	if character then
		Turned.mutate(character, player.UserId)
	end
end

--- `byTurned`: a turned player's swipe did it. Reviving such a player pays
--- the reviver nothing, so a turned teammate cannot farm revive credits.
local function goDown(player: Player, st: State.Entry, byTurned: boolean?)
	if st.downed or st.turned then
		return
	end
	st.downed = true
	st.downedByTurned = byTurned == true
	st.reviver = nil
	local root = State.rootOf(player)
	-- Not a spot below the map: a body lost to the void must not go back there.
	if root and root.Position.Y > workspace.FallenPartsDestroyHeight + 100 then
		st.lastSpot = root.CFrame
	else
		st.lastSpot = nil
	end
	-- BleedOutAt first, so a client that reacts to Downed already has the time.
	player:SetAttribute("BleedOutAt", workspace:GetServerTimeNow() + CFG.bleedOutSeconds)
	player:SetAttribute("Downed", true)
	applyDownedBody(player, st)
	ServerComm.bus("PlayerDowned"):Fire(player)
end

revive = function(player: Player, reviver: Player?)
	local st = State.entries[player]
	if not (st and st.downed) then
		return
	end
	st.downed = false
	st.graceUntil = os.clock() + REVIVE_GRACE
	local paid = reviver ~= nil and not st.downedByTurned
	st.downedByTurned = false
	removePrompt(st)
	player:SetAttribute("Downed", false)
	player:SetAttribute("BleedOutAt", nil)
	local humanoid = State.humanoidOf(player)
	if humanoid then
		humanoid.Health = math.min(CFG.reviveHealth, humanoid.MaxHealth)
		humanoid.WalkSpeed = BASE_WALK
	end
	ReviveState:FireClient(player, { revived = true, by = if reviver then reviver.DisplayName else nil })
	-- Meta pays the reviver only when `paid` is true.
	ServerComm.bus("PlayerRevived"):Fire(player, reviver, paid)
	if reviver and paid then
		ServerComm.bus("Stat"):Fire(reviver, "revive", 1)
	end
end

local function turn(player: Player, st: State.Entry)
	if st.turned then
		return
	end
	st.downed = false
	st.turned = true
	removePrompt(st)
	player:SetAttribute("BleedOutAt", nil)
	player:SetAttribute("UndoLeft", 0)
	player:SetAttribute("Turned", true)
	player:SetAttribute("Downed", false)
	applyTurnedBody(player)
	ServerComm.bus("PlayerTurned"):Fire(player)
end

Transitions.removePrompt = removePrompt
Transitions.tellReviveState = tellReviveState
Transitions.applyDownedBody = applyDownedBody
Transitions.applyTurnedBody = applyTurnedBody
Transitions.goDown = goDown
Transitions.revive = revive
Transitions.turn = turn

return Transitions
