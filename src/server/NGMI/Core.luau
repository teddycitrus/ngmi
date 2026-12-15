--!strict
--------------------------------------------------------------------------------
-- NGMI/Core.luau
-- What every NGMI type shares: the entity record and registry, who counts as
-- a human target, line of sight, the body builder, overhead lines, paths and
-- state transitions. NGMI/Hunt is the sighted state machine built on this;
-- Crunch, Merge, Loop and Bloom each add their one rule on top.
--
-- Model attributes the client reads (NGMIAnimator, NGMIVoice, ClosetGlow):
-- AIState, AttackKind, AttackSeq, AttackMissSeq, TargetUserId, NGMIStyle,
-- MutationProgress, and NGMIType (crunch, merge, loop, bloom).
--------------------------------------------------------------------------------

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Director = require(script.Parent:WaitForChild("Director"))

local Core = {}

export type AIState = "PATROL" | "ALERT" | "CHASE" | "ATTACK" | "STUNNED" | "RETREAT" | "LOST"

export type Human = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	hiding: boolean,
	level: number,
}

export type Entity = {
	model: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	headPart: BasePart,
	kind: string, -- crunch, merge, loop, bloom
	state: AIState,
	health: number, -- deodorant hits left before it is driven off
	targetPlayer: Player?,
	stateTimer: number,
	attackCooldown: number,
	pathTimer: number,
	pauseRemaining: number,
	label: TextLabel?,
	mumbleTimer: number,
	-- path following
	currentPath: Path?,
	pathWaypoints: { PathWaypoint },
	pathWaypointIndex: number,
	pathGoal: Vector3?,
	pathing: boolean, -- a ComputeAsync is in flight
	pathSeq: number,
	-- attack sequencing: nil when idle, else "windup" / "strike" / "recover"
	attackPhase: string?,
	attackKind: string,
	attackTimer: number,
	attackSeq: number,
	forceLunge: boolean,
	-- passive movement (NGMI/Director)
	agent: Director.Agent,
	loitering: boolean,
	anchorPos: Vector3,
	stillFor: number,
	blindFor: number, -- seconds a chase has gone without sight
	-- type rules
	goalPos: Vector3?, -- crunch: the latest noise; merge: the flank point
	heardAt: number,
	partner: Entity?, -- merge
	seenBy: Player?, -- merge: a human looking at it
	role: string?, -- merge: "decoy" or "flank"
	nextRush: number, -- loop
	rush: any?, -- loop: the rush in progress
}

Core.CHASE_SPEED = NightConfig.Monsters.chaseSpeed
Core.PASSIVE_SPEED = GameConfig.NGMI.passiveSpeed
Core.ATTACK_RANGE = GameConfig.NGMI.attackRange
Core.DAMAGE = GameConfig.NGMI.baseDamage
Core.SPRAY_HITS = 8 -- deodorant sprays to drive one off
Core.BUMP_RANGE = 6 -- a blind type attacks what comes this close
Core.TYPES = { "crunch", "merge", "loop", "bloom" }

Core.entities = {} :: { [Model]: Entity }
Core.humans = {} :: { Human }
Core.pending = 0 -- bodies still turning that already count as alive

local PlayerDamaged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PlayerDamaged") :: RemoteEvent
local BadgeManager = require(script.Parent.Parent:WaitForChild("BadgeManager"))

-- Overhead lines per type: the spec's mutters, so each type says its rule.
local MUTTERS: { [string]: { string } } = {
	crunch = { "Shh. Somebody's typing.", "I can hear you compiling.", "Keep it down. Keep it down." },
	merge = { "Accept theirs.", "Accept ours.", "We both changed the same line." },
	loop = { "Again.", "One more time.", "While true. While true." },
	bloom = { "Five more minutes.", "Just resting my eyes.", "Don't wake me up." },
}
local CHASE_LINES: { string } = {
	"Uncaught ReferenceError!",
	"SEGMENTATION FAULT!",
	"You're not making it out!",
	"Your code will never compile!",
	"NULL POINTER EXCEPTION!",
	"404: HOPE NOT FOUND!",
}
Core.STUN_TEXT = "*cough* *cough* Is that... hygiene?!"

--------------------------------------------------------------------------------
-- Humans
--------------------------------------------------------------------------------

--- Out of the fight: downed, turned, mid-cutscene or in the opening grace.
function Core.isSpared(player: Player): boolean
	return player:GetAttribute("Downed") == true
		or player:GetAttribute("Turned") == true
		or player:GetAttribute("NightEncounter") == true
		or player:GetAttribute("NightGrace") == true
end

--- Rebuild the list of humans an NGMI may notice. Once a frame.
function Core.refreshHumans()
	local list = Core.humans
	table.clear(list)
	for _, player in Players:GetPlayers() do
		if Core.isSpared(player) then
			continue
		end
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local head = char and char:FindFirstChild("Head")
		if char and hum and hum.Health > 0 and root and root:IsA("BasePart") and head and head:IsA("BasePart") then
			table.insert(list, {
				player = player,
				character = char,
				humanoid = hum,
				root = root,
				head = head,
				hiding = player:GetAttribute("Hiding") == true,
				level = Director.levelOf(root.Position.Y),
			})
		end
	end
end

function Core.humanOf(player: Player?): Human?
	if player then
		for _, h in Core.humans do
			if h.player == player then
				return h
			end
		end
	end
	return nil
end

--- Players still human (downed included), for the alive cap.
function Core.humanCount(): number
	local n = 0
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Turned") ~= true then
			n += 1
		end
	end
	return n
end

--- The nearest human in reach who is not hiding (flat distance, same storey).
function Core.bumped(e: Entity, reach: number): Human?
	local pos = e.rootPart.Position
	local best: Human?, bestD = nil, reach
	for _, h in Core.humans do
		if not h.hiding then
			local d = h.root.Position - pos
			local flat = Vector3.new(d.X, 0, d.Z).Magnitude
			if flat <= bestD and math.abs(d.Y) < 6 then
				best, bestD = h, flat
			end
		end
	end
	return best
end

--------------------------------------------------------------------------------
-- Line of sight
--------------------------------------------------------------------------------

local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.IgnoreWater = true
local losDirty = true

--- True when nothing but a player's own body stands between two points.
--- NGMIs never block each other.
function Core.sees(from: Vector3, to: Vector3): boolean
	local delta = to - from
	if delta.Magnitude < 0.1 then
		return true
	end
	if losDirty then
		local skip: { Instance } = {}
		for model in Core.entities do
			table.insert(skip, model)
		end
		losParams.FilterDescendantsInstances = skip
		losDirty = false
	end
	local hit = workspace:Raycast(from, delta, losParams)
	if not hit then
		return true
	end
	local owner = hit.Instance:FindFirstAncestorOfClass("Model")
	return owner ~= nil and Players:GetPlayerFromCharacter(owner) ~= nil
end

--------------------------------------------------------------------------------
-- Overhead lines
--------------------------------------------------------------------------------

function Core.say(e: Entity, text: string, duration: number)
	local label = e.label
	if not label then
		return
	end
	label.Text = text
	label.TextTransparency = 0
	task.delay(duration, function()
		if label.Parent and label.Text == text then
			label.TextTransparency = 1
			label.Text = ""
		end
	end)
end

function Core.mutterLine(kind: string): string
	local lines = MUTTERS[kind] or MUTTERS.crunch
	return lines[math.random(#lines)]
end

function Core.chaseLine(): string
	return CHASE_LINES[math.random(#CHASE_LINES)]
end

--- The type's mutter over its head, every few seconds while it is calm.
function Core.mumble(e: Entity, dt: number)
	e.mumbleTimer -= dt
	if e.mumbleTimer <= 0 then
		Core.say(e, Core.mutterLine(e.kind), 2.2)
		e.mumbleTimer = math.random(5, 10)
	end
end

--------------------------------------------------------------------------------
-- Paths
--------------------------------------------------------------------------------

--- Path to a point and start walking. The compute runs on its own thread;
--- `pathing` holds the entity's AI until it lands.
function Core.navigateTo(e: Entity, goal: Vector3)
	e.pathing = true
	e.pathSeq += 1
	e.pathGoal = goal
	local seq = e.pathSeq
	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2,
			AgentHeight = 7, -- the realistic bodies stand 5.7 to 6.7 studs
			AgentCanJump = true,
			AgentCanClimb = false,
		})
		local ok = pcall(function()
			path:ComputeAsync(e.rootPart.Position, goal)
		end)
		if e.pathSeq ~= seq then
			return
		end
		e.pathing = false
		if not e.model.Parent then
			return
		end
		if not ok or path.Status ~= Enum.PathStatus.Success then
			-- no route: walk straight at it for a moment before trying again
			e.currentPath = nil
			e.pauseRemaining = math.max(e.pauseRemaining, 0.6)
			e.humanoid:MoveTo(goal)
			return
		end
		local waypoints = path:GetWaypoints()
		e.currentPath = path
		e.pathWaypoints = waypoints
		e.pathWaypointIndex = 2 -- the first is where it stands
		local wp = waypoints[2]
		if wp then
			if wp.Action == Enum.PathWaypointAction.Jump then
				e.humanoid.Jump = true
			end
			e.humanoid:MoveTo(wp.Position)
		else
			e.humanoid:MoveTo(goal)
		end
	end)
end

--- Walk the current path: step to the next waypoint once the present one is
--- reached (flat distance: waypoints sit on the floor, the root rides above
--- it). Returns false when there is no path left to follow.
function Core.followPath(e: Entity, reach: number): boolean
	if not e.currentPath then
		return false
	end
	local wps = e.pathWaypoints
	local wp = wps[e.pathWaypointIndex]
	if not wp then
		e.currentPath = nil
		return false
	end
	local d = wp.Position - e.rootPart.Position
	if Vector3.new(d.X, 0, d.Z).Magnitude < reach and math.abs(d.Y) < 6 then
		e.pathWaypointIndex += 1
		local nextWp = wps[e.pathWaypointIndex]
		if not nextWp then
			e.currentPath = nil
			return false
		end
		if nextWp.Action == Enum.PathWaypointAction.Jump then
			e.humanoid.Jump = true
		end
		e.humanoid:MoveTo(nextWp.Position)
	end
	return true
end

function Core.halt(e: Entity)
	e.currentPath = nil
	e.humanoid:MoveTo(e.rootPart.Position)
end

function Core.face(e: Entity, point: Vector3)
	local pos = e.rootPart.Position
	local flat = Vector3.new(point.X - pos.X, 0, point.Z - pos.Z)
	if flat.Magnitude > 0.05 then
		e.rootPart.CFrame = CFrame.lookAt(pos, pos + flat)
	end
end

--------------------------------------------------------------------------------
-- States
--------------------------------------------------------------------------------

function Core.transition(e: Entity, state: AIState, target: Player?)
	e.state = state
	e.model:SetAttribute("AIState", state)
	e.stateTimer = 0
	e.blindFor = 0
	e.targetPlayer = target
	-- who it is after, for the client (ClosetGlow lights free closets for them)
	local hunting = state == "ALERT" or state == "CHASE" or state == "ATTACK" or state == "LOST"
	e.model:SetAttribute("TargetUserId", if hunting and target then target.UserId else nil)
	e.currentPath = nil
	if state ~= "ATTACK" then
		e.attackPhase = nil
		e.forceLunge = false
	end

	if state == "PATROL" then
		e.humanoid.WalkSpeed = Core.PASSIVE_SPEED
		e.targetPlayer = nil
		e.pauseRemaining = 0
		e.pathTimer = 0
	elseif state == "ALERT" or state == "ATTACK" or state == "STUNNED" then
		e.humanoid.WalkSpeed = 0
	elseif state == "CHASE" then
		e.humanoid.WalkSpeed = Core.CHASE_SPEED
		e.pathTimer = 1 -- path at once
	elseif state == "RETREAT" then
		e.humanoid.WalkSpeed = Core.CHASE_SPEED * 1.15
		e.targetPlayer = nil
	elseif state == "LOST" then
		e.humanoid.WalkSpeed = Core.PASSIVE_SPEED
	end
end

--- Hurt a human. Survival owns what 0 HP means (downed, then turned).
function Core.hurt(h: Human, damage: number, kind: string?)
	if Core.isSpared(h.player) or h.humanoid.Health <= 0 then
		return
	end
	-- the downed screen names what hit you and how to survive it next time
	h.player:SetAttribute("HitBy", kind)
	PlayerDamaged:FireClient(h.player, { damage = damage, source = "NGMI" })
	h.player:SetAttribute("DeathCause", "ngmi")
	h.humanoid:TakeDamage(damage)
	-- Survival pins a downed human at 1 HP (possibly on a deferred signal).
	if h.humanoid.Health <= 1 then
		BadgeManager.award(h.player, GameConfig.BADGES.deathByNGMI)
	end
end

--------------------------------------------------------------------------------
-- Registry (NGMI/Body builds and registers the bodies)
--------------------------------------------------------------------------------

function Core.register(e: Entity)
	Core.entities[e.model] = e
	losDirty = true
end

function Core.remove(e: Entity, poof: boolean?)
	if Core.entities[e.model] == e then
		Core.entities[e.model] = nil
		losDirty = true
	end
	e.pathSeq += 1
	if not e.model.Parent then
		return
	end
	if poof then
		local burst = Instance.new("Explosion")
		burst.Position = e.rootPart.Position
		burst.BlastRadius = 0
		burst.BlastPressure = 0
		burst.Parent = workspace
	end
	e.model:Destroy()
end

function Core.alive(e: Entity?): boolean
	return e ~= nil and Core.entities[e.model] == e and e.model.Parent ~= nil
end

function Core.count(kind: string?): number
	local n = 0
	for _, e in Core.entities do
		if not kind or e.kind == kind then
			n += 1
		end
	end
	return n
end

function Core.clear()
	for model, e in Core.entities do
		e.pathSeq += 1
		if model.Parent then
			model:Destroy()
		end
	end
	table.clear(Core.entities)
	Core.pending = 0
	losDirty = true
end

return Core
