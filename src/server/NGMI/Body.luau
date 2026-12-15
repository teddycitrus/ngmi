--!strict
--------------------------------------------------------------------------------
-- NGMI/Body.luau
-- Builds an NGMI: a blank venue body (RigFactory.createBase) run through the
-- mutation style of its type (NightConfig.Monsters.style), so the type is the
-- whole look, with the overhead label and the fresh entity record. The model
-- is tagged "NGMI" and carries NGMIType for the client's animator and voice.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local RigFactory = require(script.Parent.Parent:WaitForChild("RigFactory"))
local Core = require(script.Parent:WaitForChild("Core"))
local Director = require(script.Parent:WaitForChild("Director"))

local Body = {}

--- Keep an NGMI changing for as long as it is out (NGMIStyles.night).
local function growOverNight(model: Model)
	local style = NGMIMutation.styleOf(model)
	local born = os.clock()
	local first = (model:GetAttribute("MutationProgress") :: number?) or style.night.from
	local last = first
	task.spawn(function()
		while model.Parent and last < style.night.to do
			task.wait(1)
			local p = math.max(first, NGMIMutation.nightProgress(style, os.clock() - born))
			if p - last >= 0.01 then
				last = p
				NGMIMutation.setProgress(model, p)
			end
		end
	end)
end

--- Build one NGMI of a type at a floor position and register it. A blank
--- venue body run through the type's mutation style, so the type is the whole
--- look.
function Body.spawn(kind: string, at: CFrame, progress: number?): Core.Entity
	local model, humanoid = RigFactory.createBase()
	model.Name = "NGMI"
	local style = NGMIMutation.style((NightConfig.Monsters.style :: any)[kind])
	NGMIMutation.apply(model, math.random(1, 1000000), { style = style.key, progress = progress or style.night.from })
	model:SetAttribute("NGMIType", kind)
	growOverNight(model)

	humanoid.MaxHealth = math.huge -- driven off by deodorant, never killed
	humanoid.Health = math.huge
	humanoid.WalkSpeed = Core.PASSIVE_SPEED
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.BreakJointsOnDeath = false

	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local head = (model:FindFirstChild("Head") or root) :: BasePart
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "OverheadGui"
	billboard.Size = UDim2.new(8, 0, 2, 0)
	billboard.StudsOffset = Vector3.new(0, 3.5, 0)
	billboard.Adornee = head
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 60
	billboard.Parent = model
	local label = Instance.new("TextLabel")
	label.Name = "MumbleText"
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(200, 50, 50)
	label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.Code
	label.TextScaled = true
	label.Text = ""
	label.TextTransparency = 1
	label.Parent = billboard

	model:PivotTo(at + Vector3.new(0, 1.5, 0))
	model:SetAttribute("AIState", "PATROL")
	CollectionService:AddTag(model, "NGMI")
	model.Parent = workspace
	-- Server-owned physics, so the lunge impulse and facing writes land on the
	-- authoritative copy instead of a nearby player's simulation.
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	local e: Core.Entity = {
		model = model,
		humanoid = humanoid,
		rootPart = root,
		headPart = head,
		kind = kind,
		state = "PATROL",
		health = Core.SPRAY_HITS,
		targetPlayer = nil,
		stateTimer = 0,
		attackCooldown = 0,
		pathTimer = 0,
		pauseRemaining = 0,
		label = label,
		mumbleTimer = math.random(3, 7),
		currentPath = nil,
		pathWaypoints = {},
		pathWaypointIndex = 1,
		pathGoal = nil,
		pathing = false,
		pathSeq = 0,
		attackPhase = nil,
		attackKind = "swipe_r",
		attackTimer = 0,
		attackSeq = 0,
		forceLunge = false,
		agent = Director.newAgent(root),
		loitering = false,
		anchorPos = root.Position,
		stillFor = 0,
		blindFor = 0,
		goalPos = nil,
		heardAt = 0,
		partner = nil,
		seenBy = nil,
		role = nil,
		nextRush = 0,
		rush = nil,
	}
	-- Only the sighted types leave their post to stalk; the Crunch and the
	-- Loop find you by their own rules.
	e.agent.stalker = kind == "merge" or kind == "bloom"
	Core.register(e)
	return e
end

return Body
