--!strict
--------------------------------------------------------------------------------
-- NGMI/Crunch.luau
-- The Crunch (bloated style). It is blind: it never uses sight. It hears the
-- Noise bus (sprinting, typos, the rubber duck, alarms, screams), walks fast
-- to the latest noise in earshot, searches there for a few seconds, and
-- attacks whatever it bumps into on the way.
--
-- Counter: walk, do not sprint; keep out of arm's reach; throw a duck or make
-- a noise somewhere else to pull it off a teammate.
--------------------------------------------------------------------------------

local Core = require(script.Parent:WaitForChild("Core"))
local Hunt = require(script.Parent:WaitForChild("Hunt"))

type Entity = Core.Entity

local Crunch = {}

local ARRIVE = 4 -- studs from the noise that counts as there
local SEARCH_SECONDS = 5 -- casting about where the noise was
local SEARCH_RADIUS = 7
local FLOOR_WEIGHT = 2 -- a noise on another storey sounds this much further
local REPATH = 1

local function earshot(e: Entity, pos: Vector3, radius: number): boolean
	local d = pos - e.rootPart.Position
	return Vector3.new(d.X, d.Y * FLOOR_WEIGHT, d.Z).Magnitude <= radius
end

--- A noise went off. Every Crunch in earshot turns to the latest one.
function Crunch.hear(pos: Vector3, radius: number, source: Player?, _kind: string)
	if source and source:GetAttribute("Turned") == true then
		return
	end
	local now = os.clock()
	for _, e in Core.entities do
		if e.kind ~= "crunch" or e.state == "STUNNED" or e.state == "RETREAT" then
			continue
		end
		if earshot(e, pos, radius) then
			e.goalPos = pos
			e.heardAt = now
		end
	end
end

local function bump(e: Entity): boolean
	local h = Core.bumped(e, Core.BUMP_RANGE)
	if h then
		e.goalPos = nil
		Core.transition(e, "ATTACK", h.player)
		return true
	end
	return false
end

function Crunch.update(e: Entity, dt: number): boolean
	local state = e.state
	if state == "STUNNED" or state == "RETREAT" then
		return false
	end
	if state == "ATTACK" then
		-- Hunt runs the swing. When the target slips out of reach Hunt would
		-- chase by sight; the Crunch only knows where they just were.
		local target = Core.humanOf(e.targetPlayer)
		local last = if target then target.root.Position else e.rootPart.Position
		Hunt.attack(e, dt)
		if e.state == "CHASE" or e.state == "PATROL" then
			e.goalPos = last
			e.heardAt = os.clock()
			Core.transition(e, "CHASE", nil)
		end
		return true
	end

	if bump(e) then
		return true
	end

	if state == "PATROL" or state == "ALERT" then
		if e.goalPos then
			Core.transition(e, "CHASE", nil)
			Core.say(e, "I can hear you compiling.", 2)
			return true
		end
		Core.mumble(e, dt)
		Hunt.patrolMove(e, dt)
		return true
	end

	local goal = e.goalPos
	if state == "CHASE" then
		if not goal then
			Core.transition(e, "PATROL", nil)
			return true
		end
		local pos = e.rootPart.Position
		if Vector3.new(goal.X - pos.X, 0, goal.Z - pos.Z).Magnitude <= ARRIVE and math.abs(goal.Y - pos.Y) < 8 then
			e.pathGoal = goal -- LOST compares later noises against this one
			Core.transition(e, "LOST", nil)
			return true
		end
		e.pathTimer += dt
		local moved = e.pathGoal == nil or ((e.pathGoal :: Vector3) - goal).Magnitude > 3
		if e.pathTimer >= REPATH and (moved or not e.currentPath) then
			e.pathTimer = 0
			Core.navigateTo(e, goal)
			return true
		end
		Core.followPath(e, 2.5)
		-- nothing new for a long while and still not there: give up
		if os.clock() - e.heardAt > 20 then
			e.goalPos = nil
			Core.transition(e, "PATROL", nil)
		end
		return true
	end

	-- LOST: at the noise, feeling about for whoever made it.
	if goal and e.pathGoal and (goal - e.pathGoal).Magnitude > 3 then
		Core.transition(e, "CHASE", nil) -- a fresh noise
		return true
	end
	e.stateTimer += dt
	e.pathTimer += dt
	if goal and e.pathTimer > 1.6 then
		e.pathTimer = 0
		local a = math.random() * math.pi * 2
		local r = 2 + math.random() * (SEARCH_RADIUS - 2)
		e.humanoid:MoveTo(goal + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
	end
	if e.stateTimer >= SEARCH_SECONDS or not goal then
		e.goalPos = nil
		Core.transition(e, "PATROL", nil)
	end
	return true
end

return Crunch
