--!strict
--------------------------------------------------------------------------------
-- SurvivalManager.server.luau
-- Night health for The All-Nighter: nobody dies during NIGHT2.
--
--   human  -> 0 HP -> DOWNED (crawls, bleeds out in bleedOutSeconds)
--   downed -> a teammate holds the revive prompt, or a solo player spends
--             their one undo -> human again at reviveHealth
--   downed -> bleeds out -> TURNED (a playable NGMI for the rest of the night)
--
-- The Humanoid's own Health is the HP, so every server system that already
-- calls Humanoid:TakeDamage (NGMIController, the bathroom boss) lands here
-- without knowing about it. The Dead state is switched off for the night and
-- Health is pinned at 1 while downed, so the Humanoid never dies and nothing
-- respawns. Outside NIGHT2 this script does nothing and death works as before.
--
-- Published state (docs/revamp-spec.md, section 3): player attributes Downed,
-- BleedOutAt (workspace:GetServerTimeNow() time), Turned, UndoLeft.
-- Buses: PlayerDowned, PlayerRevived, PlayerTurned, Stat(reviver, "revive", 1).
-- Other server scripts reach it through ServerStorage.SurvivalManagerAPI.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Net = require(Shared:WaitForChild("Net"))
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))

local SurvivalFolder = script.Parent:WaitForChild("Survival")
local State = require(SurvivalFolder:WaitForChild("State"))
local Transitions = require(SurvivalFolder:WaitForChild("Transitions"))
local Turned = require(SurvivalFolder:WaitForChild("Turned"))
local Api = require(SurvivalFolder:WaitForChild("Api"))
local Pings = require(SurvivalFolder:WaitForChild("Pings"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local PlayerDamaged = Remotes:WaitForChild("PlayerDamaged") :: RemoteEvent
local SoloUndo = Net.remote("SoloUndo")
local ReviveState = Net.remote("ReviveState")

local CFG = NightConfig.Survival
local BASE_WALK: number = GameConfig.Player.walkSpeed
local DOWNED_HEALTH = Transitions.DOWNED_HEALTH
local TICK = 0.2 -- seconds between bleed-out checks
-- A down within this many seconds of a turned player's swipe is theirs.
local TURNED_HIT_WINDOW = 0.5

local removePrompt = Transitions.removePrompt
local tellReviveState = Transitions.tellReviveState
local goDown = Transitions.goDown
local revive = Transitions.revive
local turn = Transitions.turn

--------------------------------------------------------------------------------
-- Damage
--------------------------------------------------------------------------------

--- The one damage path for server systems that do not hit the Humanoid
--- themselves (the SurvivalManagerAPI "damage" action, turned-player swipes).
--- It can down a human; it can never kill.
local function applyDamage(player: Player, amount: number, sourceId: string?)
	if not State.active or type(amount) ~= "number" or amount <= 0 then
		return
	end
	if not State.isStanding(player) or State.isHiding(player) then
		return
	end
	local humanoid = State.humanoidOf(player)
	if not humanoid then
		return
	end
	local health = math.max(0, humanoid.Health - amount)
	local st = State.entries[player]
	if st and sourceId == "Turned" then
		st.turnedHitAt = os.clock()
	end
	player:SetAttribute("HitBy", if sourceId == "Turned" then "turned" else nil)
	PlayerDamaged:FireClient(player, { health = health, damage = amount, source = sourceId or "unknown" })
	-- The HealthChanged hook below takes it from here.
	humanoid:TakeDamage(amount)
end

local function onHealthChanged(player: Player, humanoid: Humanoid, health: number)
	local st = State.entries[player]
	if not (State.active and st) then
		return
	end
	if st.turned then
		if health < humanoid.MaxHealth then
			humanoid.Health = humanoid.MaxHealth
		end
	elseif st.downed then
		if health ~= DOWNED_HEALTH then
			humanoid.Health = DOWNED_HEALTH
		end
	elseif health < DOWNED_HEALTH then
		if os.clock() < st.graceUntil then
			humanoid.Health = DOWNED_HEALTH
		else
			goDown(player, st, os.clock() - st.turnedHitAt <= TURNED_HIT_WINDOW)
		end
	end
end

--------------------------------------------------------------------------------
-- Characters
--------------------------------------------------------------------------------

local function dropConns(st: State.Entry)
	for _, conn in st.conns do
		conn:Disconnect()
	end
	table.clear(st.conns)
end

local function setupCharacter(player: Player, character: Model, fresh: boolean)
	local st = State.entries[player]
	if not (State.active and st) then
		return
	end
	local found = character:WaitForChild("Humanoid", 10)
	if not (found and found:IsA("Humanoid")) or State.entries[player] ~= st or not State.active then
		return
	end
	local humanoid: Humanoid = found
	dropConns(st)
	st.prompt = nil
	st.reviver = nil
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.MaxHealth = CFG.maxHealth

	table.insert(
		st.conns,
		humanoid.HealthChanged:Connect(function(health: number)
			onHealthChanged(player, humanoid, health)
		end)
	)
	-- Fallback: if the engine kills the body anyway (the void, a kill brick),
	-- its owner is downed, and the respawned body goes back where they fell.
	table.insert(
		st.conns,
		humanoid.Died:Connect(function()
			if State.active and State.entries[player] == st and not st.turned then
				if st.downed then
					removePrompt(st)
				else
					goDown(player, st)
				end
			end
		end)
	)

	if st.turned then
		Transitions.applyTurnedBody(player)
	elseif st.downed then
		local root = character:WaitForChild("HumanoidRootPart", 5)
		if fresh and st.lastSpot and root and root:IsA("BasePart") then
			character:PivotTo(st.lastSpot + Vector3.new(0, 2, 0))
		end
		Transitions.applyDownedBody(player, st)
	else
		-- Night start (or a body replaced mid-night): full health.
		humanoid.Health = humanoid.MaxHealth
	end
end

--------------------------------------------------------------------------------
-- Solo "Ctrl+Z"
--------------------------------------------------------------------------------

--- A player who is alone in the match gets the solo self-revives, once.
local function refreshSolo()
	if not State.active then
		return
	end
	local players = Players:GetPlayers()
	if #players ~= 1 then
		return
	end
	local player = players[1]
	local st = State.entries[player]
	if st and not st.undoGranted and not st.turned then
		st.undoGranted = true
		player:SetAttribute("UndoLeft", CFG.soloUndoRevives)
	end
end

SoloUndo.OnServerEvent:Connect(function(player: Player)
	local st = State.entries[player]
	if not (State.active and st and st.downed) then
		return
	end
	local left = player:GetAttribute("UndoLeft")
	if type(left) ~= "number" or left < 1 then
		return
	end
	player:SetAttribute("UndoLeft", left - 1)
	revive(player, nil)
end)

-- Server to client only; drain anything a client sends.
ReviveState.OnServerEvent:Connect(function() end)

--------------------------------------------------------------------------------
-- Rejoining
-- A player who leaves while downed or turned keeps that fate for the rest of
-- the night, keyed by UserId: leaving and rejoining must not cure them.
--------------------------------------------------------------------------------

type Fate = { turned: boolean, bleedOutAt: number?, spot: CFrame?, downedByTurned: boolean }
local fates: { [number]: Fate } = {}

local function rememberFate(player: Player, st: State.Entry)
	if not (st.turned or st.downed) then
		return
	end
	local at = player:GetAttribute("BleedOutAt")
	local root = State.rootOf(player)
	local spot = st.lastSpot
	if root and root.Position.Y > workspace.FallenPartsDestroyHeight + 100 then
		spot = root.CFrame
	end
	fates[player.UserId] = {
		turned = st.turned,
		bleedOutAt = if type(at) == "number" then at else nil,
		spot = spot,
		downedByTurned = st.downedByTurned,
	}
end

--- Put a rejoining player back the way they left: turned through the normal
--- turn path; downed with what was left of the bleed-out clock (turned if it
--- ran out while they were away).
local function restoreFate(player: Player, st: State.Entry)
	local fate = fates[player.UserId]
	if not fate then
		return
	end
	fates[player.UserId] = nil
	local bleedOutAt = fate.bleedOutAt
	if fate.turned or (bleedOutAt and workspace:GetServerTimeNow() >= bleedOutAt) then
		turn(player, st)
		return
	end
	goDown(player, st, fate.downedByTurned)
	-- the fresh body goes back where they were lying (setupCharacter)
	st.lastSpot = fate.spot
	if bleedOutAt then
		player:SetAttribute("BleedOutAt", bleedOutAt)
	end
end

--------------------------------------------------------------------------------
-- Phase lifecycle
--------------------------------------------------------------------------------

local function initPlayer(player: Player)
	local old = State.entries[player]
	if old then
		dropConns(old)
		removePrompt(old)
	end
	local st = State.new()
	State.entries[player] = st
	player:SetAttribute("Downed", false)
	player:SetAttribute("BleedOutAt", nil)
	player:SetAttribute("Turned", false)
	player:SetAttribute("UndoLeft", 0)
	restoreFate(player, st)
	if player.Character then
		task.spawn(setupCharacter, player, player.Character, false)
	end
end

local function activate()
	if State.active then
		return
	end
	State.active = true
	for _, player in Players:GetPlayers() do
		initPlayer(player)
	end
	refreshSolo()
	print("[SurvivalManager] Night active: downed, revive and turned rules on")
end

--- Hand a player's body back to the normal rules. Turned keeps its attribute
--- (and its look) until the lobby, so the results can still tell who turned.
local function releasePlayer(player: Player, st: State.Entry)
	dropConns(st)
	removePrompt(st)
	local humanoid = State.humanoidOf(player)
	if humanoid then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
		if st.downed then
			humanoid.Health = humanoid.MaxHealth
			humanoid.WalkSpeed = BASE_WALK
		end
	end
	player:SetAttribute("Downed", false)
	player:SetAttribute("BleedOutAt", nil)
	player:SetAttribute("UndoLeft", 0)
end

local function deactivate()
	if not State.active then
		return
	end
	State.active = false
	for player, st in State.entries do
		if player.Parent then
			releasePlayer(player, st)
		end
	end
	table.clear(State.entries)
	table.clear(fates)
	print("[SurvivalManager] Night over: normal health rules")
end

ServerComm.bus("PhaseChanged").Event:Connect(function(phaseId: number)
	if phaseId == GameConfig.Phase.NIGHT2 then
		activate()
	else
		deactivate()
		if phaseId == GameConfig.Phase.LOBBY then
			Turned.restoreAvatars()
		end
	end
end)

-- Bleed-out clock.
local sinceTick = 0
RunService.Heartbeat:Connect(function(dt: number)
	if not State.active then
		return
	end
	sinceTick += dt
	if sinceTick < TICK then
		return
	end
	sinceTick = 0
	local now = workspace:GetServerTimeNow()
	for player, st in State.entries do
		if st.downed then
			local reviver = st.reviver
			if reviver and not (reviver.Parent and State.isStanding(reviver)) then
				st.reviver = nil
				reviver = nil
				tellReviveState(player, st)
			end
			local at = player:GetAttribute("BleedOutAt")
			-- A revive in progress holds the last second open.
			if reviver == nil and (type(at) ~= "number" or now >= at) then
				turn(player, st)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Players
--------------------------------------------------------------------------------

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		setupCharacter(player, character, true)
	end)
	if State.active then
		initPlayer(player)
	end
end

for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	local st = State.entries[player]
	if st then
		if State.active then
			rememberFate(player, st)
		end
		dropConns(st)
		removePrompt(st)
		State.entries[player] = nil
	end
	for other, otherState in State.entries do
		if otherState.reviver == player then
			otherState.reviver = nil
			tellReviveState(other, otherState)
		end
	end
	-- PlayerRemoving fires while the leaver is still listed.
	task.defer(refreshSolo)
end)

--------------------------------------------------------------------------------
-- Turned swipes and pings (server/Survival)
--------------------------------------------------------------------------------

Turned.start({
	isActive = function(): boolean
		return State.active
	end,
	isTurned = State.isTurned,
	canBeHit = function(player: Player): boolean
		return State.isStanding(player) and not State.isHiding(player)
	end,
	damage = applyDamage,
})

Pings.start({
	isActive = function(): boolean
		return State.active
	end,
	isTurned = function(player: Player): boolean
		return State.isTurned(player) or player:GetAttribute("Turned") == true
	end,
})

-- ServerStorage.SurvivalManagerAPI, for other server scripts (Survival/Api).
Api.create({
	damage = applyDamage,
	isHiding = State.isHiding,
	isDowned = State.isDowned,
	isTurned = State.isTurned,
	humanCount = State.humanCount,
	getHealth = function(player: Player): number
		local humanoid = State.humanoidOf(player)
		return if humanoid and not State.isDowned(player) then humanoid.Health else 0
	end,
})

print("[SurvivalManager] Loaded, waiting for NIGHT2")
