--!strict
--------------------------------------------------------------------------------
-- NGMI/Loop.luau
-- Infinite Loop (glitch style). Every loopIntervalMin..Max seconds it picks a
-- stretch of a central corridor with a human in it, glitches to one end, and
-- the ceiling lights along that stretch flicker for loopFlickerSeconds
-- (client LoopFlicker, with a buzz, so a dark corridor still gets a warning).
-- Then it rushes the stretch end to end. Every human still standing in the
-- corridor as it passes is hit; anyone who stepped through a door, into a
-- cross hall, or is hiding, is not.
--
-- Between rushes it idles on its corridor post and only attacks what walks
-- into it.
--
-- Counter: when the lights flicker (or the buzz starts), leave the corridor.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Net = require(Shared:WaitForChild("Net"))
local Core = require(script.Parent:WaitForChild("Core"))
local Hunt = require(script.Parent:WaitForChild("Hunt"))

type Entity = Core.Entity
type Human = Core.Human

local Loop = {}

local CFG = NightConfig.Monsters
-- The central corridor (Venue/Layout: Z +-9, elevators at X -148, stair
-- shaft from X 130), cut into three stretches a floor.
local CORR_X0, CORR_X1 = -146, 128
local STRETCHES = 3
local STRETCH = (CORR_X1 - CORR_X0) / STRETCHES
local CORR_HALF = 8.25 -- inside this |Z| you are in the corridor, not a doorway
local LEVEL_H = 18
local RUSH_SPEED = 60
local RUSH_DAMAGE = Core.DAMAGE * 2
local HIT_REACH = 4 -- studs either side of it along the corridor
local RETRY = 6 -- seconds before looking again when no corridor has a human

local flickerRemote = Net.remote("LoopFlicker")

type Rush = {
	level: number,
	from: number,
	to: number,
	phase: string, -- "flicker" then "run"
	t: number,
	lastX: number,
	hit: { [Player]: boolean },
}

local function inCorridor(h: Human): boolean
	local p = h.root.Position
	return not h.hiding and math.abs(p.Z) <= CORR_HALF and p.X >= CORR_X0 and p.X <= CORR_X1
end

local function schedule(e: Entity)
	e.nextRush = os.clock() + CFG.loopIntervalMin + math.random() * (CFG.loopIntervalMax - CFG.loopIntervalMin)
end

--- First rush comes a little sooner than the interval, so the type's rule
--- shows up early.
function Loop.onSpawn(e: Entity)
	e.nextRush = os.clock() + CFG.loopIntervalMin * 0.5
end

local function begin(e: Entity): boolean
	local standing: { Human } = {}
	for _, h in Core.humans do
		if inCorridor(h) then
			table.insert(standing, h)
		end
	end
	if #standing == 0 then
		return false
	end
	local h = standing[math.random(#standing)]
	local x = h.root.Position.X
	local i = math.clamp(math.floor((x - CORR_X0) / STRETCH), 0, STRETCHES - 1)
	local lo = CORR_X0 + i * STRETCH
	local hi = lo + STRETCH
	-- start from the end further from them: the longer warning
	local from, to = lo, hi
	if math.abs(x - lo) < math.abs(x - hi) then
		from, to = hi, lo
	end
	local y = h.level * LEVEL_H + 3.5
	local rush: Rush = { level = h.level, from = from, to = to, phase = "flicker", t = 0, lastX = from, hit = {} }
	e.rush = rush
	e.agent.level = h.level
	e.currentPath = nil
	e.pathSeq += 1 -- drop any path still being computed
	e.pathing = false
	e.model:PivotTo(CFrame.lookAt(Vector3.new(from, y, 0), Vector3.new(to, y, 0)))
	e.rootPart.AssemblyLinearVelocity = Vector3.zero
	Core.transition(e, "ALERT", nil)
	Core.say(e, "One more time.", CFG.loopFlickerSeconds)
	flickerRemote:FireAllClients(h.level, lo, hi, CFG.loopFlickerSeconds)
	return true
end

local function finish(e: Entity)
	e.rush = nil
	schedule(e)
	if e.state ~= "RETREAT" and e.state ~= "STUNNED" then
		Core.transition(e, "PATROL", nil)
	end
end

local function run(e: Entity, rush: Rush, dt: number)
	rush.t += dt
	local y = rush.level * LEVEL_H + 3.5
	if rush.phase == "flicker" then
		e.humanoid.WalkSpeed = 0
		if rush.t >= CFG.loopFlickerSeconds then
			rush.phase = "run"
			rush.t = 0
			Core.transition(e, "CHASE", nil)
			e.humanoid.WalkSpeed = RUSH_SPEED
			e.humanoid:MoveTo(Vector3.new(rush.to, y, 0))
			e.attackSeq += 1
			e.model:SetAttribute("AttackKind", "lunge")
			e.model:SetAttribute("AttackSeq", e.attackSeq)
			Core.say(e, "While true. While true.", 1.5)
		end
		return
	end

	local x = e.rootPart.Position.X
	local lo, hi = math.min(rush.lastX, x) - HIT_REACH, math.max(rush.lastX, x) + HIT_REACH
	rush.lastX = x
	for _, h in Core.humans do
		if not rush.hit[h.player] and h.level == rush.level and inCorridor(h) then
			local hx = h.root.Position.X
			if hx >= lo and hx <= hi then
				rush.hit[h.player] = true
				Core.hurt(h, RUSH_DAMAGE, "loop")
			end
		end
	end

	local length = math.abs(rush.to - rush.from)
	if math.abs(x - rush.to) < 4 or rush.t > length / RUSH_SPEED + 1.5 then
		finish(e)
	elseif e.humanoid.WalkSpeed ~= RUSH_SPEED then
		e.humanoid.WalkSpeed = RUSH_SPEED
		e.humanoid:MoveTo(Vector3.new(rush.to, y, 0))
	end
end

function Loop.update(e: Entity, dt: number): boolean
	local state = e.state
	local rush = e.rush :: Rush?
	if state == "STUNNED" or state == "RETREAT" then
		if rush then
			e.rush = nil
			schedule(e)
		end
		return false
	end
	if rush then
		run(e, rush, dt)
		return true
	end
	if state == "ATTACK" then
		Hunt.attack(e, dt)
		if e.state == "CHASE" then
			Core.transition(e, "PATROL", nil) -- it does not give chase
		end
		return true
	end
	if state ~= "PATROL" then
		Core.transition(e, "PATROL", nil)
		return true
	end

	local now = os.clock()
	if now >= e.nextRush then
		if begin(e) then
			return true
		end
		e.nextRush = now + RETRY
	end
	local h = Core.bumped(e, Core.BUMP_RANGE)
	if h then
		Core.transition(e, "ATTACK", h.player)
		return true
	end
	Core.mumble(e, dt)
	Hunt.patrolMove(e, dt)
	return true
end

return Loop
