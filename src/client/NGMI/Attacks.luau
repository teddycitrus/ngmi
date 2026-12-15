--!strict
--------------------------------------------------------------------------------
-- NGMI/Attacks.luau
-- Keyframed NGMI attacks, timed off the same GameConfig numbers the server
-- times its hits off (attackWindup / attackStrike / attackRecover /
-- attackWhiffPenalty), so the claws land when the damage does.
--
-- Each attack reads in five beats (docs/reference-art-animation.md section 3):
--   anticipation  the head is already on the target (gaze, NGMI/Motion);
--                 the body coils with a sine in-out and trembles at the peak
--   strike        ease-in (quad) into contact, which is the server's hit check
--   overshoot     cubic ease-out past the target
--   hold          a readable opening: trembling, the head tilt-snapping
--   recovery      sine back to the stance, done exactly when the server may
--                 start the next attack (recover + the 0.3 s cooldown floor)
-- A whiff (the server sets AttackMissSeq) swaps the hold for a stumble that
-- lasts the server's longer whiff recovery.
--
-- Swipe timeline (swipe_r; swipe_l is its mirror), with W 0.40, S 0.12, R 0.37:
--   0.00 stance, head snaps   0.08 body starts   0.22 coil   0.36 peak (hold)
--   0.40 strike   0.52 contact (hit check)   0.62 overshoot   0.89 opening ends
--   1.19 back in stance (miss: stumble from 0.78, back in stance at 1.44)
-- Lunge, with W 0.52, S 0.25, R 0.38:
--   0.20 dropped low, frozen   0.30 head roll snap   0.52 launch   0.67 full
--   reach   0.77 contact   0.85 grab and shake until 1.15   1.45 stance
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Buf = require(script.Parent:WaitForChild("Buf"))
local Poses = require(script.Parent:WaitForChild("Poses"))

type Pose = RigPose.Pose
type Key = Buf.Key
type Rig = Poses.Rig

local V = Vector3.new
local sine, quadIn, cubicOut = Buf.sine, Buf.quadIn, Buf.cubicOut

local WINDUP: { [string]: number } = GameConfig.NGMI.attackWindup
local STRIKE: { [string]: number } = GameConfig.NGMI.attackStrike
local RECOVER: { [string]: number } = GameConfig.NGMI.attackRecover
local WHIFF: number = GameConfig.NGMI.attackWhiffPenalty

local HEAD_LEAD = 0.08 -- the head snaps first, the body starts after this
local OVERSHOOT = 0.10
local RETURN = 0.30 -- back to the stance; matches the server's cooldown floor
local TREMBLE_DEG, TREMBLE_HZ = 4, 12 -- reads as ~2-3 deg through the smoothing
local TILT_SNAP = 0.06

local IDLE = Poses.STANCE

--------------------------------------------------------------------------------
-- Swipe (right arm; the left is mirrored)
--------------------------------------------------------------------------------

-- Torso twisted right, arm swung out and back at shoulder height.
local SW_COIL: Pose = {
	waist = V(30, -32, -4),
	neck = V(-26, 0, 6),
	rS = V(-10, -35, 95),
	rE = V(-70, 0, 0),
	lS = V(42, 0, -22),
	lE = V(-60, 0, 0),
	rH = V(-24, 0, 8),
	lH = V(-30, 0, -8),
	rK = V(40, 0, 0),
	lK = V(44, 0, 0),
	rootPos = V(0.1, -0.6, 0.2),
}
-- Anticipation peak: arm high behind the shoulder, head cocked.
local SW_PEAK: Pose = {
	waist = V(32, -40, -6),
	neck = V(-28, 0, 15),
	rS = V(-24, -50, 102),
	rE = V(-82, 0, 0),
	lS = V(44, 0, -24),
	lE = V(-62, 0, 0),
	rH = V(-24, 0, 8),
	lH = V(-32, 0, -8),
	rK = V(44, 0, 0),
	lK = V(48, 0, 0),
	rootPos = V(0.15, -0.68, 0.28),
}
-- Contact: arm straight out in front, raking down, torso snapped through.
local SW_CONTACT: Pose = {
	waist = V(34, 38, 6),
	neck = V(-20, 0, 0),
	rS = V(-14, 72, 92),
	rE = V(-12, 0, 0),
	lS = V(-18, 0, -18),
	lE = V(-50, 0, 0),
	rH = V(-40, 0, 6),
	lH = V(-10, 0, -6),
	rK = V(36, 0, 0),
	lK = V(22, 0, 0),
	rootPos = V(-0.1, -0.6, -0.45),
}
-- Overshoot: the arm carried across the body, low.
local SW_OVER: Pose = {
	waist = V(36, 50, 8),
	neck = V(-16, 0, 0),
	rS = V(-30, 118, 86),
	rE = V(-34, 0, 0),
	lS = V(-24, 0, -16),
	lE = V(-52, 0, 0),
	rH = V(-44, 0, 6),
	lH = V(-8, 0, -6),
	rK = V(40, 0, 0),
	lK = V(20, 0, 0),
	rootPos = V(-0.15, -0.62, -0.55),
}
-- End of the opening: the same, drifted on and the arm sagging.
local SW_HOLD = Buf.with(SW_OVER, {
	waist = V(2, 5, 0),
	neck = V(2, 0, 0),
	rS = V(-16, -10, -8),
	rE = V(-8, 0, 0),
	lS = V(6, 0, 0),
	lE = V(4, 0, 0),
})
-- Whiff: carried through and off balance, one knee buckling.
local SW_STUMBLE: Pose = {
	waist = V(48, 64, 16),
	neck = V(-8, 0, -10),
	rS = V(-50, 130, 70),
	rE = V(-20, 0, 0),
	lS = V(30, 0, -60),
	lE = V(-20, 0, 0),
	rH = V(-56, 0, 10),
	lH = V(6, 0, -8),
	rK = V(60, 0, 0),
	lK = V(80, 0, 0),
	rootPos = V(-0.4, -0.95, -0.7),
}
local SW_STAGGER: Pose = {
	waist = V(40, 30, 10),
	neck = V(-20, 0, -6),
	rS = V(10, 40, 50),
	rE = V(-30, 0, 0),
	lS = V(20, 0, -40),
	lE = V(-30, 0, 0),
	rH = V(-40, 0, 8),
	lH = V(-6, 0, -8),
	rK = V(50, 0, 0),
	lK = V(60, 0, 0),
	rootPos = V(-0.2, -0.8, -0.4),
}

--------------------------------------------------------------------------------
-- Lunge and grab
--------------------------------------------------------------------------------

local LG_LOAD: Pose = {
	waist = V(38, 0, 0),
	neck = V(-44, 0, 0),
	rS = V(-30, 0, 24),
	lS = V(-30, 0, -24),
	rE = V(-60, 0, 0),
	lE = V(-60, 0, 0),
	rH = V(-48, 0, 10),
	lH = V(-44, 0, -10),
	rK = V(72, 0, 0),
	lK = V(68, 0, 0),
	rootPos = V(0, -1.0, 0.25),
}
local LG_COIL = Buf.with(LG_LOAD, {
	waist = V(-4, 0, 0),
	neck = V(2, 0, 0),
	rS = V(-6, 0, 2),
	lS = V(-6, 0, -2),
	rE = V(-6, 0, 0),
	lE = V(-6, 0, 0),
	rH = V(-6, 0, 0),
	lH = V(-6, 0, 0),
	rK = V(6, 0, 0),
	lK = V(6, 0, 0),
	rootPos = V(0, -0.1, 0.05),
})
-- Full reach: both arms out, rear leg driving.
local LG_REACH: Pose = {
	waist = V(20, 0, 0),
	neck = V(-36, 0, 0),
	rS = V(100, 0, 30),
	lS = V(100, 0, -30),
	rE = V(-15, 0, 0),
	lE = V(-15, 0, 0),
	rH = V(12, 0, 4),
	lH = V(-56, 0, -4),
	rK = V(10, 0, 0),
	lK = V(40, 0, 0),
	rootPos = V(0, 0.2, -0.6),
}
local LG_CONTACT: Pose = {
	waist = V(30, 0, 0),
	neck = V(-26, 0, 0),
	rS = V(86, 0, 10),
	lS = V(86, 0, -10),
	rE = V(-70, 0, 0),
	lE = V(-70, 0, 0),
	rH = V(-10, 0, 4),
	lH = V(-30, 0, -4),
	rK = V(30, 0, 0),
	lK = V(34, 0, 0),
	rootPos = V(0, -0.3, -0.4),
}
-- Hit: hands clamped in, pulling the victim close.
local LG_GRAB: Pose = {
	waist = V(25, 0, 0),
	neck = V(10, 0, 0),
	rS = V(60, 0, 6),
	lS = V(60, 0, -6),
	rE = V(-110, 0, 0),
	lE = V(-110, 0, 0),
	rH = V(-16, 0, 6),
	lH = V(-20, 0, -6),
	rK = V(30, 0, 0),
	lK = V(32, 0, 0),
	rootPos = V(0, -0.45, -0.2),
}
-- Whiff: pitched over the empty air, one knee down.
local LG_STUMBLE: Pose = {
	waist = V(50, 0, 6),
	neck = V(-10, 0, 0),
	rS = V(40, 0, 30),
	lS = V(40, 0, -34),
	rE = V(-20, 0, 0),
	lE = V(-20, 0, 0),
	rH = V(-40, 0, 8),
	lH = V(-20, 0, -8),
	rK = V(34, 0, 0),
	lK = V(80, 0, 0),
	rootPos = V(0, -1.05, -0.5),
}
local LG_STAGGER = Buf.with(LG_STUMBLE, {
	waist = V(-8, 0, -2),
	neck = V(-12, 0, 0),
	rS = V(-10, 0, 0),
	lS = V(-6, 0, 4),
	rE = V(-10, 0, 0),
	lE = V(-10, 0, 0),
	rH = V(6, 0, 0),
	lH = V(-4, 0, 0),
	rK = V(6, 0, 0),
	lK = V(-16, 0, 0),
	rootPos = V(0, 0.2, 0.2),
})

--------------------------------------------------------------------------------
-- Timelines
--------------------------------------------------------------------------------

type Timeline = {
	hit: { Key },
	miss: { Key },
	len: number,
	missLen: number,
	peakAt: number, -- anticipation hold
	strikeAt: number,
	contactAt: number,
	overAt: number,
	holdTo: number, -- the opening (or the stumble) ends
	missTo: number,
	lunge: boolean,
}

local function swipe(kind: string, m: (Pose) -> Pose): Timeline
	local w, s, rc = WINDUP[kind], STRIKE[kind], RECOVER[kind]
	local contact, over = w + s, w + s + OVERSHOOT
	local holdTo, missTo = w + s + rc, w + s + rc + WHIFF
	local lead: { Key } = {
		{ t = 0, pose = IDLE },
		{ t = HEAD_LEAD, pose = IDLE },
		{ t = w * 0.55, pose = m(SW_COIL), ease = sine },
		{ t = w - 0.04, pose = m(SW_PEAK), ease = sine },
		{ t = w, pose = m(SW_PEAK) },
		{ t = contact, pose = m(SW_CONTACT), ease = quadIn },
		{ t = over, pose = m(SW_OVER), ease = cubicOut },
	}
	local hit = table.clone(lead)
	table.insert(hit, { t = holdTo, pose = m(SW_HOLD) })
	table.insert(hit, { t = holdTo + RETURN, pose = IDLE, ease = sine })
	local miss = table.clone(lead)
	table.insert(miss, { t = over + 0.16, pose = m(SW_STUMBLE), ease = cubicOut })
	table.insert(miss, { t = missTo, pose = m(SW_STAGGER), ease = sine })
	table.insert(miss, { t = missTo + RETURN, pose = IDLE, ease = sine })
	return {
		hit = hit,
		miss = miss,
		len = holdTo + RETURN,
		missLen = missTo + RETURN,
		peakAt = w - 0.04,
		strikeAt = w,
		contactAt = contact,
		overAt = over,
		holdTo = holdTo,
		missTo = missTo,
		lunge = false,
	}
end

local function same(p: Pose): Pose
	return p
end

local function lunge(): Timeline
	local w, s, rc = WINDUP.lunge, STRIKE.lunge, RECOVER.lunge
	local contact = w + s
	local holdTo, missTo = contact + rc, contact + rc + WHIFF
	local lead: { Key } = {
		{ t = 0, pose = IDLE },
		{ t = 0.05, pose = IDLE },
		{ t = 0.20, pose = LG_LOAD, ease = sine },
		{ t = w - 0.12, pose = LG_LOAD },
		{ t = w, pose = LG_COIL, ease = sine },
		{ t = w + s * 0.6, pose = LG_REACH, ease = quadIn },
		{ t = contact, pose = LG_CONTACT, ease = cubicOut },
	}
	local hit = table.clone(lead)
	table.insert(hit, { t = contact + 0.08, pose = LG_GRAB, ease = cubicOut })
	table.insert(hit, { t = holdTo, pose = LG_GRAB })
	table.insert(hit, { t = holdTo + RETURN, pose = IDLE, ease = sine })
	local miss = table.clone(lead)
	table.insert(miss, { t = contact + 0.15, pose = LG_STUMBLE, ease = cubicOut })
	table.insert(miss, { t = missTo, pose = LG_STAGGER, ease = sine })
	table.insert(miss, { t = missTo + RETURN, pose = IDLE, ease = sine })
	return {
		hit = hit,
		miss = miss,
		len = holdTo + RETURN,
		missLen = missTo + RETURN,
		peakAt = 0.20,
		strikeAt = w,
		contactAt = contact,
		overAt = contact + 0.08,
		holdTo = holdTo,
		missTo = missTo,
		lunge = true,
	}
end

local TIMELINES: { [string]: Timeline } = {
	swipe_r = swipe("swipe_r", same),
	swipe_l = swipe("swipe_l", Buf.mirror),
	lunge = lunge(),
}

local Attacks = {}

--- Seconds the current attack's animation runs (it may outlast the server's
--- recover by the return to the stance).
function Attacks.length(r: Rig): number
	local kit = r.kit
	if r.pounce and kit then
		return if r.missed then kit.missLen else kit.len
	end
	local tl = TIMELINES[r.attackKind or ""]
	if not tl then
		return 0
	end
	return if r.missed then tl.missLen else tl.len
end

--- How hard the head should hold the target at attack time t, and whether it
--- is locked on: snapped onto the target from the first frame (before the
--- body moves at HEAD_LEAD) and held there until contact, loosely after.
function Attacks.gaze(r: Rig, t: number): (number, boolean)
	local kit = r.kit
	local contact = if r.pounce and kit
		then kit.contactAt
		else (TIMELINES[r.attackKind or ""] or TIMELINES.swipe_r).contactAt
	if t < contact then
		return 1, true
	elseif r.missed then
		return 0, false
	end
	return 0.5, false
end

--- Pounce from the crawl (the lunge, played by a crawler): its keys are fitted
--- to the body in NGMI/Crawl.
local function pounce(out: Pose, r: Rig, kit: Poses.CrawlKit, t: number, now: number): boolean
	local missed = r.missed
	if t > (if missed then kit.missLen else kit.len) then
		return false
	end
	Buf.sample(out, if missed then kit.miss else kit.hit, t, 1)
	if t >= kit.coilAt and t < kit.strikeAt then
		-- coiled with the chest off the floor, shivering
		Poses.tremor(out, r, now, 5, 14)
	elseif not missed and t >= kit.contactAt and t < kit.holdTo then
		-- the maul: arms raking in turn at 4 Hz
		local a = 30 * math.sin(now * math.pi * 8)
		out.rS += V(a, 0, 0)
		out.lS += V(-a, 0, 0)
		out.neck += V(0, 10 * math.sin(now * math.pi * 10), 0)
	end
	return true
end

--- Add the attack pose at time t into out. Returns false once it is over.
function Attacks.pose(out: Pose, r: Rig, t: number, now: number): boolean
	local kit = r.kit
	if r.pounce and kit then
		return pounce(out, r, kit, t, now)
	end
	local tl = TIMELINES[r.attackKind or ""]
	if not tl then
		return false
	end
	local missed = r.missed
	if t > (if missed then tl.missLen else tl.len) then
		return false
	end
	Buf.sample(out, if missed then tl.miss else tl.hit, t, 1)

	-- tremble through the anticipation peak and the opening
	local holdTo = if missed then tl.missTo else tl.holdTo
	if (t >= tl.peakAt and t < tl.strikeAt) or (t >= tl.overAt and t < holdTo) then
		Poses.tremor(out, r, now, TREMBLE_DEG, TREMBLE_HZ)
	end

	if tl.lunge then
		-- frozen low, then a two-frame roll snap of the head before the launch
		if t >= 0.30 and t < tl.strikeAt then
			out.neck += V(0, 0, 20)
		end
		-- the grab: the head worrying side to side
		if not missed and t >= tl.overAt and t < holdTo then
			out.neck += V(0, 8 * math.sin(now * math.pi * 12), 0)
		end
	elseif not missed then
		-- the opening: the head tilt-snaps over and holds, then lets go
		local u = (t - tl.overAt - 0.04) / TILT_SNAP
		if u > 0 and t < holdTo + RETURN then
			local held = math.min(u, 1) * (1 - math.clamp((t - holdTo) / RETURN, 0, 1))
			local side = if r.attackKind == "swipe_l" then -1 else 1
			out.neck += V(0, 0, 25 * side * held)
		end
	end
	return true
end

return Attacks
