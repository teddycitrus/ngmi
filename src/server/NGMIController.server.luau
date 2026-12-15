--!strict
--------------------------------------------------------------------------------
-- NGMIController.server.luau
-- The night's monsters. NGMIs are sleep-deprived hackers who turned after
-- saying "I'm not gonna make it"; four named types hunt the building during
-- NIGHT2, each with one rule a player can learn (NightConfig.Monsters):
--
--   The Crunch      blind; hunts the Noise bus                  NGMI/Crunch
--   Merge Conflict  a pair; look at one, the other flanks you   NGMI/Merge
--   Infinite Loop   flickers a corridor, then rushes it         NGMI/Loop
--   Bloom           sleeping husks; sprint or light wakes them  NGMI/Bloom
--
-- This script is the wiring: the night's lifecycle, the one Heartbeat loop,
-- the buses and the deodorant remote. NGMI/Core holds the shared entity code,
-- NGMI/Hunt the sighted state machine, NGMI/Spawner the alive cap and types,
-- NGMI/Director the corridor posts, NGMI/FirstTurn the midnight turn, and
-- Night/Noise the sprint noise.
--
-- Nothing spawns until workspace NightReleased (midnight). NGMIs never target
-- or damage a player who is Downed or Turned. Floors whose servers are
-- secured no longer repel NGMIs (the alive cap is for the whole building
-- now); the spawner only prefers other floors.
--
-- Buses heard: PhaseChanged, Noise, FirstTurn, WeaponUsed.
-- Remotes: DeodorantSpray (in), NGMIStunned, PlayerDamaged, LoopFlicker (out).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))
local RigFactory = require(script.Parent:WaitForChild("RigFactory"))
local Noise = require(script.Parent:WaitForChild("Night"):WaitForChild("Noise"))
local NGMI = script.Parent:WaitForChild("NGMI")
local Core = require(NGMI:WaitForChild("Core"))
local Hunt = require(NGMI:WaitForChild("Hunt"))
local Director = require(NGMI:WaitForChild("Director"))
local Spawner = require(NGMI:WaitForChild("Spawner"))
local FirstTurn = require(NGMI:WaitForChild("FirstTurn"))
local Crunch = require(NGMI:WaitForChild("Crunch"))
local Merge = require(NGMI:WaitForChild("Merge"))
local Loop = require(NGMI:WaitForChild("Loop"))
local Bloom = require(NGMI:WaitForChild("Bloom"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local DeodorantSpray = Remotes:WaitForChild("DeodorantSpray") :: RemoteEvent
local NGMIStunned = Remotes:WaitForChild("NGMIStunned") :: RemoteEvent

local PHASE_NIGHT2 = GameConfig.Phase.NIGHT2
-- seconds into the phase without NightReleased: the evening runs first, so
-- only well past the scheduled midnight
local RELEASE_FAILSAFE = NightConfig.Clock.coldOpen + 60
local SLOW_TICK = 1 -- director posts, spawner
local RULE_TICK = 0.25 -- merge roles, husks

-- Each type's rule runs first and says whether it handled the frame; the
-- sighted machine takes whatever is left. Bloom hunts with Hunt alone.
local RULES: { [string]: (Core.Entity, number) -> boolean } = {
	crunch = Crunch.update,
	merge = Merge.update,
	loop = Loop.update,
}

local active = false
local released = false
local releasedAt = 0
local heartbeat: RBXScriptConnection? = nil
local firstTurned = false

--------------------------------------------------------------------------------
-- The loop
--------------------------------------------------------------------------------

local function updateEntity(e: Core.Entity, dt: number)
	if not e.model.Parent then
		Core.remove(e)
		return
	end
	if e.pathing then
		return
	end
	if e.attackCooldown > 0 then
		e.attackCooldown -= dt
	end
	local rule = RULES[e.kind]
	if rule and rule(e, dt) then
		return
	end
	Hunt.update(e, dt)
end

local function start()
	if active then
		return
	end
	active = true
	released = false
	firstTurned = false
	local startedAt = os.clock()
	local slow, fast = 0, 0
	heartbeat = RunService.Heartbeat:Connect(function(dt: number)
		if not released then
			if not (workspace:GetAttribute("NightReleased") == true or os.clock() - startedAt > RELEASE_FAILSAFE) then
				return
			end
			released = true
			releasedAt = os.clock()
			Spawner.begin()
		end
		Core.refreshHumans()

		slow += dt
		if slow >= SLOW_TICK then
			slow = 0
			local agents = {}
			for _, e in Core.entities do
				table.insert(agents, e.agent)
			end
			Director.update(agents, os.clock() - releasedAt)
			Spawner.tick()
		end
		fast += dt
		if fast >= RULE_TICK then
			Merge.tick()
			Bloom.tick(fast, Spawner.activeTypes().bloom == true)
			fast = 0
		end

		for _, e in Core.entities do
			updateEntity(e, dt)
		end
	end)
	print("[NGMIController] Night started; waiting for midnight")
end

local function stop()
	if not active then
		return
	end
	active = false
	released = false
	if heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
	FirstTurn.reset()
	Bloom.reset()
	Core.clear()
	print("[NGMIController] Night over; all NGMIs removed")
end

ServerComm.bus("PhaseChanged").Event:Connect(function(phase: number)
	if phase == PHASE_NIGHT2 then
		start()
	else
		stop()
	end
end)

--------------------------------------------------------------------------------
-- Buses
--------------------------------------------------------------------------------

Noise.start(function(): boolean
	return active and released
end)

Noise.bus().Event:Connect(function(pos: any, radius: any, source: any, kind: any)
	if not (active and released) or typeof(pos) ~= "Vector3" or typeof(radius) ~= "number" then
		return
	end
	local who = if typeof(source) == "Instance" and source:IsA("Player") then source else nil
	Crunch.hear(pos, radius, who, if typeof(kind) == "string" then kind else "noise")
end)

-- Midnight: the hacker beside a player turns into the night's first Crunch.
-- It comes for the spot the player stood on when it finished turning.
ServerComm.bus("FirstTurn").Event:Connect(function(hrp: any)
	if not active or firstTurned or typeof(hrp) ~= "Instance" or not hrp:IsA("BasePart") then
		return
	end
	firstTurned = true
	FirstTurn.run(hrp, function(e: Core.Entity?)
		if e and hrp.Parent then
			e.goalPos = hrp.Position
			e.heardAt = os.clock()
		end
	end)
end)

--------------------------------------------------------------------------------
-- Deodorant
--------------------------------------------------------------------------------

-- Weapon uses InventoryManager has confirmed (item, ammo and its use cooldown
-- checked), waiting for the user's client to report what it hit. Each
-- confirmed use allows exactly one DeodorantSpray hit, inside
-- SPRAY_CLAIM_WINDOW seconds and within that weapon's reach (HANDOFF 3.7).
type ConfirmedUse = { at: number, reach: number }
local confirmedSprays: { [Player]: ConfirmedUse } = {}
local SPRAY_CLAIM_WINDOW = 2
-- Reach from the user's root to the NGMI's root. Client targeting looks 22
-- studs out (VFXManager); the slack covers the NGMI moving during the round
-- trip. Melee (chair leg, plunger) only connects up close.
local WEAPON_REACH: { [string]: number } = { spray = 30, melee = 12 }

ServerComm.bus("WeaponUsed").Event:Connect(function(player: any, _itemId: any, kind: any)
	local reach = if typeof(kind) == "string" then WEAPON_REACH[kind] else nil
	if reach and typeof(player) == "Instance" and player:IsA("Player") then
		confirmedSprays[player] = { at = os.clock(), reach = reach }
	end
end)

-- The client only picks the target; the hit counts only against a use the
-- server confirmed, once per use, and only within that weapon's reach.
DeodorantSpray.OnServerEvent:Connect(function(player: Player, target: any)
	if not active then
		return
	end
	local use = confirmedSprays[player]
	if not use or os.clock() - use.at > SPRAY_CLAIM_WINDOW then
		return
	end
	if typeof(target) ~= "Instance" or not target:IsA("Model") then
		return
	end
	local e = Core.entities[target]
	if not e or player:GetAttribute("Downed") == true or player:GetAttribute("Turned") == true then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) or (root.Position - e.rootPart.Position).Magnitude > use.reach then
		return
	end
	confirmedSprays[player] = nil

	e.health -= 1
	NGMIStunned:FireAllClients(target, player)
	if e.kind == "merge" then
		Merge.onSprayed(e)
	end
	if e.health <= 0 then
		-- driven off for good
		Core.remove(e, true)
		Spawner.onDrivenOff()
		return
	end
	-- recoil and flee from the sprayer
	e.role = nil
	e.goalPos = nil
	if e.state ~= "RETREAT" then
		Core.transition(e, "RETREAT", nil)
	else
		e.stateTimer = 0 -- hit again while fleeing: pick a new way out
	end
	Core.say(e, Core.STUN_TEXT, 1.5)
end)

Players.PlayerRemoving:Connect(function(player: Player)
	confirmedSprays[player] = nil
end)

--------------------------------------------------------------------------------
-- Cutscene bodies
--------------------------------------------------------------------------------

-- A blank NGMI body for client cutscenes to turn when no real NGMI exists yet
-- (Cutscene/Encounter), so theirs is a pure style too. Plus one dressed
-- hacker per crowd look for the night transition's cast, so that scene never
-- depends on who happens to be in the venue (and never turns a named NPC).
task.spawn(function()
	local base = RigFactory.createBase()
	base.Name = "NGMIBase"
	base.Parent = ReplicatedStorage
	local cast = Instance.new("Folder")
	cast.Name = "CutsceneCast"
	for i, m in RigFactory.createCast() do
		m.Name = "Cast" .. i
		m.Parent = cast
	end
	cast.Parent = ReplicatedStorage
end)

print("[NGMIController] Loaded; waiting for NIGHT2")
