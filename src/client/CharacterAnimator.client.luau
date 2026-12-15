--!strict
--------------------------------------------------------------------------------
-- CharacterAnimator.client.luau
-- Procedural layer on top of the default Roblox animations for every player
-- character (local and remote):
--
--   * Crouch: knees, hips and ankles fold smoothly, the torso tips forward.
--     The local player also lowers HipHeight, which drops the root (and the
--     first-person camera with it); physics ownership replicates that drop.
--     Remote players are posed from the "Crouching" character attribute that
--     CrouchReplicator mirrors from the server.
--   * Movement lean: the upper body leans into acceleration direction and rolls
--     into strafes, eased so starts and stops read as weight, not snaps.
--   * Downed (player attribute "Downed", set by SurvivalManager): the body
--     tips onto its front and drags itself along on its arms, hips near the
--     floor.
--   * Turned swipe (character attribute "SwipeSeq", ticked by the server on
--     every accepted swing): the right arm rakes across.
--
-- A joint is posed as base * offset on its Motor6D C0 or, on avatars built
-- with AnimationConstraints (no Motor6D, see HANDOFF 3.1), on the constraint's
-- Attachment0, which is the exact counterpart. The default Animator layers on
-- top either way, and edits made on a client never replicate.
--
-- R15 only for the joint work. R6 rigs still get the HipHeight crouch.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer

--------------------------------------------------------------------------------
-- Tunables
--------------------------------------------------------------------------------

local CROUCH_HIP_FACTOR = 0.6 -- crouched HipHeight as a share of standing
local CROUCH_SMOOTH = 9
local CROUCH_TORSO_TIP = math.rad(14)

local LEAN_SMOOTH = 6
local LEAN_FORWARD_PER_STUD = math.rad(0.45) -- per stud/s of forward speed
local LEAN_FORWARD_MAX = math.rad(9)
local LEAN_ROLL_PER_STUD = math.rad(0.6) -- per stud/s of strafe speed
local LEAN_ROLL_MAX = math.rad(7)

-- Downed crawl. Raw joint angles: a negative X tips an upright segment (root,
-- neck) forward, a positive X swings a hanging limb (arm, thigh) forward.
local DOWNED_HIP_FACTOR = 0.4 -- hips this share of standing height off the floor
local DOWNED_SMOOTH = 5
local DOWNED_BODY_PITCH = math.rad(-72)
local DOWNED_NECK = math.rad(48) -- head lifted to look ahead
local DOWNED_ARM_REACH = math.rad(150) -- arms out past the head
local DOWNED_ELBOW = math.rad(35)
local DOWNED_ARM_PULL = math.rad(22) -- alternating reach while moving
local DOWNED_CRAWL_RATE = 2.2 -- arm cycles per second at crawl speed

local SWIPE_TIME = 0.42
local SWIPE_RAISE = math.rad(125)
local SWIPE_ELBOW = math.rad(40)
local SWIPE_TWIST = math.rad(22)

local CULL_DISTANCE = 120 -- remote characters beyond this are not posed

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

type Body = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	isLocal: boolean,
	joints: { [string]: Instance }, -- a Motor6D, or an AnimationConstraint's Attachment0
	base: { [string]: CFrame },
	crouch: number, -- 0..1 smoothed
	downed: number, -- 0..1 smoothed
	crawlPhase: number,
	leanPitch: number,
	leanRoll: number,
	standHip: number,
	hipWritten: boolean,
	upperWritten: boolean, -- root, neck and arm joints hold a pose right now
	swipeSeq: number,
	swipeLeft: number, -- seconds of swing still to play
}

-- Legs and waist: written every frame.
local JOINTS = {
	Waist = "UpperTorso",
	LeftHip = "LeftUpperLeg",
	RightHip = "RightUpperLeg",
	LeftKnee = "LeftLowerLeg",
	RightKnee = "RightLowerLeg",
	LeftAnkle = "LeftFoot",
	RightAnkle = "RightFoot",
}
-- Only written while downed or swinging, then handed back.
local UPPER_JOINTS = {
	Root = "LowerTorso",
	Neck = "Head",
	LeftShoulder = "LeftUpperArm",
	RightShoulder = "RightUpperArm",
	LeftElbow = "LeftLowerArm",
	RightElbow = "RightLowerArm",
}

local bodies: { [Model]: Body } = {}

--------------------------------------------------------------------------------
-- Registration
--------------------------------------------------------------------------------

local function findJoint(part: Instance, jointName: string): (Instance?, CFrame?)
	local attachment: Attachment? = nil
	for _, child in part:GetChildren() do
		if child.Name == jointName then
			if child:IsA("Motor6D") then
				return child, child.C0
			elseif child:IsA("AnimationConstraint") then
				local a0 = child.Attachment0
				if a0 and a0:IsA("Attachment") then
					attachment = a0
				end
			end
		end
	end
	if attachment then
		return attachment, attachment.CFrame
	end
	return nil, nil
end

local function register(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart")) then
		return
	end

	local joints: { [string]: Instance } = {}
	local base: { [string]: CFrame } = {}
	if humanoid.RigType == Enum.HumanoidRigType.R15 then
		for _, set in { JOINTS :: { [string]: string }, UPPER_JOINTS :: { [string]: string } } do
			for jointName, partName in set do
				local part = character:WaitForChild(partName, 5)
				if part then
					local joint, cf = findJoint(part, jointName)
					if joint and cf then
						joints[jointName] = joint
						base[jointName] = cf
					end
				end
			end
		end
	end

	local seq = character:GetAttribute("SwipeSeq")
	bodies[character] = {
		player = player,
		character = character,
		humanoid = humanoid,
		root = root,
		isLocal = player == localPlayer,
		joints = joints,
		base = base,
		crouch = 0,
		downed = 0,
		crawlPhase = 0,
		leanPitch = 0,
		leanRoll = 0,
		standHip = humanoid.HipHeight,
		hipWritten = false,
		upperWritten = false,
		swipeSeq = if type(seq) == "number" then seq else 0,
		swipeLeft = 0,
	}

	character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(workspace) then
			bodies[character] = nil
		end
	end)
end

local function watchPlayer(player: Player)
	if player.Character then
		task.spawn(register, player, player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		register(player, character)
	end)
end

--------------------------------------------------------------------------------
-- Posing
--------------------------------------------------------------------------------

local function pose(body: Body, name: string, offset: CFrame)
	local joint = body.joints[name]
	if joint and joint.Parent then
		local cf = body.base[name] * offset
		if joint:IsA("Motor6D") then
			joint.C0 = cf
		elseif joint:IsA("Attachment") then
			joint.CFrame = cf
		end
	end
end

--- Root, neck and arms: the downed crawl plus the turned swipe. Left alone
--- (and reset once) when neither is in play.
local function updateUpper(body: Body, dt: number, d: number, moving: number): number
	local seq = body.character:GetAttribute("SwipeSeq")
	if type(seq) == "number" and seq ~= body.swipeSeq then
		body.swipeSeq = seq
		body.swipeLeft = SWIPE_TIME
	end

	local swing = 0
	if body.swipeLeft > 0 then
		body.swipeLeft = math.max(0, body.swipeLeft - dt)
		swing = math.sin((1 - body.swipeLeft / SWIPE_TIME) * math.pi)
	end

	if d <= 0.001 and swing <= 0 then
		if body.upperWritten then
			body.upperWritten = false
			for name in UPPER_JOINTS do
				pose(body, name, CFrame.identity)
			end
		end
		return 0
	end
	body.upperWritten = true

	body.crawlPhase += dt * DOWNED_CRAWL_RATE * moving * math.pi * 2
	local pull = math.sin(body.crawlPhase) * DOWNED_ARM_PULL * d * moving

	pose(body, "Root", CFrame.Angles(DOWNED_BODY_PITCH * d, 0, 0))
	pose(body, "Neck", CFrame.Angles(DOWNED_NECK * d, 0, 0))
	pose(body, "LeftShoulder", CFrame.Angles(DOWNED_ARM_REACH * d + pull, 0, 0))
	pose(body, "RightShoulder", CFrame.Angles(DOWNED_ARM_REACH * d - pull + SWIPE_RAISE * swing, 0, 0))
	pose(body, "LeftElbow", CFrame.Angles(DOWNED_ELBOW * d, 0, 0))
	pose(body, "RightElbow", CFrame.Angles(DOWNED_ELBOW * d + SWIPE_ELBOW * swing, 0, 0))
	return swing
end

local function updateBody(body: Body, dt: number)
	local wantCrouch = if body.isLocal
		then localPlayer:GetAttribute("Crouching") == true
		else body.character:GetAttribute("Crouching") == true
	local wantDowned = body.player:GetAttribute("Downed") == true

	body.crouch += ((if wantCrouch then 1 else 0) - body.crouch) * (1 - math.exp(-CROUCH_SMOOTH * dt))
	body.downed += ((if wantDowned then 1 else 0) - body.downed) * (1 - math.exp(-DOWNED_SMOOTH * dt))
	local d = body.downed
	-- Going down unfolds the crouch: the legs trail out behind instead.
	local c = body.crouch * (1 - d)

	-- Local HipHeight. Only written while a crouch or crawl is in play; when
	-- fully standing it is handed back and re-read, so avatar rescaling that
	-- changes the standing height is respected.
	if body.isLocal then
		if c > 0.001 or d > 0.001 then
			local standing = 1 - (1 - CROUCH_HIP_FACTOR) * c
			body.humanoid.HipHeight = body.standHip * (standing + (DOWNED_HIP_FACTOR - standing) * d)
			body.hipWritten = true
		elseif body.hipWritten then
			body.humanoid.HipHeight = body.standHip
			body.hipWritten = false
		else
			body.standHip = body.humanoid.HipHeight
		end
	end

	if next(body.joints) == nil then
		return
	end

	-- Leg fold. With two equal segments the root drops by L * (1 - cos(theta)),
	-- so theta is solved from the target drop: thigh forward by theta, shin
	-- back by 2 * theta, foot forward by theta to stay flat.
	local drop = (1 - CROUCH_HIP_FACTOR) * c
	local theta = math.acos(math.clamp(1 - drop, -1, 1))

	-- Lean from velocity in the character's own frame.
	local vel = body.root.CFrame:VectorToObjectSpace(body.root.AssemblyLinearVelocity)
	local forward = -vel.Z
	local strafe = vel.X
	local targetPitch = -math.clamp(forward * LEAN_FORWARD_PER_STUD, -LEAN_FORWARD_MAX, LEAN_FORWARD_MAX)
	local targetRoll = -math.clamp(strafe * LEAN_ROLL_PER_STUD, -LEAN_ROLL_MAX, LEAN_ROLL_MAX)
	local leanAlpha = 1 - math.exp(-LEAN_SMOOTH * dt)
	body.leanPitch += (targetPitch - body.leanPitch) * leanAlpha
	body.leanRoll += (targetRoll - body.leanRoll) * leanAlpha

	local moving = math.clamp(Vector3.new(vel.X, 0, vel.Z).Magnitude / 3, 0, 1)
	local swing = updateUpper(body, dt, d, moving)

	pose(
		body,
		"Waist",
		CFrame.Angles(body.leanPitch * (1 - d) - CROUCH_TORSO_TIP * c, SWIPE_TWIST * swing, body.leanRoll * (1 - d))
	)
	local fold = CFrame.Angles(theta, 0, 0)
	local knee = CFrame.Angles(-2 * theta, 0, 0)
	pose(body, "LeftHip", fold)
	pose(body, "RightHip", fold)
	pose(body, "LeftKnee", knee)
	pose(body, "RightKnee", knee)
	pose(body, "LeftAnkle", fold)
	pose(body, "RightAnkle", fold)
end

RunService.RenderStepped:Connect(function(dt: number)
	local camPos = workspace.CurrentCamera.CFrame.Position
	for character, body in bodies do
		if not body.root.Parent then
			bodies[character] = nil
		elseif body.isLocal or (body.root.Position - camPos).Magnitude <= CULL_DISTANCE then
			updateBody(body, dt)
		end
	end
end)

for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)

print("[CharacterAnimator] Initialised - procedural crouch, lean, crawl and swipe ready")
