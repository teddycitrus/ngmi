--!strict
--------------------------------------------------------------------------------
-- NGMI/Crawl.luau
-- All fours, for the styles whose Motion profile says `crawl` (bloom), once
-- their mutation is far enough along. The crawl base is fitted to each body
-- once, through its own joint frames (SeatPosture.frames): the root pitch is
-- searched so the hands and the knees reach the floor together, then the body
-- is dropped onto it and centred over the HumanoidRootPart. The server's
-- collision body stays standing; only the look changes.
--
-- A crawler's lunge plays as the pounce (reference recipe C), timed off the
-- lunge's GameConfig numbers (W 0.52, S 0.25, R 0.38):
--   0.00-0.18 dead stop, the head snapping onto the target
--   0.30-0.52 coiled, chest near the floor, shivering
--   0.52 launch, stretched out at 0.645, landing on contact at 0.77
--   0.77-1.15 the maul (arms raking in turn at 4 Hz), then up into the stance
--   whiff: skids back onto all fours, then up
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local SeatPosture = require(Shared:WaitForChild("SeatPosture"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Buf = require(script.Parent:WaitForChild("Buf"))
local Poses = require(script.Parent:WaitForChild("Poses"))

type Pose = RigPose.Pose
type Rig = Poses.Rig
type Key = Buf.Key

local V = Vector3.new
local ZERO = Vector3.zero

local W: number = GameConfig.NGMI.attackWindup.lunge
local S: number = GameConfig.NGMI.attackStrike.lunge
local R: number = GameConfig.NGMI.attackRecover.lunge
local WHIFF: number = GameConfig.NGMI.attackWhiffPenalty
local RISE = 0.35 -- from the floor back up into the stance

local Crawl = {}

-- Pr is the root pitch (forward); `sign` corrects it if this rig's root axis
-- turns out inverted. Thighs hang just forward of vertical, shins lie back
-- along the floor, arms reach straight down a touch ahead of the shoulders.
local function crawlPose(pr: number, sign: number, drop: number, shift: number): Pose
	local p = pr + 10
	return {
		root = V(pr * sign, 0, 0),
		waist = V(10, 0, 0),
		neck = V(-(p - 12), 0, 0),
		rS = V(p + 4, 0, 6),
		lS = V(p + 4, 0, -6),
		rE = V(-15, 0, 0),
		lE = V(-15, 0, 0),
		rH = V(-(pr + 10), 0, 6),
		lH = V(-(pr + 10), 0, -6),
		rK = V(100, 0, 0),
		lK = V(100, 0, 0),
		rootPos = V(0, -drop, shift),
	}
end

--- The lowest corner of a part under frames f, and its centre.
local function lowest(f: { [string]: CFrame }, model: Model, name: string): (number, Vector3)
	local cf = f[name]
	local part = model:FindFirstChild(name)
	if not (cf and part and part:IsA("BasePart")) then
		return math.huge, ZERO
	end
	local h = part.Size * 0.5
	local low = math.huge
	for sx = -1, 1, 2 do
		for sy = -1, 1, 2 do
			for sz = -1, 1, 2 do
				local y = (cf * V(h.X * sx, h.Y * sy, h.Z * sz)).Y
				if y < low then
					low = y
				end
			end
		end
	end
	return low, cf.Position
end

--- Fit the crawl and the pounce to this body. Nil if it lacks the parts.
function Crawl.build(r: Rig): Poses.CrawlKit?
	local rig, model = r.rig, r.model
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not (hum and rig.base.root and rig.base.rH and rig.base.rS and rig.base.waist) then
		return nil
	end
	for _, name in { "RightHand", "RightLowerLeg", "RightFoot", "Head" } do
		if not model:FindFirstChild(name) then
			return nil
		end
	end
	local groundY = -(hum.HipHeight + r.root.Size.Y * 0.5)

	-- which way this rig's root pitches for an authored +X
	local f0 = SeatPosture.frames(rig, {})
	local f1 = SeatPosture.frames(rig, { root = V(60, 0, 0) })
	if not (f0.Head and f1.Head) then
		return nil
	end
	local sign = if f1.Head.Position.Z < f0.Head.Position.Z then 1 else -1

	local best, bestPr, bestLow, bestMid = math.huge, 70, 0, 0
	for pr = 40, 85 do
		local f = SeatPosture.frames(rig, crawlPose(pr, sign, 0, 0))
		local handLow, handPos = lowest(f, model, "RightHand")
		local kneeLow, kneePos = lowest(f, model, "RightLowerLeg")
		local legLow = math.min(kneeLow, (lowest(f, model, "RightFoot")))
		local err = math.abs(handLow - legLow)
		if err < best then
			best, bestPr, bestLow, bestMid = err, pr, math.min(legLow, handLow), (handPos.Z + kneePos.Z) * 0.5
		end
	end
	local drop = math.clamp(bestLow - groundY, 0, 4)
	local base = crawlPose(bestPr, sign, drop, -bestMid)

	-- pounce keys around the fitted base
	local coil = Buf.with(base, {
		root = V(6 * sign, 0, 0),
		waist = V(5, 0, 0),
		neck = V(-10, 0, 0),
		rS = V(-15, 0, 0),
		lS = V(-15, 0, 0),
		rE = V(-55, 0, 0),
		lE = V(-55, 0, 0),
		rH = V(-25, 0, 0),
		lH = V(-25, 0, 0),
		rK = V(30, 0, 0),
		lK = V(30, 0, 0),
		rootPos = V(0, -0.25, 0.35),
	})
	-- stretched out in the air: arms overhead toward the target, legs trailing
	local launch: Pose = {
		root = V(bestPr * 0.35 * sign, 0, 0),
		waist = V(-10, 0, 0),
		neck = V(-30, 0, 0),
		rS = V(160, 0, 18),
		lS = V(160, 0, -18),
		rE = V(-20, 0, 0),
		lE = V(-20, 0, 0),
		rH = V(10, 0, 6),
		lH = V(10, 0, -6),
		rK = V(5, 0, 0),
		lK = V(5, 0, 0),
		rootPos = V(0, 0.6 - drop * 0.2, -0.6),
	}
	-- landed on them, hunched over, hands down on the victim
	local land: Pose = {
		root = V(bestPr * 0.6 * sign, 0, 0),
		waist = V(30, 0, 0),
		neck = V(-50, 0, 0),
		rS = V(110, 0, 14),
		lS = V(110, 0, -14),
		rE = V(-60, 0, 0),
		lE = V(-60, 0, 0),
		rH = V(-(bestPr * 0.6 + 20), 0, 6),
		lH = V(-(bestPr * 0.6 + 20), 0, -6),
		rK = V(90, 0, 0),
		lK = V(90, 0, 0),
		rootPos = V(0, -drop * 0.6, -0.4),
	}
	local skid = Buf.with(base, {
		waist = V(10, 0, 0),
		neck = V(-15, 0, 0),
		rS = V(20, 0, 0),
		lS = V(20, 0, 0),
		rootPos = V(0, 0, 0.6),
	})

	local contact = W + S
	local holdTo, missTo = contact + R, contact + R + WHIFF
	local lead: { Key } = {
		{ t = 0, pose = base },
		{ t = 0.18, pose = base },
		{ t = 0.45, pose = coil, ease = Buf.sine },
		{ t = W, pose = coil },
		{ t = W + S * 0.5, pose = launch, ease = Buf.quadIn },
		{ t = contact, pose = land, ease = Buf.cubicOut },
	}
	local hit = table.clone(lead)
	table.insert(hit, { t = holdTo, pose = land })
	table.insert(hit, { t = holdTo + RISE, pose = Poses.STANCE, ease = Buf.sine })
	local miss = table.clone(lead)
	table.insert(miss, { t = contact + 0.2, pose = skid, ease = Buf.cubicOut })
	table.insert(miss, { t = missTo, pose = base, ease = Buf.sine })
	table.insert(miss, { t = missTo + RISE, pose = Poses.STANCE, ease = Buf.sine })

	return {
		base = base,
		hit = hit,
		miss = miss,
		len = holdTo + RISE,
		missLen = missTo + RISE,
		coilAt = 0.3,
		strikeAt = W,
		contactAt = contact,
		holdTo = holdTo,
	}
end

--- The crawl, weighted by w: diagonal gait (left arm with right leg), the
--- swinging limbs folding as they come forward, the head held level.
function Crawl.pose(out: Pose, r: Rig, kit: Poses.CrawlKit, k: number, w: number)
	Buf.add(out, kit.base, w)
	local g = r.gait
	local s, c = math.sin(g), math.cos(g)
	local kw = k * w
	local swingA, swingB = math.max(0, c), math.max(0, -c)
	out.lS += V(25 * s * kw, 0, 0)
	out.rS += V(-25 * s * kw, 0, 0)
	out.rH += V(-20 * s * kw, 0, 0)
	out.lH += V(20 * s * kw, 0, 0)
	out.lE += V(-25 * swingA * kw, 0, 0)
	out.rE += V(-25 * swingB * kw, 0, 0)
	out.rK += V(20 * swingA * kw, 0, 0)
	out.lK += V(20 * swingB * kw, 0, 0)
	out.waist += V(0, 8 * s * kw, 0)
	out.rootPos += V(0, 0.12 * math.abs(c) * kw, 0)
end

return Crawl
