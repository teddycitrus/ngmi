--!strict
--------------------------------------------------------------------------------
-- Crowd/Solver.luau
-- Arm solves for CrowdAnimator, spread across frames. The search is
-- Shared.SeatPosture's (same cost, limits and seeds, so arms settle the same
-- way), written here as coroutine jobs that yield whenever the frame's budget
-- runs out: one solve can take several milliseconds, and a lab full of
-- typists coming into view would otherwise hitch.
--
-- Solves run in root space through the rig's rest frames. Gestures whose
-- goals are fixed to the torso or head are solved once per body build (see
-- Tired) and shared by every rig cloned from it.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local SeatPosture = require(Shared:WaitForChild("SeatPosture"))

local V = Vector3.new
local ZERO = Vector3.zero
local jointAngles = RigPose.jointAngles

local Solver = {}

local deadline = math.huge

--- Yield the job when the frame's budget is spent; resumed next frame.
local function pause()
	if os.clock() > deadline then
		coroutine.yield()
	end
end

-- At rest the palm faces the thigh (-X right, +X left), fingers down.
local PALM = { r = V(-1, 0, 0), l = V(1, 0, 0) }
local FINGERS = V(0, -1, 0)

local function chain(
	rig: RigPose.Rig,
	side: string,
	torso: CFrame,
	s: Vector3,
	e: Vector3,
	w: Vector3
): (CFrame, Vector3)
	local kS, kE, kW = side .. "S", side .. "E", side .. "W"
	local upper = torso * rig.base[kS] * jointAngles(kS, s) * rig.far[kS]:Inverse()
	local elbowAt = upper * rig.base[kE]
	local lower = elbowAt * jointAngles(kE, e) * rig.far[kE]:Inverse()
	local hand = lower * rig.base[kW] * jointAngles(kW, w) * rig.far[kW]:Inverse()
	return hand, elbowAt.Position
end

local function search(q: { number }, lo: { number }, hi: { number }, cost: ({ number }) -> number)
	local best = cost(q)
	local step = 8
	local iter = 0
	while step >= 0.25 and iter < 300 do
		iter += 1
		pause()
		local improved = false
		for i = 1, #q do
			for sign = 1, -1, -2 do
				local old = q[i]
				q[i] = math.clamp(old + step * sign, lo[i], hi[i])
				local c = cost(q)
				if c < best - 1e-7 then
					best = c
					improved = true
				else
					q[i] = old
				end
			end
		end
		if not improved then
			step /= 2
		end
	end
end

local REG = 2e-5 -- stud^2 per degree^2 off the seed
local LO = { -60, -90, -95, -150 }
local HI = { 170, 90, 95, 0 }
local WLO = { -80, -80, -80 }
local WHI = { 80, 80, 80 }

--- Shoulder, elbow and wrist angles that put `side`'s hand on `goal`, with
--- `torso` the UpperTorso frame in the goal's space. Call from a job.
function Solver.reach(
	rig: RigPose.Rig,
	side: string,
	torso: CFrame,
	goal: SeatPosture.Goal,
	seedS: Vector3,
	seedE: number
): (Vector3, Vector3, Vector3)
	local kS, kE, kW = side .. "S", side .. "E", side .. "W"
	if not (rig.base[kS] and rig.base[kE] and rig.base[kW]) then
		return seedS, V(seedE, 0, 0), ZERO
	end
	local w = ZERO
	local q = { seedS.X, seedS.Y, seedS.Z, seedE }
	local function armCost(p: { number }): number
		local hand, elbow = chain(rig, side, torso, V(p[1], p[2], p[3]), V(p[4], 0, 0), w)
		local c = (hand.Position - goal.hand).Magnitude ^ 2
		if goal.elbow then
			c += (goal.elbowW or 0.3) * (elbow - goal.elbow).Magnitude ^ 2
		end
		local r = (p[1] - seedS.X) ^ 2 + (p[2] - seedS.Y) ^ 2 + (p[3] - seedS.Z) ^ 2 + (p[4] - seedE) ^ 2
		return c + r * REG
	end
	search(q, LO, HI, armCost)

	local palm, fingers = goal.palm, goal.fingers
	if palm or fingers then
		-- turn the hand, then let the arm take up the shift that caused
		local wq = { 0, 0, 0 }
		search(wq, WLO, WHI, function(p: { number }): number
			local hand = chain(rig, side, torso, V(q[1], q[2], q[3]), V(q[4], 0, 0), V(p[1], p[2], p[3]))
			local c = (p[1] ^ 2 + p[2] ^ 2 + p[3] ^ 2) * 2e-6
			if palm then
				c += 1 - hand:VectorToWorldSpace(PALM[side]):Dot(palm)
			end
			if fingers then
				c += 1 - hand:VectorToWorldSpace(FINGERS):Dot(fingers)
			end
			return c
		end)
		w = V(wq[1], wq[2], wq[3])
		search(q, LO, HI, armCost)
	end
	return V(q[1], q[2], q[3]), V(q[4], 0, 0), w
end

--- Where the elbow goes for the hand to reach `hand`, bending toward `bend`:
--- two-link geometry on this arm's own segment lengths (as Talk/Gestures).
function Solver.elbowFor(f: { [string]: CFrame }, rig: RigPose.Rig, side: string, hand: Vector3, bend: Vector3): Vector3
	local kS, kE, kW = side .. "S", side .. "E", side .. "W"
	local shoulder = (f.UpperTorso * rig.base[kS]).Position
	local upper = (rig.base[kE].Position - rig.far[kS].Position).Magnitude
	local fore = (rig.base[kW].Position - rig.far[kE].Position).Magnitude
	local span = hand - shoulder
	local dist = math.clamp(span.Magnitude, 0.05, upper + fore - 0.01)
	local u = span.Unit
	local along = (upper * upper - fore * fore + dist * dist) / (2 * dist)
	local out = math.sqrt(math.max(upper * upper - along * along, 0))
	local perp = bend - u * bend:Dot(u)
	perp = if perp.Magnitude > 1e-3 then perp.Unit else V(0, -1, 0)
	return shoulder + u * along + perp * out
end

--- Full reach of `side`'s arm, shoulder joint to the middle of the hand.
function Solver.armLength(rig: RigPose.Rig, side: string, handLength: number): number
	local kS, kE, kW = side .. "S", side .. "E", side .. "W"
	local upper = (rig.base[kE].Position - rig.far[kS].Position).Magnitude
	local fore = (rig.base[kW].Position - rig.far[kE].Position).Magnitude
	return upper + fore + handLength * 0.5
end

--------------------------------------------------------------------------------
-- Jobs
--------------------------------------------------------------------------------

local jobs: { thread } = {}

function Solver.enqueue(fn: () -> ())
	table.insert(jobs, coroutine.create(fn))
end

function Solver.pending(): number
	return #jobs
end

--- Run queued jobs for up to `budget` seconds.
function Solver.step(budget: number)
	local start = os.clock()
	deadline = start + budget
	while jobs[1] do
		local co = jobs[1]
		local ok, err = coroutine.resume(co)
		if not ok then
			warn("[CrowdAnimator] solve failed: " .. tostring(err))
		end
		if coroutine.status(co) == "dead" then
			table.remove(jobs, 1)
		else
			break -- it yielded: the budget is spent
		end
		if os.clock() > deadline then
			break
		end
	end
	deadline = math.huge
end

return Solver
