--!strict
--------------------------------------------------------------------------------
-- NGMI/Motion.luau
-- Non-human locomotion and idle reads, per style (docs/reference-art-
-- animation.md section 3, "Creepy idle and locomotion"):
--   gaze        the head tracks the nearest player (or the one it hunts)
--               whatever the body is doing, and may over-rotate past 90
--   tilt snap   roll 25-40 in 0.06 s, held 0.6-2 s, released over 0.4 s
--   stutter     the legs freeze 0.1-0.3 s mid-stride, then burst at 1.6x
--   limp        the bad (right) leg dwells longer in stance with the knee
--               locked, the hip hikes on its swing and the toe drags
--   dead arm    one arm hangs on a lagging spring; the other twitches
--   breathing   fast shallow panting, or none at all (dead stillness)
--   pops        a one-frame hyperextension of elbows, knees and neck
-- Everything scales with r.intensity (MutationProgress), so a fresh NGMI is
-- only a little wrong and a fully turned one is very wrong. All layers add
-- into the frame's pose buffer; nothing here allocates per frame.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local Buf = require(script.Parent:WaitForChild("Buf"))
local Poses = require(script.Parent:WaitForChild("Poses"))

type Pose = RigPose.Pose
type Rig = Poses.Rig
type Profile = Poses.Profile

local V = Vector3.new
local TAU = math.pi * 2
local rng = Random.new()

local GAZE_RANGE = 45 -- studs: stares at a player this close
local GAZE_FULL = 25 -- full stare inside this
local TILT_SNAP = 0.06
local TILT_RELEASE = 0.4

-- bloated   heavy and hurt: a limp, the right arm curled dead, panting
-- splitter  upright and wrong: both arms hang dead, no breath, dead still
--           when it stops, the head slowly turning round past its shoulder
-- bloom     a heavy dragging limp, the left arm dead, wet slow breaths, a
--           head that trails a beat behind; crawls once far enough gone
-- glitch    mechanical: the head snaps to you instantly and nearly all the
--           way round, constant stutter-steps, hyperextension pops
local PROFILES: { [string]: Profile } = {
	bloated = {
		asym = 0.35,
		limp = 0.7,
		deadArm = "curl",
		pantHz = 2.2,
		pantDeg = 2.2,
		still = false,
		gazeMax = 110,
		gazeRate = 22,
		gazeSnap = 14,
		tiltGap = { 4, 9 },
		stepGap = { 3, 6 },
		popGap = 0,
		chaseArms = "trail",
		crawl = false,
	},
	splitter = {
		asym = 0.15,
		limp = 0.3,
		deadArm = "both",
		pantHz = 0,
		pantDeg = 0,
		still = true,
		gazeMax = 150,
		gazeRate = 2.2,
		gazeSnap = 0,
		tiltGap = { 2.5, 6 },
		stepGap = { 1, 3 },
		popGap = 0,
		chaseArms = "reach",
		crawl = false,
	},
	bloom = {
		asym = 0.45,
		limp = 1,
		deadArm = "left",
		pantHz = 1,
		pantDeg = 3,
		still = false,
		gazeMax = 90,
		gazeRate = 4,
		gazeSnap = 0,
		tiltGap = { 5, 10 },
		stepGap = { 2, 5 },
		popGap = 0,
		chaseArms = "trail",
		crawl = true,
	},
	glitch = {
		asym = 0.25,
		limp = 0.4,
		deadArm = "none",
		pantHz = 0,
		pantDeg = 0,
		still = false,
		gazeMax = 170,
		gazeRate = 60,
		gazeSnap = 8,
		tiltGap = { 1.5, 4 },
		stepGap = { 1, 2 },
		popGap = 2.5,
		chaseArms = "flail",
		crawl = false,
	},
}

local Motion = {}

function Motion.profile(key: string): Profile
	return PROFILES[key] or PROFILES.bloated
end

--- Slow-changing inputs, a couple of times a second: mutation progress, the
--- twist it implies, and the head to stare at (the hunted player, else the
--- nearest visible one in range).
function Motion.refresh(r: Rig, now: number, heads: { BasePart })
	r.nextRefresh = now + rng:NextNumber(0.4, 0.6)
	local model = r.model
	local p = model:GetAttribute("MutationProgress")
	r.progress = if typeof(p) == "number" then p else 1
	r.intensity = 0.25 + 0.75 * math.clamp((r.progress - 0.3) / 0.7, 0, 1)
	r.twist = NGMIMutation.twistOf(model)

	local best: BasePart? = nil
	local tid = model:GetAttribute("TargetUserId")
	if typeof(tid) == "number" then
		local plr = Players:GetPlayerByUserId(tid)
		local char = plr and plr.Character
		local h = char and char:FindFirstChild("Head")
		if h and h:IsA("BasePart") then
			best = h
		end
	end
	if not best then
		local pos = r.root.Position
		local bestD = GAZE_RANGE
		for _, h in heads do
			local d = (h.Position - pos).Magnitude
			if d < bestD and h.Parent then
				best, bestD = h, d
			end
		end
	end
	r.lookPart = best
end

--- How hard a stalking NGMI stares: by distance, stronger as it mutates.
function Motion.stareWeight(r: Rig): number
	local part = r.lookPart
	if not part then
		return 0
	end
	local d = (part.Position - r.root.Position).Magnitude
	local near = 1 - math.clamp((d - GAZE_FULL) / (GAZE_RANGE - GAZE_FULL), 0, 1)
	return near * (0.35 + 0.65 * r.intensity)
end

--- Move the head's aim toward the look target. `want` is the stare weight;
--- `snap` puts the head on target this frame (attack anticipation); `urgent`
--- (hunting) makes even the slow styles keep up.
function Motion.gaze(r: Rig, dt: number, want: number, snap: boolean, urgent: boolean)
	local part = r.lookPart
	local prof = r.prof
	local rate = if urgent then math.max(prof.gazeRate, 12) else prof.gazeRate
	if part and part.Parent then
		local p = r.root.CFrame:PointToObjectSpace(part.Position)
		local yaw = math.deg(math.atan2(-p.X, -p.Z))
		-- straight behind: keep turning the way it already is
		if math.abs(yaw) > 160 and yaw * r.gazeYaw < 0 then
			yaw = -yaw
		end
		yaw = math.clamp(yaw, -prof.gazeMax, prof.gazeMax)
		local flat = math.sqrt(p.X * p.X + p.Z * p.Z)
		local pitch = math.clamp(math.deg(math.atan2(r.headY - p.Y, math.max(flat, 0.5))), -40, 40)
		local err = yaw - r.gazeYaw
		if snap then
			r.gazeYaw = yaw
			r.gazeW = math.max(r.gazeW, want)
		elseif prof.gazeSnap > 0 then
			-- holds dead still until the error builds, then jumps
			if math.abs(err) > prof.gazeSnap then
				r.gazeSnapping = true
			end
			if r.gazeSnapping then
				r.gazeYaw += err * (1 - math.exp(-rate * dt))
				if math.abs(err) < 1.5 then
					r.gazeSnapping = false
				end
			end
		else
			r.gazeYaw += err * (1 - math.exp(-rate * dt))
		end
		r.gazePitch += (pitch - r.gazePitch) * (1 - math.exp(-8 * dt))
	else
		want = 0
	end
	r.gazeW += (want - r.gazeW) * (1 - math.exp(-(if snap then 40 else 5) * dt))
end

--- Turn the neck onto the gaze, after every body layer (and the twist) is in,
--- so the spine's own yaw and pitch are compensated.
function Motion.applyGaze(out: Pose, r: Rig)
	local w = r.gazeW
	if w < 0.01 then
		return
	end
	local n = out.neck
	local max = r.prof.gazeMax
	local rel = math.clamp(r.gazeYaw - out.waist.Y, -max, max)
	-- a head turned past 90 pitches the other way about the torso's axis
	local pitch = (r.gazePitch - out.waist.X - out.root.X) * math.cos(math.rad(rel))
	out.neck = V(n.X + (pitch - n.X) * w * 0.75, n.Y + (rel - n.Y) * w, n.Z)
end

--- Advance the gait phase. Stalking adds the stutter-step (legs freeze, then
--- burst) and the limp's dwell on the bad leg's stance (cos(gait) < 0).
function Motion.advanceGait(
	r: Rig,
	speed: number,
	dt: number,
	now: number,
	stride: number,
	stalking: boolean,
	maxHz: number
)
	local rate = math.min(speed / stride, maxHz) * dt * TAU
	if stalking then
		local prof = r.prof
		if now >= r.nextStep and speed > 1 then
			local freeze = rng:NextNumber(0.1, 0.3)
			r.stepFreezeUntil = now + freeze
			r.stepBurstUntil = now + freeze + 0.3
			r.nextStep = r.stepBurstUntil
				+ rng:NextNumber(prof.stepGap[1], prof.stepGap[2]) / math.max(r.intensity, 0.3)
		end
		if now < r.stepFreezeUntil then
			rate = 0
		elseif now < r.stepBurstUntil then
			rate *= 1.6
		end
		rate *= 1 + prof.asym * r.intensity * math.cos(r.gait)
	end
	r.gait = (r.gait + rate) % TAU
end

--- The limping stalk with this style's arms, weighted by w.
function Motion.stalk(out: Pose, r: Rig, k: number, speed: number, dt: number, now: number, w: number)
	local prof, I = r.prof, r.intensity
	local g = r.gait
	local s, c = math.sin(g), math.cos(g)
	local hitch = math.max(0, -s) ^ 2
	local stanceR = math.max(0, -c) -- the bad leg carrying the weight
	local swingR = math.max(0, c)
	local L = prof.limp * I

	out.rH += V(-30 * s * k, 0, 3) * w
	out.lH += V(18 * s * k, 0, -4) * w
	out.rK += V(((10 + 36 * swingR * (1 - 0.6 * L)) * k + 6 - L * (10 * k + 5) * stanceR) * w, 0, 0)
	out.lK += V(((8 + 16 * math.max(0, -c)) * k + 12) * w, 0, 0)
	out.rA += V(20 * L * swingR * k * w, 0, 0) -- toe dragging through the swing
	-- hip hikes on the bad leg's swing; the spine leans over it in stance
	out.root += V(0, 0, 8 * L * swingR * k * w)
	out.waist += V(24 + 4 * hitch * k, 8 * s * k, (-6 * s - 8 * L * swingR - 13 * L * stanceR) * k) * w
	out.neck += V(-14 * w, 0, 0)
	out.rootPos += V(0, (-0.28 * hitch - 0.12 * L * stanceR) * k * w, 0)

	-- arms: one dead on a lagging spring, driven by the body's surges
	local accel = math.clamp((speed - r.lastSpeed) / math.max(dt, 1 / 240), -60, 60)
	local target = math.clamp(-accel * 0.5, -30, 30) + 14 * math.sin(g - 1.2) * k
	local steps = math.clamp(math.ceil(dt * 60), 1, 8)
	local h = dt / steps
	for _ = 1, steps do
		r.armVel += (60 * (target - r.armLag) - 6 * r.armVel) * h
		r.armLag += r.armVel * h
	end
	local lag = r.armLag

	local mode = prof.deadArm
	if mode == "curl" then
		out.rS += V(36, 0, -16) * w
		out.rE += V(-104 * w, 0, 0)
		out.rW += V(-30 * w, 0, 0)
		out.lS += V(-6 + 16 * math.sin(g - 0.9) * k, 0, -6) * w
		out.lE += V((-14 - 12 * math.abs(math.sin(g - 0.9)) * k) * w, 0, 0)
	elseif mode == "left" then
		out.lS += V(lag, 0, -2) * w
		out.lE += V(-5 * w, 0, 0)
		out.rS += V(-4 - 12 * s * k, 0, 6) * w
		out.rE += V(-20 * w, 0, 0)
	elseif mode == "both" then
		out.lS += V(lag, 0, -3) * w
		out.rS += V(lag * 0.85, 0, 3) * w
		out.lE += V(-4 * w, 0, 0)
		out.rE += V(-6 * w, 0, 0)
	else
		out.rS += V(8 - 14 * s * k, 0, 6) * w
		out.lS += V(8 + 14 * s * k, 0, -6) * w
		out.rE += V(-22 * w, 0, 0)
		out.lE += V(-18 * w, 0, 0)
	end

	-- the live arm twitches now and then
	if now >= r.nextTwitch then
		r.twitchAt = now
		r.nextTwitch = now + rng:NextNumber(0.6, 2.5) / math.max(I, 0.3)
	end
	local tw = Buf.window(now - r.twitchAt, 0.12) * I * w
	if tw > 0 then
		out.rS += V(18 * tw, 0, 6 * tw)
		out.rE += V(-25 * tw, 0, 0)
	end
end

--- Chase: bent double, leaning harder the further gone, arms per style.
function Motion.chase(out: Pose, r: Rig, k: number, now: number)
	Poses.sprintBody(out, r, k, now, 1)
	out.waist += V(6 * r.intensity, 0, 0)
	out.rootPos += V(0, 0, -0.15)
	local g = r.gait
	local mode = r.prof.chaseArms
	if mode == "reach" then
		-- arms out ahead, claws opening and closing
		local claw = math.abs(math.sin(now * 7))
		out.rS += V(92 + 10 * math.sin(g), 0, 14)
		out.lS += V(88 - 10 * math.sin(g), 0, -14)
		out.rE += V(-18 - 16 * claw, 0, 0)
		out.lE += V(-34 + 16 * claw, 0, 0)
	elseif mode == "trail" then
		-- arms dragged out behind
		out.rS += V(-38 + 12 * math.sin(g + 0.6), 0, 16)
		out.lS += V(-34 - 12 * math.sin(g + 0.6), 0, -16)
		out.rE += V(-12, 0, 0)
		out.lE += V(-16, 0, 0)
	else
		Poses.flailArms(out, r, now, 1)
	end
	Motion.breath(out, r, now, 1.6)
end

--- Fast shallow panting (or nothing, for the styles that do not breathe).
function Motion.breath(out: Pose, r: Rig, now: number, w: number)
	local prof = r.prof
	if prof.pantDeg <= 0 then
		return
	end
	local a = prof.pantDeg * r.intensity * w * math.sin(now * TAU * prof.pantHz * math.max(w, 1))
	out.waist += V(a, 0, 0)
	out.neck += V(-a * 0.6, 0, 0)
	out.rS += V(0, 0, a * 0.5)
	out.lS += V(0, 0, -a * 0.5)
end

--- Head-tilt snaps. Returns true during the snap itself, so the caller can
--- raise the smoothing sharpness and let it read as a snap.
function Motion.tilt(out: Pose, r: Rig, now: number, w: number): boolean
	if now >= r.nextTilt then
		local gap = r.prof.tiltGap
		r.tiltAt = now
		r.tiltHold = rng:NextNumber(0.6, 2)
		r.tiltDeg = rng:NextNumber(25, 40) * (if rng:NextNumber() < 0.5 then -1 else 1)
		r.nextTilt = now + r.tiltHold + TILT_RELEASE + rng:NextNumber(gap[1], gap[2]) / math.max(r.intensity, 0.3)
	end
	local t = now - r.tiltAt
	local u
	if t < TILT_SNAP then
		u = t / TILT_SNAP
	elseif t < TILT_SNAP + r.tiltHold then
		u = 1
	else
		u = 1 - Buf.sine(math.min((t - TILT_SNAP - r.tiltHold) / TILT_RELEASE, 1))
	end
	if u > 0 then
		out.neck += V(0, 0, r.tiltDeg * u * (0.5 + 0.5 * r.intensity) * w)
	end
	return t < TILT_SNAP * 1.5
end

--- Hyperextension pop (styles with a popGap): elbows and knees bend the wrong
--- way and the head jerks back for one or two frames. Returns true while it
--- shows, so the caller writes it unsmoothed.
function Motion.pop(out: Pose, r: Rig, now: number): boolean
	local gap = r.prof.popGap
	if gap <= 0 then
		return false
	end
	if now >= r.nextPop then
		r.popAt = now
		r.nextPop = now + rng:NextNumber(0.5, 1.5) * gap / math.max(r.intensity, 0.3)
	end
	if now - r.popAt >= 0.05 then
		return false
	end
	local I = r.intensity
	out.rE += V(40 * I, 0, 0)
	out.lE += V(36 * I, 0, 0)
	out.rK += V(-25 * I, 0, 0)
	out.lK += V(-20 * I, 0, 0)
	out.neck += V(-50 * I, 0, 0)
	return true
end

return Motion
