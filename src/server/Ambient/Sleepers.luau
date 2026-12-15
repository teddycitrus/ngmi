--!strict
--------------------------------------------------------------------------------
-- Ambient/Sleepers.luau
-- The hackers who are already asleep when the night starts: slumped on
-- lounge couches and crashed out in sleeping bags on the floor. Each is
-- registered with Ambient/Night as a sleeper, which is what Bloom turns into
-- husks later in the night.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RigPose = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RigPose"))
local RigFactory = require(script.Parent.Parent:WaitForChild("RigFactory"))
local AssetLibrary = require(script.Parent.Parent:WaitForChild("AssetLibrary"))
local Night = require(script.Parent:WaitForChild("Night"))

local Sleepers = {}

local MAX_COUCH = 4
local MAX_BAG = 4
-- Client/CrowdAnimator breathes the floor sleepers found by this tag.
local SLEEP_TAG = "CrowdSleeper"
local V = Vector3.new

Sleepers.couches = 0
Sleepers.bags = 0

--- A hacker asleep sitting up on a lounge couch: slumped to one side, head
--- lolled back. Returns what it placed (nothing once the cap is reached).
function Sleepers.couch(seat: BasePart, folder: Instance): { Model }
	if Sleepers.couches >= MAX_COUCH then
		return {}
	end
	Sleepers.couches += 1

	-- The cushion Seat faces the way the couch faces (its LookVector).
	local face = seat.CFrame.LookVector
	face = V(face.X, 0, face.Z)
	if face.Magnitude < 0.01 then
		face = V(0, 0, 1)
	end
	face = face.Unit

	local model, hum = RigFactory.create()
	RigFactory.applyHair(model, math.random(0, 999999))
	-- Anchor BEFORE parenting so the cushion Seat doesn't auto-weld the rig.
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = true
	end
	hum.EvaluateStateMachine = false
	model:PivotTo(CFrame.lookAt(seat.Position + V(0, 3, 0), seat.Position + V(0, 3, 0) + face))
	model.Parent = folder
	RigFactory.seatPosed(model, hum, CFrame.lookAt(seat.Position, seat.Position + face), "dozing", {
		seatTop = seat.Position.Y + seat.Size.Y / 2,
		seatFront = seat.Position + face * (seat.Size.Z / 2),
		ignore = { seat:FindFirstAncestorOfClass("Model") or seat },
	})
	Night.addSleeper(model)
	return { model }
end

--- A hacker crashed out in a sleeping bag on the floor. The bag's quilt hides
--- the lower body, so the rig is laid flat with its face on the pillow.
--- Returns the bag and the sleeper.
function Sleepers.bag(spot: BasePart, folder: Instance): { Model }
	if Sleepers.bags >= MAX_BAG then
		return {}
	end
	Sleepers.bags += 1
	local placed: { Model } = {}

	local pos = spot.Position
	local yaw = (spot:GetAttribute("Yaw") :: number?) or 0
	local bagCF = CFrame.new(pos.X, pos.Y, pos.Z) * CFrame.Angles(0, math.rad(yaw), 0)

	local bag = AssetLibrary.clone("SleepingBag", bagCF)
	if bag then
		bag.Parent = folder
		table.insert(placed, bag)
	end

	-- Lay the rig flat along the bag, head toward the pillow end (-Z of the bag).
	local model, hum = RigFactory.create()
	RigFactory.applyHair(model, math.random(0, 999999))
	hum.EvaluateStateMachine = false
	model:PivotTo(bagCF * CFrame.new(0, 0.75, -1.4) * CFrame.Angles(math.rad(-90), 0, 0))
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = true
	end
	model.Parent = folder
	-- one arm curled up under the pillow
	RigPose.new(model):rebase({ neck = V(0, 30, 0), rS = V(150, 0, -10), rE = V(-70, 0, 0) })
	CollectionService:AddTag(model, SLEEP_TAG)
	Night.addSleeper(model)
	table.insert(placed, model)
	return placed
end

function Sleepers.reset()
	Sleepers.couches = 0
	Sleepers.bags = 0
end

return Sleepers
