--!strict
--------------------------------------------------------------------------------
-- NGMI/Hunt.luau
-- The sighted state machine every NGMI falls back to:
-- PATROL -> ALERT -> CHASE -> ATTACK, with RETREAT (deodorant) and LOST (no
-- sight) as interrupts. Merge Conflict and Bloom hunt with all of it; the
-- Crunch and the Loop borrow the patrol movement, the attack and the retreat.
--
-- Every attack is telegraphed: the NGMI winds up (clients animate it from the
-- AttackKind / AttackSeq attributes), strikes, and only lands the hit if the
-- target is still in reach a beat after the strike, so stepping back out of a
-- swing or sidestepping a lunge works. Timings come from GameConfig.NGMI and
-- NGMIAnimator reads the same numbers.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local Core = require(script.Parent:WaitForChild("Core"))
local Director = require(script.Parent:WaitForChild("Director"))

type Entity = Core.Entity
type Human = Core.Human

local Hunt = {}

local DETECTION_RANGE = GameConfig.NGMI.detectionRange
local ATTACK_RANGE = GameConfig.NGMI.attackRange
local STUN_DURATION = GameConfig.NGMI.stunDuration
local WINDUP: { [string]: number } = GameConfig.NGMI.attackWindup
local STRIKE_DRIVE: { [string]: number } = GameConfig.NGMI.attackStrike
local RECOVER: { [string]: number } = GameConfig.NGMI.attackRecover
local WHIFF_PENALTY = GameConfig.NGMI.attackWhiffPenalty
local STRIKE_SPEED: { [string]: number } = { swipe_l = 16, swipe_r = 16, lunge = 44 }
local HIT_REACH = 1.25 -- x ATTACK_RANGE, measured after the strike
local ATTACK_COOLDOWN = 1
local LUNGE_RANGE = 10 -- may leap in from this far while chasing
local LUNGE_CHANCE = 1.1 -- per second, when in lunge range
local RETREAT_DURATION = 5
local LOST_TIMEOUT = 8
local CHASE_MAX_DURATION = 14 -- then it breaks off even if still in sight
local SIGHT_GRACE = 1.5 -- seconds a chase survives without sight
local VISION_CONE_DOT = math.cos(math.rad(30))
local PROXIMITY_RANGE = 12 -- notices you whichever way it faces
local SEARCH_RADIUS = 9 -- how wide a lost NGMI casts about a hiding spot
local PATROL_PAUSE_MIN, PATROL_PAUSE_MAX = 2, 4
local PATH_RECALC = 1

Hunt.RETREAT_DURATION = RETREAT_DURATION

--------------------------------------------------------------------------------
-- Detection
--------------------------------------------------------------------------------

--- The nearest human this NGMI can see: inside PROXIMITY_RANGE whichever way
--- it faces, or inside the detection range and its 60 degree cone. Hidden
--- humans are never seen; the danger while hidden is an NGMI searching close
--- by (HeartbeatMinigame).
function Hunt.detect(e: Entity): Human?
	local eye = e.headPart.Position
	local look = e.rootPart.CFrame.LookVector
	local best: Human?, bestD = nil, math.huge
	for _, h in Core.humans do
		if h.hiding then
			continue
		end
		local delta = h.head.Position - eye
		local dist = delta.Magnitude
		if dist >= bestD or dist > DETECTION_RANGE then
			continue
		end
		local inCone = dist > 0.1 and look:Dot(delta.Unit) >= VISION_CONE_DOT
		if (dist <= PROXIMITY_RANGE or inCone) and Core.sees(eye, h.head.Position) then
			best, bestD = h, dist
		end
	end
	return best
end

--------------------------------------------------------------------------------
-- Patrol
--------------------------------------------------------------------------------

--- Walk to where the director wants this NGMI (a corridor post, or the human
--- it stalks) and shuffle about on arrival. No senses: callers decide what it
--- notices on the way.
function Hunt.patrolMove(e: Entity, dt: number)
	if e.pauseRemaining > 0 then
		e.pauseRemaining -= dt
		return
	end
	local goal, stalking = Director.goal(e.agent)
	if not goal then
		return
	end
	local pos = e.rootPart.Position
	local flat = Vector3.new(goal.X - pos.X, 0, goal.Z - pos.Z).Magnitude

	-- At the post: stand in the corridor, shuffling, turning now and then.
	if not stalking and flat <= Director.ARRIVE + (if e.loitering then Director.LOITER else 0) then
		e.loitering = true
		e.currentPath = nil
		local ang = math.random() * math.pi * 2
		local r = math.random() * Director.LOITER
		e.humanoid:MoveTo(goal + Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r))
		e.pauseRemaining = PATROL_PAUSE_MIN + math.random() * (PATROL_PAUSE_MAX - PATROL_PAUSE_MIN)
		return
	end
	e.loitering = false

	-- Wedged on furniture or a door frame: hop and re-path after a few
	-- seconds; still stuck well after that, with nobody close enough to see
	-- it, it is simply put on its post.
	if (pos - e.anchorPos).Magnitude > 2 then
		e.anchorPos = pos
		e.stillFor = 0
	else
		e.stillFor += dt
	end
	if e.stillFor > 4 and e.currentPath then
		e.humanoid.Jump = true
		e.currentPath = nil
	end
	if e.stillFor > 14 and not stalking then
		local watched = false
		for _, h in Core.humans do
			if
				h.level == e.agent.level
				and ((h.root.Position - pos).Magnitude < 70 or (h.root.Position - goal).Magnitude < 70)
			then
				watched = true
				break
			end
		end
		if not watched then
			e.model:PivotTo(CFrame.new(goal + Vector3.new(0, 1, 0)))
		end
		e.anchorPos = goal
		e.stillFor = 0
		return
	end

	-- Travelling. Stalkers re-path often since their goal moves; a goal that
	-- jumped re-paths at once.
	e.pathTimer += dt
	local moved = e.pathGoal == nil or ((e.pathGoal :: Vector3) - goal).Magnitude > 10
	if not e.currentPath or moved or e.pathTimer > (if stalking then 2.5 else 8) then
		e.pathTimer = 0
		Core.navigateTo(e, goal)
		return
	end
	Core.followPath(e, 3)
end

local function updatePatrol(e: Entity, dt: number)
	Core.mumble(e, dt)
	local seen = Hunt.detect(e)
	if seen then
		Core.transition(e, "ALERT", seen.player)
		Core.say(e, "...!", 1)
		return
	end
	Hunt.patrolMove(e, dt)
end

local function updateAlert(e: Entity, dt: number)
	e.stateTimer += dt
	if e.stateTimer >= 0.5 then
		if e.targetPlayer then
			Core.transition(e, "CHASE", e.targetPlayer)
			Core.say(e, Core.chaseLine(), 2)
		else
			Core.transition(e, "PATROL", nil)
		end
	end
end

--------------------------------------------------------------------------------
-- Chase
--------------------------------------------------------------------------------

local function updateChase(e: Entity, dt: number)
	local h = Core.humanOf(e.targetPlayer)
	if not h then
		Core.transition(e, "PATROL", nil)
		return
	end
	e.stateTimer += dt
	if e.stateTimer >= CHASE_MAX_DURATION then
		Core.say(e, "...lost the thread.", 1.5)
		Core.transition(e, "LOST", h.player)
		return
	end
	local targetPos = h.root.Position
	local dist = (e.rootPart.Position - targetPos).Magnitude
	if dist <= ATTACK_RANGE then
		Core.transition(e, "ATTACK", h.player)
		return
	end

	-- Clicker leap: from a few strides out, sometimes launch straight at them.
	local sight: boolean? = nil
	if dist <= LUNGE_RANGE and e.attackCooldown <= 0 and math.random() < LUNGE_CHANCE * dt then
		sight = Core.sees(e.headPart.Position, targetPos)
		if sight then
			Core.transition(e, "ATTACK", h.player)
			e.forceLunge = true
			return
		end
	end

	-- Ducked into a hiding spot: lost them (it searches nearby, see LOST).
	if h.hiding then
		Core.transition(e, "LOST", h.player)
		return
	end

	-- Sight is checked when the path is: a corner breaks the chase only after
	-- SIGHT_GRACE without them.
	e.pathTimer += dt
	if e.pathTimer >= PATH_RECALC then
		e.pathTimer = 0
		if sight == nil then
			sight = Core.sees(e.headPart.Position, h.head.Position)
		end
		if sight then
			e.blindFor = 0
		else
			e.blindFor += PATH_RECALC
			if e.blindFor >= SIGHT_GRACE then
				Core.transition(e, "LOST", h.player)
				return
			end
		end
		Core.navigateTo(e, targetPos)
		if math.random() < 0.3 then
			Core.say(e, Core.chaseLine(), 1.5)
		end
		return
	end
	Core.followPath(e, 2.5)
end

--------------------------------------------------------------------------------
-- Attack
--------------------------------------------------------------------------------

local function startAttack(e: Entity, dist: number)
	local kind: string
	if e.forceLunge or (dist > ATTACK_RANGE * 0.7 and math.random() < 0.5) then
		kind = "lunge"
	else
		kind = if math.random() < 0.5 then "swipe_l" else "swipe_r"
	end
	e.forceLunge = false
	e.attackKind = kind
	e.attackPhase = "windup"
	e.attackTimer = WINDUP[kind]
	e.attackSeq += 1
	e.model:SetAttribute("AttackKind", kind)
	e.model:SetAttribute("AttackSeq", e.attackSeq)
end

local function updateAttack(e: Entity, dt: number)
	local h = Core.humanOf(e.targetPlayer)
	if not h then
		Core.transition(e, "PATROL", nil)
		return
	end
	local targetPos = h.root.Position
	local toTarget = targetPos - e.rootPart.Position
	local dist = toTarget.Magnitude

	if e.attackPhase == "windup" then
		-- coiled, tracking the target, committed to the swing
		Core.face(e, targetPos)
		e.attackTimer -= dt
		if e.attackTimer <= 0 then
			e.attackPhase = "strike"
			e.attackTimer = STRIKE_DRIVE[e.attackKind]
			-- drive through the strike: a burst of speed toward where they are
			e.humanoid.WalkSpeed = STRIKE_SPEED[e.attackKind]
			e.humanoid:MoveTo(targetPos)
			if e.attackKind == "lunge" and dist > 0.1 then
				e.rootPart.AssemblyLinearVelocity = toTarget.Unit * STRIKE_SPEED.lunge + Vector3.new(0, 9, 0)
			end
		end
		return
	elseif e.attackPhase == "strike" then
		e.attackTimer -= dt
		if e.attackTimer <= 0 then
			e.humanoid.WalkSpeed = 0
			e.humanoid:MoveTo(e.rootPart.Position)
			e.attackPhase = "recover"
			e.attackTimer = RECOVER[e.attackKind]
			if dist <= ATTACK_RANGE * HIT_REACH and not h.hiding then
				Core.hurt(h, Core.DAMAGE, e.kind)
			else
				-- whiffed: clients play the stumble, and it stays open longer
				e.model:SetAttribute("AttackMissSeq", e.attackSeq)
				e.attackTimer += WHIFF_PENALTY
			end
		end
		return
	elseif e.attackPhase == "recover" then
		e.attackTimer -= dt
		if e.attackTimer <= 0 then
			e.attackPhase = nil
			e.attackCooldown = ATTACK_COOLDOWN
		end
		return
	end

	-- Between attacks: break off to chase if they got away.
	if dist > ATTACK_RANGE * 1.5 and not e.forceLunge then
		Core.transition(e, "CHASE", h.player)
		return
	end
	Core.face(e, targetPos)
	if e.attackCooldown <= 0 then
		startAttack(e, dist)
	end
end

--------------------------------------------------------------------------------
-- Stunned, retreat, lost
--------------------------------------------------------------------------------

local function updateStunned(e: Entity, dt: number)
	e.stateTimer += dt
	e.humanoid.WalkSpeed = 0
	e.humanoid:MoveTo(e.rootPart.Position)
	if e.stateTimer >= STUN_DURATION then
		Core.transition(e, "RETREAT", nil)
	end
end

local function updateRetreat(e: Entity, dt: number)
	-- On entry (and again when stateTimer is reset by another spray): run from
	-- the nearest player.
	if e.stateTimer == 0 then
		local pos = e.rootPart.Position
		local away, bestD = Vector3.new(0, 0, 1), math.huge
		for _, h in Core.humans do
			local delta = pos - h.root.Position
			local flat = Vector3.new(delta.X, 0, delta.Z)
			if flat.Magnitude < bestD and flat.Magnitude > 0.1 then
				bestD = flat.Magnitude
				away = flat.Unit
			end
		end
		Core.navigateTo(e, pos + away * 50)
	else
		Core.followPath(e, 3)
	end
	e.stateTimer += dt
	if e.stateTimer >= RETREAT_DURATION then
		Core.transition(e, "PATROL", nil)
	end
end

local function updateLost(e: Entity, dt: number)
	local first = e.stateTimer == 0
	e.stateTimer += dt

	local seen = Hunt.detect(e)
	if seen then
		if seen.player == e.targetPlayer then
			Core.transition(e, "CHASE", seen.player)
		else
			Core.transition(e, "ALERT", seen.player)
		end
		return
	end

	-- Head for where they were last. If they hid, cast about near where they
	-- vanished instead, slower, every couple of seconds: close enough to set
	-- off their heartbeat, not straight to the door.
	local h = Core.humanOf(e.targetPlayer)
	if h and h.hiding then
		e.humanoid.WalkSpeed = Core.PASSIVE_SPEED * 0.6
		e.pathTimer += dt
		if first or e.pathTimer > 2.2 then
			e.pathTimer = 0
			local a = math.random() * math.pi * 2
			local r = 4 + math.random() * (SEARCH_RADIUS - 4)
			e.humanoid:MoveTo(h.root.Position + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
		end
	elseif h and first then
		Core.navigateTo(e, h.root.Position)
	else
		Core.followPath(e, 3)
	end

	if e.stateTimer >= LOST_TIMEOUT then
		Core.transition(e, "PATROL", nil)
	end
end

--------------------------------------------------------------------------------
-- Dispatch
--------------------------------------------------------------------------------

Hunt.attack = updateAttack
Hunt.retreat = updateRetreat
Hunt.stunned = updateStunned

function Hunt.update(e: Entity, dt: number)
	local state = e.state
	if state == "PATROL" then
		updatePatrol(e, dt)
	elseif state == "ALERT" then
		updateAlert(e, dt)
	elseif state == "CHASE" then
		updateChase(e, dt)
	elseif state == "ATTACK" then
		updateAttack(e, dt)
	elseif state == "STUNNED" then
		updateStunned(e, dt)
	elseif state == "RETREAT" then
		updateRetreat(e, dt)
	else
		updateLost(e, dt)
	end
end

return Hunt
