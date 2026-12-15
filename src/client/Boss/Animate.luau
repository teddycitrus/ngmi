--!strict
--------------------------------------------------------------------------------
-- Boss/Animate.luau
-- Poses for the restroom monster. The server publishes State, StateT (server
-- time the state began), Dur and Arm on its model (server/Boss/PoopMonster,
-- Attacks); `target` turns those into the pose the body should be reaching
-- for right now, and `blend` eases the shown pose toward it. Wind-up states
-- are the telegraphs: raised fists before a slam, a cocked arm before a swipe,
-- a reared-back head before it spits.
--------------------------------------------------------------------------------

local Body = require(script.Parent:WaitForChild("Body"))

local Animate = {}

type Pose = Body.Pose

local REST_L = Vector3.new(-4.4, 3.6, -1.2)
local REST_R = Vector3.new(4.4, 3.6, -1.2)

local function smooth(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

local function mirror(v: Vector3): Vector3
	return Vector3.new(-v.X, v.Y, v.Z)
end

local function pose(rise: number, lean: number, mouth: number, right: Vector3, left: Vector3?): Pose
	return {
		rise = rise,
		lean = lean,
		twist = 0,
		mouth = mouth,
		shake = 0,
		handR = right,
		handL = left or mirror(right),
	}
end

function Animate.hidden(): Pose
	return pose(0, 0, 0, Vector3.new(2, 0.9, 0))
end

--- How fast the shown pose chases the target, per second. Strikes snap.
function Animate.rate(state: string): number
	if state == "swipeStrike" or state == "slamImpact" then
		return 30
	elseif state == "spitFire" or state == "flush" then
		return 18
	end
	return 9
end

--- True while the body should be drawn at all.
function Animate.visible(state: string): boolean
	return state ~= "dormant" and state ~= "dead" and state ~= ""
end

--- The pose a state calls for `t` seconds in. `clock` is a free-running time
--- for idle motion; `arm` is "L" or "R" for swipes.
function Animate.target(state: string, t: number, dur: number, arm: string, clock: number): Pose
	local p = if dur > 0 then math.clamp(t / dur, 0, 1) else 0
	local side = if arm == "L" then -1 else 1

	if state == "idle" then
		local bob = math.sin(clock * 1.7) * 0.35
		local out = pose(1, 0.1 + math.sin(clock * 0.9) * 0.04, 0.15, REST_R + Vector3.new(0, bob, 0))
		out.twist = math.sin(clock * 0.6) * 0.08
		return out
	elseif state == "emerge" then
		-- grows out of the floor, then throws its arms up and roars
		local up = smooth(p / 0.5)
		local roar = smooth((p - 0.35) / 0.2) * (1 - smooth((p - 0.85) / 0.15))
		local out = pose(up, -0.3 * roar, 0.2 + 0.8 * roar, REST_R:Lerp(Vector3.new(5, 11.5, -0.5), roar))
		out.shake = 0.15 * roar
		return out
	elseif state == "submerge" then
		return pose(1 - smooth(p), 0.3, 0.1, REST_R:Lerp(Vector3.new(3, 1, 0), p))
	elseif state == "rage" then
		local out = pose(1, -0.25, 1, Vector3.new(7.5, 8.5, 0.5))
		out.shake = 0.3
		return out
	elseif state == "swipeWind" then
		local cocked = Vector3.new(side * 7, 8.5, 3.5)
		local out = pose(1, 0.05, 0.4, if side > 0 then cocked else REST_R, if side < 0 then cocked else REST_L)
		out.twist = -side * 0.55 * smooth(p * 1.5)
		return out
	elseif state == "swipeStrike" then
		-- the fist sweeps from its own side across the front
		local q = smooth(t / 0.24)
		local a = math.rad(side * (115 - 190 * q))
		local fist = Vector3.new(math.sin(a) * 8.6, 4.2, -math.cos(a) * 8.6)
		local out = pose(1, 0.3, 0.7, if side > 0 then fist else REST_R, if side < 0 then fist else REST_L)
		out.twist = -side * (0.55 - 1.15 * q)
		return out
	elseif state == "slamWind" then
		local out = pose(1, -0.4 * smooth(p * 2), 0.6, Vector3.new(2.8, 13.5, 0.8))
		out.shake = 0.08
		return out
	elseif state == "slamImpact" then
		local out = pose(1, 0.8, 0.3, Vector3.new(2.6, 0.9, -6.4))
		out.shake = if t < 0.3 then 0.35 else 0
		return out
	elseif state == "spitWind" then
		return pose(1, -0.45 * smooth(p * 1.6), 0.1, Vector3.new(4.8, 4.5, 1.2))
	elseif state == "spitFire" then
		-- one lunge of the head per glob (0.2 s apart)
		local pulse = math.abs(math.sin(t * math.pi / 0.2))
		return pose(1, 0.25 + 0.2 * pulse, 1, Vector3.new(5.2, 3.2, -0.5))
	elseif state == "vortexWind" then
		return pose(1, -0.2, 0.8, Vector3.new(7.5, 9, 0))
	elseif state == "vortex" then
		local a = clock * 5
		local hand = Vector3.new(math.cos(a) * 6.8, 7, math.sin(a) * 6.8)
		local out = pose(0.85, 0.1, 0.6, hand, -hand + Vector3.new(0, 14, 0))
		out.twist = (clock * 2.4) % (math.pi * 2)
		return out
	elseif state == "flush" then
		local out = pose(1, -0.3, 1, Vector3.new(3, 13, 0))
		out.shake = 0.25
		return out
	elseif state == "summon" then
		local out = pose(1, 0.5, 1, Vector3.new(5, 3, -3))
		out.shake = 0.1
		return out
	elseif state == "stagger" then
		-- slumped on its fists, core open
		local out = pose(0.92, 0.85, 0.5, Vector3.new(4.6, 0.9, -4.2))
		out.twist = math.sin(clock * 3) * 0.12
		return out
	elseif state == "dying" then
		local flail = math.sin(clock * 14) * 3
		local out = pose(1 - 0.8 * smooth(p), -0.2, 1, Vector3.new(6, 6 + flail, 0), Vector3.new(-6, 6 - flail, 0))
		out.shake = 0.45
		return out
	end
	return Animate.hidden()
end

--- Ease `shown` toward `goal` in place.
function Animate.blend(shown: Pose, goal: Pose, dt: number, rate: number)
	local k = 1 - math.exp(-rate * dt)
	shown.rise += (goal.rise - shown.rise) * k
	shown.lean += (goal.lean - shown.lean) * k
	shown.mouth += (goal.mouth - shown.mouth) * k
	shown.shake = goal.shake
	shown.handL = shown.handL:Lerp(goal.handL, k)
	shown.handR = shown.handR:Lerp(goal.handR, k)
	-- the vortex spins the torso; take the short way round everywhere else
	local d = (goal.twist - shown.twist + math.pi) % (math.pi * 2) - math.pi
	shown.twist += d * k
end

return Animate
