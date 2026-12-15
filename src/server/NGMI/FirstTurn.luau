--!strict
--------------------------------------------------------------------------------
-- NGMI/FirstTurn.luau
-- Midnight. The Director fires the FirstTurn bus with a human's root part;
-- the ambient hacker at the desk nearest them (within RANGE, in view if one
-- is) gets up behind their chair, screams the line and turns over about
-- eight seconds, then becomes the night's first live Crunch on that spot.
--
-- The turning body is the hacker's own rig, posed from the server through
-- RigPose (the same unravel NGMIChoreo gives the night transition's cast) and
-- grown with NGMIMutation. While it turns, ReplicatedStorage.Night holds an
-- ObjectValue "FirstTurn" pointing at it, for Cinematics to aim a look-at
-- hint; the value is cleared when the Crunch takes over.
--
-- With no hacker in range (an empty lab), one walks in from nowhere: a fresh
-- crowd rig a few strides in front of the player turns instead.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local NGMIChoreo = require(Shared:WaitForChild("NGMIChoreo"))
local RigPose = require(Shared:WaitForChild("RigPose"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local Server = script.Parent.Parent
local RigFactory = require(Server:WaitForChild("RigFactory"))
local AmbientNight = require(Server:WaitForChild("Ambient"):WaitForChild("Night"))
local Core = require(script.Parent:WaitForChild("Core"))
local Body = require(script.Parent:WaitForChild("Body"))

local FirstTurn = {}

local RANGE = 25
local SCREAM = "\"I'm... I'm NOT GONNA MAKE IT!!\"" -- the night transition's line (Audio/Library)
local SCREAM_AT = 0.5
local UNRAVEL_AT = 1.6
local TOTAL = 8
local GROWN = 0.8 -- progress it reaches; the Crunch's style starts from here
local STEP = 1 / 15 -- seconds between server pose writes
local LEVEL_H = 18
local V = Vector3.new

local runId = 0
local turning: Model? = nil
local pointer: ObjectValue? = nil

local function publish(model: Model?)
	local night = ReplicatedStorage:FindFirstChild("Night")
	if not night then
		return
	end
	local value = pointer
	if not (value and value.Parent == night) then
		local found = night:FindFirstChild("FirstTurn")
		if found and found:IsA("ObjectValue") then
			value = found
		else
			value = Instance.new("ObjectValue")
			value.Name = "FirstTurn"
			value.Parent = night
		end
		pointer = value
	end
	if value then
		value.Value = model
	end
end

--- Clutching the head, folding forward: the seconds before the line.
local function breakdown(t: number, phase: number): RigPose.Pose
	local u = math.clamp(t / 0.8, 0, 1)
	local shake = RigPose.noise(phase, 1, t * 9) * 6
	return {
		waist = V(34 * u, shake * 0.4, 0),
		neck = V(24 * u, shake, 0),
		rS = V(118 * u, 0, -18 * u),
		lS = V(118 * u, 0, 18 * u),
		rE = V(-128 * u, 0, 0),
		lE = V(-128 * u, 0, 0),
		rK = V(14 * u, 0, 0),
		lK = V(14 * u, 0, 0),
	}
end

--- A hacker to turn, standing, and the floor spot the Crunch will take.
local function cast(hrp: BasePart): (Model?, CFrame)
	local desk = AmbientNight.nearestDesk(hrp.Position, RANGE, hrp.Parent)
	local model: Model
	local hum: Humanoid?
	local spot: CFrame
	if desk and desk.model.Parent then
		model = desk.model
		hum = desk.hum
		spot = AmbientNight.standSpot(model)
		AmbientNight.claim(model)
		AmbientNight.unpose(desk)
	else
		local look = hrp.CFrame.LookVector
		local flat = V(look.X, 0, look.Z)
		flat = if flat.Magnitude > 0.1 then flat.Unit else V(0, 0, -1)
		local reach = 10
		local hit = workspace:Raycast(hrp.Position, flat * (reach + 2))
		if hit then
			reach = math.max(3, hit.Distance - 2.5)
		end
		local level = math.clamp(math.floor((hrp.Position.Y + 2) / LEVEL_H), 0, 2)
		local at = V(hrp.Position.X, level * LEVEL_H + 1, hrp.Position.Z) + flat * reach
		spot = CFrame.new(at)
		local made, madeHum = RigFactory.create()
		RigFactory.applyHair(made, math.random(0, 999999))
		madeHum.EvaluateStateMachine = false
		made.Parent = workspace:FindFirstChild("AmbientPeople") or workspace
		model = made
		hum = madeHum
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		model:Destroy()
		return nil, spot
	end
	root.Anchored = true
	-- stand on the floor at the spot, facing the player
	local hip = if hum then hum.HipHeight else 2
	local feet = spot.Position - V(0, 1, 0)
	local stand = feet + V(0, hip + root.Size.Y / 2, 0)
	local toward = V(hrp.Position.X, stand.Y, hrp.Position.Z)
	local rootCF = if (toward - stand).Magnitude > 0.5 then CFrame.lookAt(stand, toward) else CFrame.new(stand)
	model:PivotTo(rootCF * root.CFrame:ToObjectSpace(model:GetPivot()))
	return model, CFrame.new(spot.Position) * rootCF.Rotation
end

--- Stage the turn beside `hrp`. `done` gets the Crunch (or nil if the night
--- ended first). Core.pending counts the body as alive while it turns.
function FirstTurn.run(hrp: BasePart, done: (Core.Entity?) -> ())
	runId += 1
	local my = runId
	Core.pending += 1
	local model, spot = cast(hrp)
	if not model then
		Core.pending = math.max(0, Core.pending - 1)
		done(Body.spawn("crunch", spot, GROWN))
		return
	end
	turning = model
	publish(model)

	local head = model:FindFirstChild("Head")
	local rig = RigPose.new(model)
	local actor: NGMIChoreo.Actor = { phase = math.random() * 6, rate = 1, amp = 1 }
	local unravel = NGMIChoreo.CLIP.unravel
	local mutateAt = UNRAVEL_AT + (unravel.mutateAt or 0.95)
	local screamed, mutated = false, false
	local t, sinceWrite, shown = 0, 0, 0
	local style = NightConfig.Monsters.style.crunch

	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function(dt: number)
		if my ~= runId or not model.Parent then
			conn:Disconnect()
			return
		end
		t += dt
		sinceWrite += dt
		if not screamed and t >= SCREAM_AT then
			screamed = true
			AudioPlayer.voice(SCREAM, "hacker", { parent = head, maxDistance = 140, volume = 1.4 })
		end
		if not mutated and t >= mutateAt then
			mutated = true
			pcall(NGMIMutation.apply, model, 1, { style = style, progress = 0 })
			AudioPlayer.play("sfx_turn_transform", { parent = head, maxDistance = 120 })
		end
		if sinceWrite >= STEP then
			local ok, pose = pcall(function(): RigPose.Pose
				if t < UNRAVEL_AT then
					return breakdown(t, actor.phase)
				elseif t < UNRAVEL_AT + unravel.length then
					return unravel.fn(t - UNRAVEL_AT, actor)
				end
				return NGMIChoreo.idle(t, actor)
			end)
			if ok then
				rig:apply(pose, sinceWrite, 16)
			end
			sinceWrite = 0
			if mutated then
				local p = GROWN * math.clamp((t - mutateAt) / (TOTAL - 0.4 - mutateAt), 0, 1)
				if p - shown >= 0.04 or (p >= GROWN and shown < GROWN) then
					shown = p
					NGMIMutation.setProgress(model, p)
				end
			end
		end
		if t >= TOTAL then
			conn:Disconnect()
			turning = nil
			publish(nil)
			model:Destroy()
			Core.pending = math.max(0, Core.pending - 1)
			local e = Body.spawn("crunch", spot, GROWN)
			-- It wakes from the turn dazed: a few seconds stood still, then it
			-- backs off before hunting. The player at the next desk gets a fair
			-- start instead of being downed where they sit.
			if e and Core.alive(e) then
				Core.transition(e, "STUNNED", nil)
			end
			Core.say(e, "Shh. Somebody's typing.", 2.5)
			done(e)
		end
	end)
end

--- The night ended: drop a turn in progress.
function FirstTurn.reset()
	runId += 1
	publish(nil)
	if turning and turning.Parent then
		turning:Destroy()
	end
	turning = nil
end

return FirstTurn
