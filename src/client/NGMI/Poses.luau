--!strict
--------------------------------------------------------------------------------
-- NGMI/Poses.luau
-- The rig record NGMIAnimator keeps per NGMI, and the shared pose pieces it
-- layers: the attack stance, the sprint, tremor, the clicker head rattle, and
-- the constant screech / flinch / cower poses. Procedural pieces add into a
-- pose buffer (NGMI/Buf) so a frame allocates nothing. All angles are RigPose
-- degrees, written the intuitive way (RigPose flips the inverted axes):
--   waist/root X+ leans forward, neck X+ nods down, Y+ turns left, Z+ tilts left
--   rS/lS X+ raises the arm forward, rS Z+ / lS Z- swings it out sideways,
--         Y on an arm held out sideways swings it forward (rS Y+) or back
--   rE/lE X- flexes the elbow, rH/lH X- swings the thigh forward, rK/lK X+ bends
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local NGMIVoice = require(script.Parent.Parent:WaitForChild("NGMIVoice"))
local Buf = require(script.Parent:WaitForChild("Buf"))

type Pose = RigPose.Pose
local V = Vector3.new
local noise = RigPose.noise

--- How a style moves when it is not attacking (NGMI/Motion holds the data).
export type Profile = {
	asym: number, -- gait dwell on the bad (right) leg, 0 .. 0.5
	limp: number, -- knee lock, hip hike and lean over the bad leg, 0 .. 1
	deadArm: string, -- "curl" (right arm against the chest), "left", "both", "none"
	pantHz: number,
	pantDeg: number, -- 0 = no breathing at all
	still: boolean, -- the tremor dies when it stands: dead stillness
	gazeMax: number, -- head yaw limit in degrees; past 90 is over-rotation
	gazeRate: number, -- head follow sharpness
	gazeSnap: number, -- degrees of error before the head jumps; 0 tracks smoothly
	tiltGap: { number }, -- seconds between head-tilt snaps (min, max)
	stepGap: { number }, -- seconds between stutter-step freezes (min, max)
	popGap: number, -- seconds between hyperextension pops; 0 = never
	chaseArms: string, -- "trail", "reach" or "flail"
	crawl: boolean, -- drops to all fours when its mutation is far enough along
}

--- A crawler's body-fitted crawl base and pounce keys (NGMI/Crawl).
export type CrawlKit = {
	base: Pose,
	hit: { Buf.Key },
	miss: { Buf.Key },
	len: number,
	missLen: number,
	coilAt: number,
	strikeAt: number,
	contactAt: number,
	holdTo: number,
}

export type Rig = {
	model: Model,
	root: BasePart,
	rig: RigPose.Rig,
	style: NGMIMutation.Style,
	prof: Profile,
	voice: NGMIVoice.Voice?,
	pose: Pose, -- the frame's buffer
	twist: Pose, -- style twist at the current progress (refreshed, not per frame)
	seed: number,
	acc: number, -- seconds since the last update (reduced-rate updates)
	progress: number, -- MutationProgress
	intensity: number, -- 0.25 .. 1 from MutationProgress
	nextRefresh: number,
	lookPart: BasePart?, -- the head it stares at
	headY: number, -- its own head height above the root
	gazeYaw: number,
	gazePitch: number,
	gazeW: number,
	gazeSnapping: boolean,
	head: Vector3, -- random snapped head angle when nobody is near
	nextSnap: number,
	tiltAt: number,
	tiltHold: number,
	tiltDeg: number,
	nextTilt: number,
	gait: number,
	stepFreezeUntil: number,
	stepBurstUntil: number,
	nextStep: number,
	armLag: number,
	armVel: number,
	lastSpeed: number,
	twitchAt: number,
	nextTwitch: number,
	popAt: number,
	nextPop: number,
	nextStumble: number,
	stumbleAt: number,
	stutterUntil: number,
	nextStutter: number,
	freezing: boolean,
	lastApply: number,
	rattleAt: number,
	state: string?,
	stateAt: number,
	attackKind: string?,
	attackAt: number,
	missed: boolean,
	pounce: boolean,
	flinchAt: number,
	crawl: number,
	kit: CrawlKit?,
}

local Poses = {}

Poses.RATTLE_LENGTH = 0.42

--- A fresh record for a rig that has just been fitted (NGMIFit.armsIn).
function Poses.newRig(
	model: Model,
	root: BasePart,
	poser: RigPose.Rig,
	style: NGMIMutation.Style,
	prof: Profile,
	voice: NGMIVoice.Voice?,
	rng: Random
): Rig
	local head = model:FindFirstChild("Head")
	local now = os.clock()
	return {
		model = model,
		root = root,
		rig = poser,
		style = style,
		prof = prof,
		voice = voice,
		pose = Buf.new(),
		twist = NGMIMutation.twistOf(model),
		seed = rng:NextNumber(0, 1000),
		acc = 0,
		progress = 1,
		intensity = 1,
		nextRefresh = 0,
		lookPart = nil,
		headY = if head and head:IsA("BasePart") then head.Position.Y - root.Position.Y else 1.5,
		gazeYaw = 0,
		gazePitch = 0,
		gazeW = 0,
		gazeSnapping = false,
		head = Vector3.zero,
		nextSnap = now,
		tiltAt = -10,
		tiltHold = 0,
		tiltDeg = 0,
		nextTilt = now + rng:NextNumber(1, 4),
		gait = rng:NextNumber(0, math.pi * 2),
		stepFreezeUntil = 0,
		stepBurstUntil = 0,
		nextStep = now + rng:NextNumber(1, 3),
		armLag = 0,
		armVel = 0,
		lastSpeed = 0,
		twitchAt = -10,
		nextTwitch = now + rng:NextNumber(0.5, 2),
		popAt = -10,
		nextPop = now + rng:NextNumber(1, 3),
		nextStumble = now,
		stumbleAt = -10,
		stutterUntil = 0,
		nextStutter = now,
		freezing = false,
		lastApply = 0,
		rattleAt = -10,
		state = model:GetAttribute("AIState") :: string?,
		stateAt = now,
		attackKind = nil,
		attackAt = -10,
		missed = false,
		pounce = false,
		flinchAt = -10,
		crawl = 0,
		kit = nil,
	}
end

--- Noise shake on the spine, head and arms, added into out.
function Poses.tremor(out: Pose, r: Rig, t: number, deg: number, hz: number)
	if deg <= 0 then
		return
	end
	local seed, th = r.seed, t * hz
	out.waist += V(noise(seed, 1, th), noise(seed, 2, th), noise(seed, 3, th)) * (deg * 0.4)
	out.neck += V(noise(seed, 4, th), noise(seed, 5, th), noise(seed, 6, th)) * deg
	out.rS += V(noise(seed, 7, th), 0, noise(seed, 8, th)) * deg
	out.lS += V(noise(seed, 9, th), 0, noise(seed, 10, th)) * deg
	out.rE += V(noise(seed, 11, th) * deg, 0, 0)
	out.lE += V(noise(seed, 12, th) * deg, 0, 0)
end

--- The clicker head rattle, `t` seconds into a burst.
function Poses.rattle(t: number): Vector3
	local env = Buf.window(t, Poses.RATTLE_LENGTH)
	return V(math.sin(t * 55) * 8, math.sin(t * 71) * 30, math.sin(t * 63) * 18) * env
end

-- Coiled crouch between strikes; attacks start and end on it.
Poses.STANCE = {
	rH = V(-26, 0, 8),
	lH = V(-18, 0, -8),
	rK = V(34, 0, 0),
	lK = V(28, 0, 0),
	waist = V(30, 0, 0),
	rS = V(64, 0, 34),
	lS = V(58, 0, -30),
	rE = V(-52, 0, 0),
	lE = V(-46, 0, 0),
	neck = V(-26, 0, 0),
	rootPos = V(0, -0.5, 0),
} :: Pose

--- The stance with its slow sway, added into out.
function Poses.stance(out: Pose, t: number)
	Buf.add(out, Poses.STANCE, 1)
	local sway = math.sin(t * 3.1)
	out.waist += V(0, 10 * sway, 6 * sway)
	out.neck += V(0, -8 * sway, 0)
	out.rootPos += V(0.25 * sway, 0, 0)
end

--- Bent-double sprint legs and spine (arms come from the style), into out.
function Poses.sprintBody(out: Pose, r: Rig, k: number, t: number, w: number)
	local g = r.gait
	local s, c = math.sin(g), math.cos(g)
	out.rH += V(-52 * s * k, 0, 4) * w
	out.lH += V(52 * s * k, 0, -4) * w
	out.rK += V((20 + 62 * math.max(0, c)) * k * w, 0, 0)
	out.lK += V((20 + 62 * math.max(0, -c)) * k * w, 0, 0)
	out.waist += V(38 + 6 * math.abs(s), 10 * s, 0) * w
	out.neck += V(-30, 6 * noise(r.seed, 20, t * 3), 8 * noise(r.seed, 21, t * 2.4)) * w
	out.rootPos += V(0, -0.35 + 0.22 * math.abs(c), 0) * w
end

--- Arms flailing out to the sides (the original clicker sprint), into out.
function Poses.flailArms(out: Pose, r: Rig, t: number, w: number)
	local g = r.gait
	out.rS += V(40 + 62 * math.sin(g + 0.4), 0, 34 + 14 * math.sin(t * 9)) * w
	out.lS += V(40 - 62 * math.sin(g + 0.4), 0, -34 - 14 * math.sin(t * 8)) * w
	out.rE += V(-36 * w, 0, 0)
	out.lE += V(-48 * w, 0, 0)
end

Poses.SCREECH = {
	waist = V(-16, 0, 0),
	neck = V(-46, 0, 0),
	rS = V(-26, 0, 46),
	lS = V(-26, 0, -46),
	rE = V(-30, 0, 0),
	lE = V(-30, 0, 0),
	rH = V(-10, 0, 6),
	lH = V(-10, 0, -6),
	rK = V(14, 0, 0),
	lK = V(14, 0, 0),
} :: Pose

Poses.FLINCH = {
	waist = V(-26, 0, 8),
	neck = V(-36, 18, 0),
	rS = V(132, 0, -26),
	lS = V(124, 0, 22),
	rE = V(-118, 0, 0),
	lE = V(-112, 0, 0),
	rK = V(24, 0, 0),
	lK = V(30, 0, 0),
	rootPos = V(0, -0.2, 0.5),
} :: Pose

-- Arms up over the face, running.
Poses.COWER = {
	rS = V(126, 0, -24),
	lS = V(120, 0, 20),
	rE = V(-116, 0, 0),
	lE = V(-110, 0, 0),
	neck = V(14, 0, 0),
} :: Pose

return Poses
