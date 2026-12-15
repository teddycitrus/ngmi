--!strict
--------------------------------------------------------------------------------
-- NGMI/Buf.luau
-- In-place pose maths for the per-frame NGMI pipeline. Every rig owns one
-- pose buffer that holds every joint key; each frame it is cleared and the
-- layers (gait, attack keys, gaze, tremor) are added into it with weights, so
-- posing up to ~15 NGMIs allocates no tables per frame. Constant poses stay
-- plain RigPose poses; only `mirror` and `with` allocate, at load time.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RigPose = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RigPose"))

type Pose = RigPose.Pose

export type Ease = (number) -> number
export type Key = { t: number, pose: Pose, ease: Ease? }

local ZERO = Vector3.zero
local V = Vector3.new

local Buf = {}

Buf.KEYS = {
	"root",
	"waist",
	"neck",
	"rS",
	"lS",
	"rE",
	"lE",
	"rW",
	"lW",
	"rH",
	"lH",
	"rK",
	"lK",
	"rA",
	"lA",
	"rootPos",
}

--- A buffer holding every key at zero.
function Buf.new(): Pose
	local out: Pose = {}
	for _, k in Buf.KEYS do
		out[k] = ZERO
	end
	return out
end

function Buf.clear(out: Pose)
	for k in out do
		out[k] = ZERO
	end
end

--- out += src * w, for every key src holds.
function Buf.add(out: Pose, src: Pose, w: number)
	if w == 0 then
		return
	end
	for k, v in src do
		out[k] = (out[k] or ZERO) + v * w
	end
end

function Buf.scale(out: Pose, s: number)
	for k, v in out do
		out[k] = v * s
	end
end

--- A new pose: `a` plus `delta` (load time only).
function Buf.with(a: Pose, delta: Pose): Pose
	local out: Pose = table.clone(a)
	for k, v in delta do
		out[k] = (out[k] or ZERO) + v
	end
	return out
end

local MIRROR_SWAP: { [string]: string } = {
	rS = "lS",
	lS = "rS",
	rE = "lE",
	lE = "rE",
	rW = "lW",
	lW = "rW",
	rH = "lH",
	lH = "rH",
	rK = "lK",
	lK = "rK",
	rA = "lA",
	lA = "rA",
}

--- Left-right mirror of a pose (load time only).
function Buf.mirror(p: Pose): Pose
	local out: Pose = {}
	for key, v in p do
		local to = MIRROR_SWAP[key] or key
		if key == "rootPos" then
			out[to] = V(-v.X, v.Y, v.Z)
		else
			out[to] = V(v.X, -v.Y, -v.Z)
		end
	end
	return out
end

--------------------------------------------------------------------------------
-- Easing and keyframes
--------------------------------------------------------------------------------

function Buf.sine(u: number): number
	return 0.5 - 0.5 * math.cos(math.pi * u)
end

function Buf.quadIn(u: number): number
	return u * u
end

function Buf.cubicOut(u: number): number
	local v = 1 - u
	return 1 - v * v * v
end

--- 0 -> 1 -> 0 over `len` seconds.
function Buf.window(t: number, len: number): number
	if t < 0 or t > len then
		return 0
	end
	return math.sin(t / len * math.pi)
end

--- Add the keyframed pose at time t into out, weighted by w. Each key's ease
--- shapes the move into it (linear when nil).
function Buf.sample(out: Pose, keys: { Key }, t: number, w: number)
	if t <= keys[1].t then
		Buf.add(out, keys[1].pose, w)
		return
	end
	for i = 2, #keys do
		local b = keys[i]
		if t <= b.t then
			local a = keys[i - 1]
			local u = (t - a.t) / math.max(b.t - a.t, 1e-4)
			local e = b.ease
			if e then
				u = e(u)
			end
			Buf.add(out, a.pose, w * (1 - u))
			Buf.add(out, b.pose, w * u)
			return
		end
	end
	Buf.add(out, keys[#keys].pose, w)
end

return Buf
