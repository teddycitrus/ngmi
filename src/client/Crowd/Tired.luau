--!strict
--------------------------------------------------------------------------------
-- Crowd/Tired.luau
-- Gestures a seated crowd member drops into now and then, rarer by day and
-- more often as the night wears on (docs/reference-art-animation.md section
-- 4): leaning back with the hands behind the head, chin on a hand, rubbing
-- the eyes, a big overhead stretch, a neck roll. Can holders sip instead.
-- Each lasts a few seconds and eases in and out over the pose underneath.
--
-- The arms are solved to hand goals fixed to the head or torso, so a solve is
-- shared by every rig of the same body build (Body.sig), and runs as a
-- Solver job the first time it is wanted. Until it lands the gesture waits.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local SeatPosture = require(Shared:WaitForChild("SeatPosture"))
local Body = require(script.Parent:WaitForChild("Body"))
local Solver = require(script.Parent:WaitForChild("Solver"))

type Entry = Body.Entry
type Pose = RigPose.Pose
type Frames = { [string]: CFrame }
type GoalFn = (f: Frames, d: Body.Dims, rig: RigPose.Rig) -> SeatPosture.Goal

local V = Vector3.new
local ZERO = Vector3.zero
local TAU = math.pi * 2

type Def = {
	waist: number?, -- waist pitch held during the gesture (absolute); nil keeps it
	neck: Vector3?, -- neck held during the gesture (absolute); nil keeps it
	seedS: Vector3,
	seedE: number,
	right: GoalFn?, -- nil: no arms
	mirror: boolean?, -- the left arm mirrors the right
	dur: { number }, -- seconds, min and max
	fadeIn: number,
	fadeOut: number,
}

local DEFS: { [string]: Def } = {}

-- leaned back, fingers laced behind the head, elbows wide
DEFS.behindHead = {
	waist = -12,
	neck = V(-6, 0, 0),
	seedS = V(115, 0, 60),
	seedE = -135,
	mirror = true,
	dur = { 3, 8 },
	fadeIn = 0.9,
	fadeOut = 0.9,
	right = function(f, d, rig)
		local h, t = f.Head, f.UpperTorso
		local hand = h * V(d.head.X * 0.22, d.head.Y * 0.05, d.head.Z * 0.5 + d.hand.X * 0.5 + 0.03)
		return {
			hand = hand,
			elbow = Solver.elbowFor(f, rig, "r", hand, t:VectorToWorldSpace(V(1, 0.35, -0.25).Unit)),
			elbowW = 0.4,
			palm = h:VectorToWorldSpace(V(0, 0, -1)),
			fingers = h:VectorToWorldSpace(V(-1, 0.3, 0).Unit),
		}
	end,
}

-- chin propped on the right fist, head tipped into it, elbow down in front
DEFS.chin = {
	waist = 16,
	neck = V(6, 0, -8),
	seedS = V(70, 0, -14),
	seedE = -120,
	dur = { 3, 7 },
	fadeIn = 0.8,
	fadeOut = 0.8,
	right = function(f, d, rig)
		local h, t = f.Head, f.UpperTorso
		local hand = h * V(0.05, -d.head.Y * 0.5 - d.hand.Y * 0.25, -d.head.Z * 0.3)
		return {
			hand = hand,
			elbow = Solver.elbowFor(f, rig, "r", hand, t:VectorToWorldSpace(V(0.15, -1, -0.25).Unit)),
			elbowW = 0.3,
		}
	end,
}

-- rubbing both eyes with the heels of the hands, head bowed
DEFS.rubEyes = {
	waist = 8,
	neck = V(20, 0, 0),
	seedS = V(75, 0, -25),
	seedE = -135,
	mirror = true,
	dur = { 1.5, 3 },
	fadeIn = 0.6,
	fadeOut = 0.7,
	right = function(f, d, rig)
		local h, t = f.Head, f.UpperTorso
		local hand = h * V(d.head.X * 0.17, d.head.Y * 0.1, -(d.head.Z * 0.5 + d.hand.X * 0.5 + 0.02))
		return {
			hand = hand,
			elbow = Solver.elbowFor(f, rig, "r", hand, t:VectorToWorldSpace(V(0.35, -1, -0.3).Unit)),
			elbowW = 0.3,
			palm = h:VectorToWorldSpace(V(0, 0, 1)),
			fingers = h:VectorToWorldSpace(V(-0.25, 1, 0).Unit),
		}
	end,
}

-- both arms straight up overhead, back arched, head tipped back
DEFS.stretch = {
	waist = -10,
	neck = V(-15, 0, 0),
	seedS = V(165, 0, 12),
	seedE = -12,
	mirror = true,
	dur = { 2, 3.2 },
	fadeIn = 0.8,
	fadeOut = 0.9,
	right = function(f, d, rig)
		local t = f.UpperTorso
		local shoulder = (t * rig.base.rS).Position
		local reach = Solver.armLength(rig, "r", d.hand.Y) - 0.1
		return {
			hand = shoulder + t:VectorToWorldSpace(V(0.15, 1, -0.12).Unit) * reach,
			palm = t:VectorToWorldSpace(V(-1, 0, 0)),
			fingers = t:VectorToWorldSpace(V(0, 1, 0)),
		}
	end,
}

-- a slow roll of the head, arms untouched
DEFS.neckRoll = {
	seedS = ZERO,
	seedE = 0,
	dur = { 2.2, 2.8 },
	fadeIn = 0.4,
	fadeOut = 0.4,
}

-- a sip from the can in the right hand, head tipped back
DEFS.sip = {
	waist = 2,
	neck = V(-14, 0, 0),
	seedS = V(55, 0, -15),
	seedE = -140,
	dur = { 2.4, 3 },
	fadeIn = 0.55,
	fadeOut = 0.6,
	right = function(f, d, rig)
		local h, t = f.Head, f.UpperTorso
		local hand = h * V(d.head.X * 0.05, -d.head.Y * 0.3, -(d.head.Z * 0.5 + 0.2))
		return {
			hand = hand,
			elbow = Solver.elbowFor(f, rig, "r", hand, t:VectorToWorldSpace(V(0.6, -1, -0.1).Unit)),
			elbowW = 0.3,
			palm = t:VectorToWorldSpace(V(-0.5, 0, 0.85).Unit),
			fingers = t:VectorToWorldSpace(V(-0.85, 0, -0.5).Unit),
		}
	end,
}

-- mid-sentence: the right hand up in front, palm open (Lounge's speakers)
DEFS.talk = {
	seedS = V(36, 0, -16),
	seedE = -85,
	dur = { 0, 0 },
	fadeIn = 1,
	fadeOut = 1,
	right = function(f, d)
		local t = f.UpperTorso
		return {
			hand = t * V(d.torso.X * 0.55, -d.torso.Y * 0.25, -(d.torso.Z / 2 + 0.9)),
			palm = t:VectorToWorldSpace(V(-0.3, 0.6, -0.7).Unit),
		}
	end,
}

local ARMS_R = { "rS", "rE", "rW" }
local ARMS = { "rS", "rE", "rW", "lS", "lE", "lW" }
local NO_ARMS: Pose = table.freeze({})

local Tired = {}

-- 0 fresh .. 1 exhausted; CrowdAnimator sets it from the phase and game clock
Tired.fatigue = 0.3

-- body signature -> gesture -> solved arms (false while the job runs)
local cache: { [string]: { [string]: Pose | false } } = {}

local function solve(e: Entry, def: Def): Pose
	local rig = e.rig :: RigPose.Rig
	local d = e.dims :: Body.Dims
	local f = SeatPosture.frames(rig, { waist = V(def.waist or 0, 0, 0), neck = def.neck or ZERO })
	local t = f.UpperTorso
	local pose: Pose = {}
	local goal = (def.right :: GoalFn)(f, d, rig)
	pose.rS, pose.rE, pose.rW = Solver.reach(rig, "r", t, goal, def.seedS, def.seedE)
	if def.mirror then
		local seedL = V(def.seedS.X, -def.seedS.Y, -def.seedS.Z)
		pose.lS, pose.lE, pose.lW = Solver.reach(rig, "l", t, SeatPosture.mirror(goal), seedL, def.seedE)
	end
	return pose
end

--- The solved arms for `name` on this body, or nil while they are pending
--- (the first ask queues the solve). Gestures without arms return {}.
function Tired.pose(e: Entry, name: string): Pose?
	local def = DEFS[name]
	if not def then
		return nil
	end
	if not def.right then
		return NO_ARMS
	end
	local byName = cache[e.sig]
	if not byName then
		byName = {}
		cache[e.sig] = byName
	end
	local p = byName[name]
	if p then
		return p
	end
	if p == nil and e.rig and e.dims then
		byName[name] = false
		local store = byName
		Solver.enqueue(function()
			store[name] = solve(e, def)
		end)
	end
	return nil
end

local function pick(e: Entry): string
	local style = e.style
	if style == "can" then
		return if math.random() < 0.8 then "sip" else "neckRoll"
	end
	if style == "phone" then
		return if math.random() < 0.6 then "neckRoll" else "stretch"
	end
	local f = Tired.fatigue
	local chin = e.desk and style ~= "chin" and style ~= "headHands"
	local w1 = 3 -- behindHead
	local w2 = if chin then 2 * (0.5 + f) else 0
	local w3 = 2 * (0.5 + f) -- rubEyes
	local w4 = 2 -- stretch
	local w5 = 2 -- neckRoll
	local r = math.random() * (w1 + w2 + w3 + w4 + w5)
	if r < w1 then
		return "behindHead"
	end
	r -= w1
	if r < w2 then
		return "chin"
	end
	r -= w2
	if r < w3 then
		return "rubEyes"
	end
	r -= w3
	return if r < w4 then "stretch" else "neckRoll"
end

--- Seconds until this rig's next gesture.
local function gap(e: Entry): number
	if e.style == "can" then
		return 30 + math.random() * 60
	end
	local mean = 80 - 55 * Tired.fatigue
	return mean * (0.5 + math.random())
end

function Tired.eligible(e: Entry): boolean
	return e.kind == "seat" and e.style ~= "asleep" and e.style ~= "dozing"
end

--- Schedule the first gesture somewhere in the coming gap, so a room that
--- comes into view doesn't all start at once.
function Tired.init(e: Entry, now: number)
	if Tired.eligible(e) then
		e.gNext = now + gap(e) * math.random()
	end
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

--- Start, run and end gestures. Sets e.gw (0..1), the gesture's weight.
--- `busy` holds off new ones (a speaker mid-sentence).
function Tired.update(e: Entry, now: number, busy: boolean)
	local name = e.gName
	if name then
		local def = DEFS[name]
		if now >= e.g1 then
			e.gName = nil
			e.gw = 0
			e.gNext = now + gap(e)
			return
		end
		e.gw = smooth(math.min((now - e.g0) / def.fadeIn, (e.g1 - now) / def.fadeOut))
		return
	end
	e.gw = 0
	if now < e.gNext or busy then
		return
	end
	local want = pick(e)
	if Tired.pose(e, want) then
		local def = DEFS[want]
		e.gName = want
		e.g0 = now
		e.g1 = now + def.dur[1] + math.random() * (def.dur[2] - def.dur[1])
	else
		e.gNext = now + 1 + math.random() * 2 -- solving; try again shortly
	end
end

--- Blend the running gesture into e.out (after the layers underneath).
function Tired.apply(e: Entry, now: number)
	local name = e.gName
	local w = e.gw
	if not name or w <= 0 then
		return
	end
	local def = DEFS[name]
	local out = e.out
	local pose = Tired.pose(e, name)
	if pose then
		for _, key in ARMS do
			local g = pose[key]
			if g and out[key] then
				out[key] = (out[key] :: Vector3):Lerp(g, w)
			end
		end
	end
	if def.waist then
		local cur = out.waist or ZERO
		out.waist = cur:Lerp(V(def.waist, cur.Y, cur.Z), w)
	end
	if def.neck then
		-- the neck is an offset from the style's own
		out.neck = (out.neck or ZERO):Lerp(def.neck - e.baseNeck, w)
	end

	local u = now - e.g0
	local span = math.max(e.g1 - e.g0, 0.1)
	if name == "rubEyes" then
		local j = 5 * math.sin(now * TAU * 3) * w
		out.rW = (out.rW or ZERO) + V(0, 0, j)
		out.lW = (out.lW or ZERO) + V(0, 0, -j)
		out.neck = (out.neck :: Vector3) + V(1.5 * math.sin(now * TAU * 1.5) * w, 0, 0)
	elseif name == "neckRoll" then
		local a = TAU * math.clamp(u / span, 0, 1)
		local s = math.sin(a)
		out.neck = (out.neck or ZERO) + V(8 * (1 - math.cos(2 * a)) * 0.5, 30 * s * 0.6, 20 * s) * w
		out.waist = (out.waist or ZERO) + V(0, 0, -3 * s * w)
	elseif name == "stretch" then
		-- the reach peaks in the middle
		local peak = math.sin(math.pi * math.clamp(u / span, 0, 1))
		out.waist = (out.waist or ZERO) + V(-4 * peak * w, 0, 0)
		out.rS = (out.rS or ZERO) + V(4 * peak * w, 0, 0)
		out.lS = (out.lS or ZERO) + V(4 * peak * w, 0, 0)
	elseif name == "behindHead" then
		out.waist = (out.waist or ZERO) + V(1.5 * math.sin(now * 0.9 + e.seed) * w, 0, 0)
	elseif name == "sip" then
		-- tip the can up while it is at the mouth
		local tip = math.clamp((u - def.fadeIn) / 0.4, 0, 1) * math.clamp((e.g1 - now - def.fadeOut) / 0.3, 0, 1)
		out.neck = (out.neck :: Vector3) + V(-5 * tip, 0, 0)
		out.rS = (out.rS or ZERO) + V(5 * tip, 0, 0)
	end
end

--- Blend Lounge's speaking arm (talk) into e.out with weight `w`.
function Tired.applyTalk(e: Entry, w: number)
	if w <= 0.001 then
		return
	end
	local pose = Tired.pose(e, "talk")
	if not pose then
		return
	end
	local out = e.out
	for _, key in ARMS_R do
		local g = pose[key]
		if g and out[key] then
			out[key] = (out[key] :: Vector3):Lerp(g, w)
		end
	end
end

return Tired
