--!strict
--------------------------------------------------------------------------------
-- CrowdAnimator.client.luau
-- Brings the ambient crowd (AmbientPopulation, Ambient/Seats) to life on this
-- client: desk typists, lounge sitters and their conversations, wall
-- leaners, sleepers. The motion itself lives in Crowd/: Typing, Tired
-- (gestures that come more often as the night goes on), Lounge (everyone
-- else), on Body (joint reads and writes) and Solver (arm solves spread over
-- frames). This script owns the one loop and keeps its cost bounded:
--   * rigs are found by tag (SeatIdle, CrowdLeaner, CrowdSleeper) and their
--     positions cached: every crowd rig is anchored
--   * a sweep checks 40 rigs a frame against the camera (all ~470 in about
--     0.2 s); only rigs within RANGE are active, and only those on screen
--     move
--   * near rigs update every frame, mid-range every 2nd, far every 4th, and
--     never more than MAX_UPDATES in one frame
--   * a rig's joints are read once, when it first comes near (a time budget
--     a frame); arm solves run as jobs under their own time budget
--   * pose buffers are reused: an update allocates no tables
-- Nothing here replicates. Rigs leaving range get the server's pose back.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Crowd = script.Parent:WaitForChild("Crowd")
local Body = require(Crowd:WaitForChild("Body"))
local Solver = require(Crowd:WaitForChild("Solver"))
local Tired = require(Crowd:WaitForChild("Tired"))
local Typing = require(Crowd:WaitForChild("Typing"))
local Lounge = require(Crowd:WaitForChild("Lounge"))
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

type Entry = Body.Entry

local TAGS = { SeatIdle = "seat", CrowdLeaner = "lean", CrowdSleeper = "sleep" }
local FOLDER = "AmbientPeople"

local RANGE = 80 -- studs from the camera to start moving
local RELEASE = 92 -- and to hand the pose back
local NEAR = 30 -- every frame inside this
local MID = 55 -- every 2nd frame inside this, every 4th beyond
local MARGIN = 4 -- studs of body around the root for the on-screen test
local SWEEP_PER_FRAME = 40
local MAX_UPDATES = 48
local BUILD_BUDGET = 0.0004 -- seconds a frame reading new rigs
local SOLVE_BUDGET = 0.0006 -- seconds a frame on arm solves
local SETTLE = 1 -- seconds after a rig's tag arrives before its pose is read

local all: { Entry } = {}
local byModel: { [Model]: Entry } = {}
local active: { Entry } = {}
local buildQueue: { Entry } = {}

local frame = 0
local startAt = 1 -- where the next frame's update pass begins
local sweepAt = 1
local people: Instance? = nil

--------------------------------------------------------------------------------
-- Registry
--------------------------------------------------------------------------------

local function register(inst: Instance, kind: string)
	if not inst:IsA("Model") or byModel[inst] then
		return
	end
	local root = inst:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local e = Body.new(inst, kind, root.CFrame, os.clock())
	byModel[inst] = e
	table.insert(all, e)
end

local function unregister(inst: Instance)
	local e = byModel[inst :: Model]
	if e then
		byModel[inst :: Model] = nil
		e.dead = true -- dropped from the lists by the sweep
	end
end

for tag, kind in TAGS do
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		register(inst, kind)
	end)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(unregister)
	for _, inst in CollectionService:GetTagged(tag) do
		register(inst, kind)
	end
end

local function activate(e: Entry)
	e.active = true
	table.insert(active, e)
	e.ai = #active
	if not e.built and not e.failed and not e.queued then
		e.queued = true
		table.insert(buildQueue, e)
	end
end

local function deactivate(e: Entry)
	if e.built and e.model.Parent then
		Body.release(e)
	end
	e.active = false
	local i, last = e.ai, active[#active]
	active[i] = last
	last.ai = i
	active[#active] = nil
	e.ai = 0
end

--- Check a slice of every registered rig against the camera's distance.
local function sweep(camPos: Vector3)
	for _ = 1, SWEEP_PER_FRAME do
		local n = #all
		if n == 0 then
			return
		end
		if sweepAt > n then
			sweepAt = 1
		end
		local e = all[sweepAt]
		if e.dead or not e.model.Parent then
			e.dead = true
			if e.active then
				deactivate(e)
			end
			all[sweepAt] = all[n]
			all[n] = nil
		else
			local d = (e.pos - camPos).Magnitude
			if not e.active and d < RANGE then
				activate(e)
			elseif e.active and d > RELEASE then
				deactivate(e)
			end
			sweepAt += 1
		end
	end
end

local function build(e: Entry, now: number)
	e.queued = false
	if e.dead then
		return
	end
	local ok, built = pcall(Body.build, e)
	if not (ok and built) then
		e.failed = true
		if not ok then
			warn("[CrowdAnimator] " .. tostring(built))
		end
		return
	end
	if e.kind == "seat" then
		Typing.init(e, now)
		Tired.init(e, now)
	end
	Lounge.init(e, all, now)
	e.built = true
	e.lastT = now
end

local function runBuilds(now: number)
	local start = os.clock()
	local n = #buildQueue
	local i = 1
	while i <= n and os.clock() - start < BUILD_BUDGET do
		local e = buildQueue[i]
		if now - e.since < SETTLE and not e.dead then
			i += 1 -- its pose may not have arrived yet
		else
			table.remove(buildQueue, i)
			n -= 1
			build(e, now)
		end
	end
end

--------------------------------------------------------------------------------
-- Fatigue: rarer gestures by day, more as the night goes on
--------------------------------------------------------------------------------

local Phase = GameConfig.Phase
local phase = Phase.LOBBY
local clock: number? = nil

local function updateFatigue()
	local f = 0.35
	local c = clock
	if phase == Phase.DAY1 then
		f = 0.15 + 0.15 * (if c then math.clamp((c - 18) / 3, 0, 1) else 0)
	elseif phase == Phase.DAY2 then
		f = 0.45 + 0.55 * (if c then math.clamp((c - 9) / 15, 0, 1) else 0.5)
	elseif phase == Phase.NIGHT2 then
		f = 0.9 -- 11:58 PM on the last night: everyone at a desk is flagging
	end
	Tired.fatigue = f
end
updateFatigue()

task.spawn(function()
	local value = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if value and value:IsA("IntValue") then
		phase = value.Value
		updateFatigue()
		value.Changed:Connect(function(v: number)
			phase = v
			clock = nil
			updateFatigue()
		end)
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
	local sync = remotes and remotes:WaitForChild("PhaseTimerSync", 30)
	if sync and sync:IsA("RemoteEvent") then
		sync.OnClientEvent:Connect(function(data: any)
			if typeof(data) == "table" and typeof(data.gameClockTime) == "number" then
				clock = data.gameClockTime
				if typeof(data.currentPhase) == "number" then
					phase = data.currentPhase
				end
				updateFatigue()
			end
		end)
	end
end)

--------------------------------------------------------------------------------
-- Loop
--------------------------------------------------------------------------------

local function update(e: Entry, now: number)
	local dt = math.clamp(now - e.lastT, 0, 0.25)
	e.lastT = now
	Body.reset(e)
	if e.kind == "seat" then
		local sleeping = e.style == "asleep" or e.style == "dozing"
		if not sleeping then
			local g = e.group
			Tired.update(e, now, g ~= nil and g.speaker == e)
		end
		if e.typing then
			Lounge.idle(e, now, dt)
			Typing.update(e, now, dt)
		else
			Lounge.seated(e, now, dt)
		end
		if not sleeping then
			Tired.apply(e, now)
		end
	elseif e.kind == "lean" then
		Lounge.lean(e, now, dt)
	else
		Lounge.bag(e, now)
	end
	Body.write(e)
end

RunService.PreSimulation:Connect(function()
	frame += 1
	-- The night transition films with the crowd parked outside the workspace.
	if not (people and people.Parent) then
		people = workspace:FindFirstChild(FOLDER)
	end
	if not (people and people.Parent == workspace) then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local now = os.clock()
	local camCF = camera.CFrame
	local camPos = camCF.Position
	local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
	local view = camera.ViewportSize
	local tanH = tanV * (if view.Y > 0 then view.X / view.Y else 16 / 9)

	sweep(camPos)
	if buildQueue[1] then
		runBuilds(now)
	end
	if Solver.pending() > 0 then
		Solver.step(SOLVE_BUDGET)
	end

	local n = #active
	if n == 0 then
		return
	end
	local updates = 0
	local first = if startAt > n then 1 else startAt
	startAt = first
	for k = 0, n - 1 do
		local i = (first + k - 1) % n + 1
		local e = active[i]
		if not e.built or e.dead then
			continue
		end
		local rel = camCF:PointToObjectSpace(e.pos)
		local z = -rel.Z
		if z < -MARGIN or math.abs(rel.X) > z * tanH + MARGIN or math.abs(rel.Y) > z * tanV + MARGIN then
			continue -- off screen: hold the last pose
		end
		local d = (e.pos - camPos).Magnitude
		local rate = if d < NEAR then 1 elseif d < MID then 2 else 4
		if (frame + e.slot) % rate ~= 0 then
			Body.holdNeck(e)
		elseif updates >= MAX_UPDATES then
			-- out of budget: this one goes first next frame
			startAt = i
			break
		else
			updates += 1
			update(e, now)
		end
	end
end)
