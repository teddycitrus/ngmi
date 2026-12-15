--!strict
--------------------------------------------------------------------------------
-- NGMIAnimator.client.luau
-- Procedural, deliberately wrong body language for every NGMI, plus its voice.
--
-- The server builds NGMIs from blank R15 rigs (NGMIController) and replicates
-- its AI state as "AIState", the hunted player as "TargetUserId", each
-- telegraphed attack as "AttackKind" + "AttackSeq", and a whiffed one as
-- "AttackMissSeq". This script poses the joints locally every frame through
-- RigPose; the edits never replicate, so the animation costs no bandwidth.
--
--   * Stalk (PATROL / LOST): a limp per style, a dead arm on a lagging
--     spring, stutter-step freezes, head-tilt snaps, panting or dead
--     stillness, and the head turning to stare at the nearest player while
--     the body walks on (NGMI/Motion).
--   * Alert: rigid, head on you, then the screech.
--   * Chase: bent double and leaning harder as it mutates, the head locked on
--     you, arms trailing, reaching or flailing by style.
--   * Attack: keyed swipes and the lunge timed off GameConfig, the same
--     numbers the server times its hits off (NGMI/Attacks); a whiff stumbles.
--   * Crawl: bloom drops to all fours late in its mutation and pounces
--     (NGMI/Crawl).
--   * Sprayed: a violent recoil, arms up over the face, then a cowering run.
--
-- Under everything sits the style's twist (NGMIMutation.twistOf) and its
-- tremor, both weighted by mutation progress, and the stop-motion stutter.
--
-- Cost: one reused pose buffer per rig, no tables built per frame. NGMIs past
-- CULL_DISTANCE are not posed; off-screen or far ones update at a reduced rate.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local RigPose = require(Shared:WaitForChild("RigPose"))
local NGMIFit = require(Shared:WaitForChild("NGMIFit"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local NGMIVoice = require(script.Parent:WaitForChild("NGMIVoice"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local NGMI = script.Parent:WaitForChild("NGMI")
local Buf = require(NGMI:WaitForChild("Buf"))
local Poses = require(NGMI:WaitForChild("Poses"))
local Motion = require(NGMI:WaitForChild("Motion"))
local Attacks = require(NGMI:WaitForChild("Attacks"))
local Crawl = require(NGMI:WaitForChild("Crawl"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local NGMIStunned = Remotes:WaitForChild("NGMIStunned") :: RemoteEvent

type Pose = RigPose.Pose
type Rig = Poses.Rig
local V = Vector3.new

--------------------------------------------------------------------------------
-- Tunables
--------------------------------------------------------------------------------

local CULL_DISTANCE = 140
local FULL_RATE_DISTANCE = 12 -- always every frame inside this
local FAR_DISTANCE, FAR_INTERVAL = 60, 1 / 20
local OFFSCREEN_DOT, OFFSCREEN_INTERVAL = 0.45, 1 / 8
local MAX_STEP = 0.25

local STRIDE_LENGTH = 4.2 -- studs per full gait cycle at a stalk
local SPRINT_STRIDE = 7.5
local CRAWL_STRIDE, CRAWL_MAX_HZ = 8, 3.2
local SHARPNESS = 16 -- pose smoothing
local SHARPNESS_ATTACK = 50 -- high, so the keyed timing and trembles read
local SHARPNESS_SNAP = 40
local SHARPNESS_POP = 80

local SNAP_MIN, SNAP_MAX = 0.35, 2.4 -- random head snap interval
local STUMBLE_MIN, STUMBLE_MAX = 4, 9
local STUMBLE_LENGTH = 0.65

local STUTTER_MIN_GAP, STUTTER_MAX_GAP = 4, 9
local STUTTER_FPS = 9
local FREEZE_CHANCE = 0.25

local SCREECH_LENGTH = 0.55
local FLINCH_LENGTH = 0.55

local CRAWL_FROM = 0.75 -- MutationProgress at which a crawler goes down
local CRAWL_RATE = 3
local CRAWL_STATES: { [string]: boolean } = { PATROL = true, LOST = true, CHASE = true, ALERT = true }

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

local rigs: { [Model]: Rig } = {}
local rng = Random.new()

-- Player heads the NGMIs can stare at, refreshed twice a second (players in a
-- hiding spot are left out, so a stare never gives a closet away).
local heads: { BasePart } = {}
local nextHeads = 0

local function refreshHeads(now: number)
	nextHeads = now + 0.5
	table.clear(heads)
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local h = char and char:FindFirstChild("Head")
		if h and h:IsA("BasePart") and not plr:GetAttribute("Hiding") then
			table.insert(heads, h)
		end
	end
end

-- Footsteps: every NGMI in earshot thuds in time with its ground speed, so a
-- player can hear one coming before it rounds the corner. The blind Crunch
-- is the heaviest; that is its whole tell.
local STEP_HEAR = 70
local STEP_MIN_SPEED = 2
local stepAcc: { [Model]: number } = {}

local function playStep(model: Model, root: BasePart)
	local heavy = model:GetAttribute("NGMIType") == "crunch"
	AudioPlayer.playAny("sfx_ngmi_step_", {
		parent = root,
		volume = if heavy then 1.1 else 0.7,
		speed = (if heavy then 0.78 else 1) * (0.94 + math.random() * 0.12),
		maxDistance = STEP_HEAR,
	})
end

local function drop(model: Model)
	stepAcc[model] = nil
	local r = rigs[model]
	if r and r.voice then
		r.voice:destroy()
	end
	rigs[model] = nil
end

local function register(model: Model)
	if rigs[model] or not model:IsA("Model") then
		return
	end
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not (root and root:IsA("BasePart")) then
		return
	end
	-- Joints replicate with the model, but give stragglers a moment.
	local poser = RigPose.new(model)
	local deadline = os.clock() + 5
	while next(poser.J) == nil and os.clock() < deadline do
		task.wait(0.2)
		poser = RigPose.new(model)
	end
	if next(poser.J) == nil then
		return
	end
	-- arms hang at the thighs on this body, so the poses read as written
	NGMIFit.armsIn(poser)
	if not model:IsDescendantOf(workspace) then
		return
	end

	local style = NGMIMutation.styleOf(model)
	local now = os.clock()
	local r = Poses.newRig(model, root, poser, style, Motion.profile(style.key), NGMIVoice.attach(model), rng)
	r.nextSnap = now + rng:NextNumber(SNAP_MIN, SNAP_MAX)
	r.nextStumble = now + rng:NextNumber(STUMBLE_MIN, STUMBLE_MAX)
	r.nextStutter = now + rng:NextNumber(STUTTER_MIN_GAP, STUTTER_MAX_GAP)
	if r.prof.crawl then
		r.kit = Crawl.build(r)
	end
	rigs[model] = r

	model:GetAttributeChangedSignal("AttackSeq"):Connect(function()
		local kind = model:GetAttribute("AttackKind") :: string?
		r.attackKind = kind
		r.attackAt = os.clock()
		r.missed = false
		-- a crawler's lunge is the pounce; the keys carry the crawl from here
		r.pounce = kind == "lunge" and r.kit ~= nil and r.crawl > 0.5
		if r.pounce then
			r.crawl = 0
		end
		local voice = r.voice
		if voice then
			voice:play(if kind == "lunge" then "lunge" else "snarl")
			-- the claw's whoosh lands on the strike, the server's timing
			local windup = kind and GameConfig.NGMI.attackWindup[kind]
			if windup then
				task.delay(windup, function()
					if r.voice == voice and not r.missed then
						voice:play("swing")
					end
				end)
			end
		end
	end)
	model:GetAttributeChangedSignal("AttackMissSeq"):Connect(function()
		if model:GetAttribute("AttackMissSeq") == model:GetAttribute("AttackSeq") then
			r.missed = true
		end
	end)
	model:GetAttributeChangedSignal("AIState"):Connect(function()
		local state = model:GetAttribute("AIState") :: string?
		r.state = state
		r.stateAt = os.clock()
		r.nextRefresh = 0 -- pick up the new target now
		if r.voice then
			if state == "ALERT" then
				r.voice:play("screech")
			elseif state == "CHASE" then
				r.voice:play("snarl")
			end
		end
	end)
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then
			drop(model)
		end
	end)
end

--------------------------------------------------------------------------------
-- Per-rig update
--------------------------------------------------------------------------------

--- The standing body for the current state, into out. Returns the stare
--- weight, whether the stare is urgent, and the smoothing sharpness.
local function standing(out: Pose, r: Rig, k: number, speed: number, dt: number, now: number): (number, boolean, number)
	local state = r.state
	local stateT = now - r.stateAt
	if state == "CHASE" then
		Motion.chase(out, r, math.max(k, 0.5), now)
		return 1, true, SHARPNESS
	elseif state == "ALERT" then
		-- rigid for a beat with the head on you, then the screech
		local u = math.clamp((stateT - 0.08) / 0.12, 0, 1) * Buf.window(stateT - 0.08, SCREECH_LENGTH + 0.2) ^ 0.4
		local e = u * u * (3 - 2 * u)
		Motion.stalk(out, r, 0, speed, dt, now, 1 - e)
		Buf.add(out, Poses.SCREECH, e)
		Poses.tremor(out, r, now, 3 + 9 * u, 20)
		return 1 - 0.7 * u, true, 24
	elseif state == "ATTACK" then
		-- between strikes: the coiled stance, panting, staring
		Poses.stance(out, now)
		Motion.breath(out, r, now, 1.4)
		local snapping = Motion.tilt(out, r, now, 0.6)
		return 1, true, if snapping then SHARPNESS_SNAP else SHARPNESS
	elseif state == "RETREAT" or state == "STUNNED" then
		Poses.sprintBody(out, r, math.max(k, 0.4), now, 1)
		Poses.flailArms(out, r, now, 1)
		Buf.add(out, Poses.COWER, 1)
		out.waist = V(24, 0, 0)
		return 0, false, SHARPNESS
	end

	-- PATROL / LOST: the stalk, the head snapping around unless it stares
	Motion.stalk(out, r, k, speed, dt, now, 1)
	Motion.breath(out, r, now, 1)
	local snapping = Motion.tilt(out, r, now, 1)
	local free = 1 - r.gazeW
	if state == "LOST" then
		out.neck += V(-10, r.head.Y * 1.3, r.head.Z * 0.5) * free
	else
		out.neck += r.head * free
	end

	-- stumble: the torso pitches, a leg shoots out to catch it
	if k > 0.3 and now >= r.nextStumble then
		r.stumbleAt = now
		r.nextStumble = now + rng:NextNumber(STUMBLE_MIN, STUMBLE_MAX)
	end
	local st = Buf.window(now - r.stumbleAt, STUMBLE_LENGTH)
	if st > 0 then
		out.waist += V(26 * st, 0, 10 * st)
		out.rH += V(-38 * st, 0, 0)
		out.lK += V(30 * st, 0, 0)
		out.rS += V(40 * st, 0, 30 * st)
		out.lS += V(50 * st, 0, -20 * st)
		out.rootPos += V(0, -0.45 * st, 0)
	end
	local hunting = state == "LOST"
	return if hunting then 1 else Motion.stareWeight(r), hunting, if snapping then SHARPNESS_SNAP else SHARPNESS
end

local function updateRig(r: Rig, dt: number, now: number, camDist: number)
	local state = r.state
	local vel = r.root.AssemblyLinearVelocity
	local speed = V(vel.X, 0, vel.Z).Magnitude

	-- voice first, so a click burst can drive the head this frame
	if r.voice and r.voice:update(dt, state, camDist) == "click" then
		r.rattleAt = now
	end
	if now >= r.nextRefresh then
		Motion.refresh(r, now, heads)
	end

	local attackT = now - r.attackAt
	local attacking = false
	if r.attackKind then
		if attackT < Attacks.length(r) then
			attacking = true
		else
			r.attackKind = nil
			r.pounce = false
		end
	end

	-- Stop-motion stutter: the pose holds (freeze) or refreshes at ~9 fps for
	-- a beat while the body keeps sliding, so it reads as frames missing.
	-- Never during an attack, where the timing has to read.
	if now >= r.nextStutter then
		r.stutterUntil = now + rng:NextNumber(0.25, 0.6)
		r.nextStutter = r.stutterUntil + rng:NextNumber(STUTTER_MIN_GAP, STUTTER_MAX_GAP) / r.style.stutter
		r.freezing = rng:NextNumber() < FREEZE_CHANCE
	end
	if now < r.stutterUntil and not attacking then
		if r.freezing or now - r.lastApply < 1 / STUTTER_FPS then
			return
		end
		dt = now - r.lastApply
	end
	r.lastApply = now

	local stalking = not attacking and (state == "PATROL" or state == "LOST" or state == nil)
	local sprinting = state == "CHASE" or state == "RETREAT"

	-- crawlers go down late in their mutation, and come up to fight or flee
	local kit = r.kit
	local wantCrawl = kit ~= nil and not attacking and r.progress >= CRAWL_FROM and CRAWL_STATES[state or ""] == true
	r.crawl += ((if wantCrawl then 1 else 0) - r.crawl) * (1 - math.exp(-CRAWL_RATE * dt))
	if r.crawl < 0.01 then
		r.crawl = 0
	elseif r.crawl > 0.99 then
		r.crawl = 1
	end
	local crawl = r.crawl

	local stride = if crawl > 0.5 then CRAWL_STRIDE elseif sprinting then SPRINT_STRIDE else STRIDE_LENGTH
	Motion.advanceGait(r, speed, dt, now, stride, stalking, if crawl > 0.5 then CRAWL_MAX_HZ else math.huge)
	local k = math.clamp(speed / (if sprinting then 18 else 9), 0, 1)

	-- random head snaps, for when nobody is close enough to stare at
	if now >= r.nextSnap then
		r.nextSnap = now + rng:NextNumber(SNAP_MIN, SNAP_MAX)
		r.head = V(rng:NextNumber(-20, 25), rng:NextNumber(-60, 60), rng:NextNumber(-30, 30))
		if rng:NextNumber() < 0.3 then
			r.rattleAt = now
		end
	end

	local out = r.pose
	Buf.clear(out)
	local sharp = SHARPNESS
	local stare, lockOn, urgent = 0, false, false
	if attacking then
		Attacks.pose(out, r, attackT, now)
		sharp = SHARPNESS_ATTACK
		stare, lockOn = Attacks.gaze(r, attackT)
		urgent = true
	else
		if crawl < 1 then
			stare, urgent, sharp = standing(out, r, k, speed, dt, now)
			if crawl > 0 then
				Buf.scale(out, 1 - crawl)
			end
		end
		if crawl > 0 and kit then
			Crawl.pose(out, r, kit, math.clamp(speed / 8, 0, 1), crawl)
			Motion.breath(out, r, now, crawl)
			if crawl >= 1 then
				local hunting = state == "CHASE" or state == "ALERT" or state == "LOST"
				stare, urgent = if hunting then 1 else Motion.stareWeight(r), hunting
			end
		end
	end

	-- the clicker rattle rides on whatever the head is doing
	local rt = now - r.rattleAt
	if rt < Poses.RATTLE_LENGTH then
		out.neck += Poses.rattle(rt)
	end

	-- sprayed: violent recoil over the top of everything
	local ft = now - r.flinchAt
	if ft < FLINCH_LENGTH then
		local f = Buf.window(ft, FLINCH_LENGTH) ^ 0.5
		Buf.scale(out, 1 - f)
		Buf.add(out, Poses.FLINCH, f)
		Poses.tremor(out, r, now, 14 * f, 24)
		stare = 0
		sharp = 30
	end

	Buf.add(out, r.twist, 1)
	Motion.gaze(r, dt, stare, lockOn, urgent)
	Motion.applyGaze(out, r)

	-- constant tremor, stronger as it mutates; dead still when a still style
	-- stands with nobody to hunt
	local tremor = r.style.tremor
	local still = r.prof.still and stalking and speed < 0.6
	local deg = tremor[1] * (0.4 + 0.6 * r.intensity) * (if still then 0.1 else 1)
	Poses.tremor(out, r, now, deg, tremor[2])
	if not attacking and Motion.pop(out, r, now) then
		sharp = SHARPNESS_POP
	end

	r.lastSpeed = speed
	r.rig:apply(out, dt, sharp)
end

--------------------------------------------------------------------------------
-- Main loop
--------------------------------------------------------------------------------

RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	local camCF = workspace.CurrentCamera.CFrame
	local camPos, look = camCF.Position, camCF.LookVector
	dt = math.min(dt, 1 / 15)
	if now >= nextHeads then
		refreshHeads(now)
	end
	for model, r in rigs do
		if not r.root.Parent then
			drop(model)
			continue
		end
		local offset = r.root.Position - camPos
		local d = offset.Magnitude
		if d <= STEP_HEAR then
			local v = r.root.AssemblyLinearVelocity
			local speed = V(v.X, 0, v.Z).Magnitude
			if speed > STEP_MIN_SPEED then
				local acc = (stepAcc[model] or 0) + dt
				if acc >= math.clamp(3.4 / speed, 0.26, 0.75) then
					acc = 0
					playStep(model, r.root)
				end
				stepAcc[model] = acc
			else
				stepAcc[model] = 0
			end
		end
		if d > CULL_DISTANCE then
			r.acc = 0
			continue
		end
		r.acc += dt
		-- behind the camera or far away: a few updates a second is plenty
		local interval = 0
		if d > FULL_RATE_DISTANCE then
			if offset:Dot(look) < d * OFFSCREEN_DOT then
				interval = OFFSCREEN_INTERVAL
			elseif d > FAR_DISTANCE then
				interval = FAR_INTERVAL
			end
		end
		if r.acc >= interval then
			updateRig(r, math.min(r.acc, MAX_STEP), now, d)
			r.acc = 0
		end
	end
end)

NGMIStunned.OnClientEvent:Connect(function(model: Instance)
	local r = if typeof(model) == "Instance" and model:IsA("Model") then rigs[model] else nil
	if r then
		r.flinchAt = os.clock()
		r.attackKind = nil
		r.pounce = false
		if r.voice then
			r.voice:play("pain")
		end
	end
end)

CollectionService:GetInstanceAddedSignal("NGMI"):Connect(function(inst)
	if inst:IsA("Model") then
		task.spawn(register, inst)
	end
end)

CollectionService:GetInstanceRemovedSignal("NGMI"):Connect(function(inst)
	if inst:IsA("Model") then
		drop(inst)
	end
end)

for _, inst in CollectionService:GetTagged("NGMI") do
	if inst:IsA("Model") then
		task.spawn(register, inst)
	end
end

print("[NGMIAnimator] Initialised - clicker locomotion, attacks and voices ready")
