--!strict
--------------------------------------------------------------------------------
-- Crowd/Body.luau
-- The joints of one ambient rig, for CrowdAnimator: which handles move, the
-- pose the server left them in, and the writes.
--
-- Seated rigs (tag SeatIdle): the server solved a still posture for this body
-- (RigFactory.seatPosed) and wrote it into each joint's Attachment0 as
-- RestFrame * jointAngles(pose). That pose is read back here, so the client
-- never solves it again. Motion is written the same way, RestFrame *
-- jointAngles(target), on the waist and arms. The neck goes through the
-- joint's Transform as an offset instead, because HeadGlance owns its
-- attachment.
--
-- Leaners and floor sleepers (tags CrowdLeaner, CrowdSleeper) only take small
-- offsets on top of the attachment frames the server left.
--
-- Attachment frames hold until they are written again (no Animator touches
-- them), so a rig updated every fourth frame keeps its pose in between rather
-- than snapping back. Nothing written here replicates.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local SeatPosture = require(Shared:WaitForChild("SeatPosture"))

local V = Vector3.new
local ZERO = Vector3.zero
local REST_ATTRIBUTE = "RestFrame" -- RigFactory.REST_ATTRIBUTE
local jointAngles = RigPose.jointAngles

-- RigPose flips X on these keys (spine, neck, elbows); undone when reading back.
local FLIP_X = { waist = true, neck = true, rE = true, lE = true }

local SEAT_KEYS = { "waist", "rS", "rE", "rW", "lS", "lE", "lW" }
local LEAN_KEYS = { "waist", "rS", "rE", "rW" } -- the neck is HeadGlance's
local SLEEP_KEYS = { "waist", "neck", "rS", "rW", "lS" }

export type Pose = RigPose.Pose
export type Dims = { torso: Vector3, head: Vector3, thigh: Vector3, hand: Vector3 }

export type Typing = {
	tempo: number, -- keys per second while in a burst
	burst: boolean,
	phaseEnd: number,
	tw: number, -- 0 paused .. 1 typing, eased
	nextKey: number,
	hand: number, -- 1 right, 2 left: the hand of the last key
	kR: number, -- time of each hand's last key
	kL: number,
	space: number,
	toSpace: number, -- keys left until the next space
	glance0: number,
	glance1: number,
	nextGlance: number,
	pad: boolean,
	padW: number,
	padPose: Pose?,
	padAsked: boolean,
	click: number,
	nextClick: number,
	laptop: boolean,
	axR: Vector3, -- wrist pitch and yaw axes in each wrist joint's frame
	ayR: Vector3,
	axL: Vector3,
	ayL: Vector3,
}

export type Entry = {
	model: Model,
	kind: string, -- "seat" | "lean" | "sleep"
	style: string,
	pos: Vector3, -- root position; every crowd rig is anchored
	cf: CFrame,
	since: number,
	dead: boolean,
	built: boolean,
	failed: boolean,
	queued: boolean,
	active: boolean,
	ai: number, -- index in the active list
	dirty: boolean,
	slot: number,
	lastT: number,
	seed: number,
	-- joints
	keys: { string },
	h: { [string]: Instance }, -- Attachment0, or a Motor6D on block rigs
	motor: { [string]: boolean },
	rest: { [string]: CFrame },
	orig: { [string]: CFrame },
	base: Pose,
	baseNeck: Vector3,
	out: Pose,
	neckJ: Instance?, -- the neck joint, posed through its Transform
	neckCF: CFrame,
	wristR: CFrame?,
	wristL: CFrame?,
	rig: RigPose.Rig?,
	dims: Dims?,
	sig: string,
	desk: boolean,
	ctx: SeatPosture.Context?,
	-- behaviours
	typing: Typing?,
	gName: string?,
	g0: number,
	g1: number,
	gw: number,
	gNext: number,
	flick: number,
	nextFlick: number,
	twitch: number,
	twitchKind: number,
	nextTwitch: number,
	shift: number,
	shiftGoal: number,
	nextShift: number,
	group: any, -- Lounge's group record
	grouped: boolean,
	talkW: number,
	talkHz: number,
	look: number,
	leanPose: number,
}

local Body = {}
Body.ZERO = ZERO

--- A sharp rise over `attack` seconds, then an exponential fall (`decay` is
--- the time constant), `u` seconds after the event.
function Body.impulse(u: number, attack: number, decay: number): number
	if u < 0 then
		return 0
	elseif u < attack then
		return u / attack
	end
	return math.exp(-(u - attack) / decay)
end

--- Smooth noise in [-1, 1].
function Body.noise(seed: number, channel: number, t: number): number
	return math.clamp(math.noise(t, seed, channel) * 2, -1, 1)
end

function Body.smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

--- A registered rig, not yet read (that happens in build, once it is near).
function Body.new(model: Model, kind: string, rootCF: CFrame, now: number): Entry
	local seed = 0
	local name = model:GetFullName()
	for i = 1, #name do
		seed = (seed * 31 + string.byte(name, i)) % 9973
	end
	return {
		model = model,
		kind = kind,
		style = "",
		pos = rootCF.Position,
		cf = rootCF,
		since = now,
		dead = false,
		built = false,
		failed = false,
		queued = false,
		active = false,
		ai = 0,
		dirty = false,
		slot = math.random(0, 3),
		lastT = now,
		seed = seed / 97 + math.random() * 10,
		keys = {},
		h = {},
		motor = {},
		rest = {},
		orig = {},
		base = {},
		baseNeck = ZERO,
		out = {},
		neckJ = nil,
		neckCF = CFrame.identity,
		wristR = nil,
		wristL = nil,
		rig = nil,
		dims = nil,
		sig = "",
		desk = false,
		ctx = nil,
		typing = nil,
		gName = nil,
		g0 = 0,
		g1 = 0,
		gw = 0,
		gNext = math.huge,
		flick = -10,
		nextFlick = 0,
		twitch = -10,
		twitchKind = 1,
		nextTwitch = now + 5 + math.random() * 30,
		shift = 0,
		shiftGoal = 0,
		nextShift = now + math.random() * 8,
		group = nil,
		grouped = false,
		talkW = 0,
		talkHz = 0.5 + math.random(),
		look = 0,
		leanPose = 0,
	}
end

--- The joint named by `key`: its Attachment0 (or Motor6D) and the joint itself.
local function jointOf(model: Model, key: string): (Instance?, Instance?, boolean)
	local names = RigPose.JOINTS[key]
	local part = names and model:FindFirstChild(names[1])
	if not part then
		return nil, nil, false
	end
	for _, c in part:GetChildren() do
		if c.Name == names[2] then
			if c:IsA("AnimationConstraint") and c.Attachment0 then
				return c.Attachment0, c, false
			elseif c:IsA("Motor6D") then
				return c, c, true
			end
		end
	end
	return nil, nil, false
end

local function frameOf(h: Instance, motor: boolean): CFrame
	return if motor then (h :: Motor6D).C0 else (h :: Attachment).CFrame
end

local function setFrame(h: Instance, motor: boolean, cf: CFrame)
	if motor then
		(h :: Motor6D).C0 = cf
	else
		(h :: Attachment).CFrame = cf
	end
end

local function eulerOf(key: string, rel: CFrame): Vector3
	local x, y, z = rel:ToEulerAnglesXYZ()
	local dx = math.deg(x)
	if FLIP_X[key] then
		dx = -dx
	end
	return V(dx, math.deg(y), math.deg(z))
end

local function size(model: Model, name: string, fallback: Vector3): Vector3
	local p = model:FindFirstChild(name)
	return if p and p:IsA("BasePart") then p.Size else fallback
end

--- A key for this body's build: rigs cloned from one template share it, and
--- with it every torso-relative gesture solve.
local function signature(model: Model, rest: { [string]: CFrame }): string
	local bits = {}
	for _, n in { "UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand" } do
		local s = size(model, n, ZERO)
		table.insert(bits, string.format("%.2f,%.2f,%.2f", s.X, s.Y, s.Z))
	end
	for _, k in { "neck", "rS", "rE", "rW", "lS" } do
		local cf = rest[k]
		if cf then
			local p, l = cf.Position, cf.LookVector
			table.insert(bits, string.format("%.2f,%.2f,%.2f,%.2f,%.2f", p.X, p.Y, p.Z, l.X, l.Y))
		end
	end
	return table.concat(bits, "|")
end

--- Read the rig's joints and the pose the server left on them. False when the
--- rig can't be animated (no joints, or a seated rig without rest frames).
function Body.build(e: Entry): boolean
	local model = e.model
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		e.cf = root.CFrame
		e.pos = e.cf.Position
	end
	local keys = if e.kind == "seat" then SEAT_KEYS elseif e.kind == "lean" then LEAN_KEYS else SLEEP_KEYS
	for _, key in keys do
		local h, _, motor = jointOf(model, key)
		if not h then
			continue
		end
		local frame = frameOf(h, motor)
		if e.kind == "seat" then
			local rest = h:GetAttribute(REST_ATTRIBUTE)
			if typeof(rest) ~= "CFrame" then
				continue
			end
			e.rest[key] = rest
			e.base[key] = eulerOf(key, rest:Inverse() * frame)
		end
		e.h[key] = h
		e.motor[key] = motor
		e.orig[key] = frame
		table.insert(e.keys, key)
	end
	if #e.keys == 0 then
		return false
	end
	if e.kind ~= "seat" then
		return true
	end

	-- the neck: through its Transform, as an offset from the server's pose
	local neckH, neckJ, neckMotor = jointOf(model, "neck")
	e.neckJ = neckJ
	if neckH then
		local rest = neckH:GetAttribute(REST_ATTRIBUTE)
		if typeof(rest) == "CFrame" then
			e.rest.neck = rest
		end
		e.motor.neck = neckMotor
	end
	local neck = model:GetAttribute("SeatNeck")
	e.baseNeck = if typeof(neck) == "Vector3" then neck else ZERO

	local style = model:GetAttribute("SeatStyle")
	e.style = if typeof(style) == "string" then style else "lap"
	e.ctx = {
		floor = model:GetAttribute("SeatFloor") :: number?,
		desk = model:GetAttribute("SeatDesk") :: number?,
		deskAt = model:GetAttribute("SeatKeys") :: Vector3?,
		mouseAt = model:GetAttribute("SeatMouse") :: Vector3?,
		seatTop = model:GetAttribute("SeatTop") :: number?,
		front = model:GetAttribute("SeatFront") :: number?,
		frontTop = model:GetAttribute("SeatFrontTop") :: number?,
	}
	e.desk = e.ctx.desk ~= nil

	-- a poser whose base frames are the joints' rest frames, for arm solves
	local rig = RigPose.new(model)
	for key, cf in e.rest do
		rig.base[key] = cf
	end
	e.rig = rig
	e.dims = {
		torso = size(model, "UpperTorso", V(2, 1.6, 1)),
		head = size(model, "Head", V(1.2, 1.2, 1.2)),
		thigh = size(model, "RightUpperLeg", V(0.8, 1.6, 0.8)),
		hand = size(model, "RightHand", V(0.3, 0.6, 0.6)),
	}
	e.sig = signature(model, e.rest)
	return true
end

--- The server's pose, with the neck as the style's own: where every update
--- starts from (seated rigs), or zero offsets (leaners and sleepers).
function Body.reset(e: Entry)
	local out = e.out
	if e.kind == "seat" then
		for _, key in e.keys do
			out[key] = e.base[key]
		end
	else
		for _, key in e.keys do
			out[key] = ZERO
		end
	end
	out.neck = ZERO
	e.wristR = nil
	e.wristL = nil
end

--- Write `out`. Seated rigs: absolute angles from rest, neck as an offset on
--- its Transform. Others: offsets on the server's frames.
function Body.write(e: Entry)
	local out, h, motor = e.out, e.h, e.motor
	local seat = e.kind == "seat"
	local ref = if seat then e.rest else e.orig
	for _, key in e.keys do
		local cf = ref[key] * jointAngles(key, out[key] or ZERO)
		if key == "rW" and e.wristR then
			cf *= e.wristR
		elseif key == "lW" and e.wristL then
			cf *= e.wristL
		end
		setFrame(h[key], motor[key], cf)
	end
	if seat and e.neckJ then
		local cf = jointAngles("neck", out.neck or ZERO)
		e.neckCF = cf;
		(e.neckJ :: any).Transform = cf
	end
	e.dirty = true
end

--- Write the neck's Transform again. Cheap, done every frame for rigs on
--- screen between their updates, in case anything clears Transforms.
function Body.holdNeck(e: Entry)
	local j = e.neckJ
	if j and e.dirty then
		(j :: any).Transform = e.neckCF
	end
end

--- Put the server's pose back.
function Body.release(e: Entry)
	if not e.dirty then
		return
	end
	e.dirty = false
	for _, key in e.keys do
		local h = e.h[key]
		if h.Parent then
			setFrame(h, e.motor[key], e.orig[key])
		end
	end
	local j = e.neckJ
	if j and j.Parent then
		(j :: any).Transform = CFrame.identity
	end
end

return Body
