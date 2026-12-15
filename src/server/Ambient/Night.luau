--!strict
--------------------------------------------------------------------------------
-- Ambient/Night.luau
-- What happens to the ambient crowd on the night, and the register the
-- monsters read it through. One module table shared by AmbientPopulation
-- (which fills it) and the NGMI modules (FirstTurn, Bloom).
--
-- At 11:58 the crowd is all there, typing: the cold open needs it. At the
-- midnight blackout (AmbientPopulation calls `fall`) the building empties in
-- the dark: every awake hacker is removed except the desk workers nearest
-- the players and a handful elsewhere, and those slump asleep on their
-- desks. Sleepers (couches, sleeping bags, desks) stay all night; they are
-- what Bloom turns into husks, and one desk worker beside a player is the
-- midnight first turn. A few dozen anchored rigs remain out of ~470.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local RigPose = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("RigPose"))
local RigFactory = require(script.Parent.Parent:WaitForChild("RigFactory"))

local Night = {}

export type Desk = {
	model: Model,
	hum: Humanoid,
	look: CFrame,
	opts: any, -- RigFactory.seatPosed options
	clean: { [Instance]: CFrame }, -- joint handles before any posture
	laptop: Model?,
}

local NEAR_RANGE = 35 -- desk workers this close to a player stay, slumped
local NEAR_KEEP = 12
local FAR_KEEP = 10 -- and this many picked from the rest of the building
local DESK_SLEEPER_KEEP = 14 -- of those already asleep at desks
local DESTROY_BATCH = 25 -- rigs removed per frame
local LEVEL_H = 18
local GLANCE_TAG = "HeadGlance"

Night.desks = {} :: { [Model]: Desk }
Night.sleepers = {} :: { [Model]: boolean }
Night.fallen = false
local deskSleepers: { [Model]: boolean } = {}
local claimed: { [Model]: boolean } = {}
local props: { Instance } = {}

--- The joint handles of a rig that has not been posed yet (call before
--- seatPosed), so the posture can be taken off again later.
function Night.cleanJoints(model: Model): { [Instance]: CFrame }
	local rig = RigPose.new(model)
	local out: { [Instance]: CFrame } = {}
	for key, j in rig.J do
		out[j] = rig.base[key]
	end
	return out
end

local function restore(clean: { [Instance]: CFrame })
	for j, cf in clean do
		if j.Parent then
			if j:IsA("Motor6D") then
				j.C0 = cf
			elseif j:IsA("Attachment") then
				j.CFrame = cf
			end
		end
	end
end

function Night.addDesk(desk: Desk, asleep: boolean)
	Night.desks[desk.model] = desk
	if asleep then
		Night.sleepers[desk.model] = true
		deskSleepers[desk.model] = true
	end
end

function Night.addSleeper(model: Model)
	Night.sleepers[model] = true
end

--- Take a rig out of the register (it is being turned or woken): nothing
--- here will pose, keep or destroy it afterwards. Its laptop stays on the
--- desk. Returns the desk record if it had one.
function Night.claim(model: Model): Desk?
	local desk = Night.desks[model]
	Night.desks[model] = nil
	Night.sleepers[model] = nil
	deskSleepers[model] = nil
	claimed[model] = true
	if desk and desk.laptop and desk.laptop.Parent == model then
		desk.laptop.Parent = model.Parent
		table.insert(props, desk.laptop)
	end
	CollectionService:RemoveTag(model, RigFactory.SEAT_TAG)
	CollectionService:RemoveTag(model, GLANCE_TAG)
	return desk
end

--- Stand a claimed desk rig's joints back to neutral.
function Night.unpose(desk: Desk)
	restore(desk.clean)
	RigFactory.unsit(desk.hum)
end

--- Where a body rising from this rig would stand: behind its chair (or where
--- it lies), on its storey's floor, facing the way it faced.
function Night.standSpot(model: Model): CFrame
	local cf = model:GetPivot()
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		cf = root.CFrame
	end
	local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	local pos = cf.Position
	local level = math.clamp(math.floor((pos.Y + 2) / LEVEL_H), 0, 2)
	local at = Vector3.new(pos.X, level * LEVEL_H + 1, pos.Z)
	if look.Magnitude < 0.3 then
		return CFrame.new(at) -- lying down: rise in place
	end
	at -= look.Unit * 2.6
	return CFrame.lookAt(at, at + look.Unit)
end

--- Slump a desk worker asleep over the desk. The seat tag comes off first so
--- clients drop the typing pose they were animating; seatPosed puts it back
--- with the new posture a moment later.
function Night.slump(model: Model)
	local desk = Night.desks[model]
	if not desk or Night.sleepers[model] then
		return
	end
	Night.sleepers[model] = true
	CollectionService:RemoveTag(model, RigFactory.SEAT_TAG)
	CollectionService:RemoveTag(model, GLANCE_TAG)
	model:SetAttribute(RigFactory.HEAD_TRACK_SUSPEND, true)
	task.delay(0.4, function()
		if Night.desks[model] ~= desk or not model.Parent then
			return -- claimed or cleared in the meantime
		end
		restore(desk.clean)
		local opts = table.clone(desk.opts)
		opts.body = nil
		local ok, err = pcall(RigFactory.seatPosed, model, desk.hum, desk.look, "asleep", opts)
		if not ok then
			warn("[Ambient/Night] slump failed: " .. tostring(err))
		end
		model:SetAttribute("SeatLaptop", nil)
	end)
end

local function nearestPlayer(pos: Vector3, roots: { Vector3 }): number
	local best = math.huge
	for _, p in roots do
		best = math.min(best, (p - pos).Magnitude)
	end
	return best
end

--- The midnight blackout. `spawned` is everything AmbientPopulation placed;
--- what is not kept is destroyed a batch a frame.
function Night.fall(spawned: { Model })
	if Night.fallen then
		return
	end
	Night.fallen = true
	local roots: { Vector3 } = {}
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(roots, root.Position)
		end
	end

	-- Desk workers still awake, nearest to a player first.
	local awake: { { model: Model, d: number } } = {}
	local asleepAtDesk: { Model } = {}
	for model in Night.desks do
		if deskSleepers[model] then
			table.insert(asleepAtDesk, model)
		elseif not Night.sleepers[model] then
			table.insert(awake, { model = model, d = nearestPlayer(model:GetPivot().Position, roots) })
		end
	end
	table.sort(awake, function(a, b)
		return a.d < b.d
	end)
	local keep: { [Model]: boolean } = {}
	local near = 0
	local rest: { Model } = {}
	for _, a in awake do
		if a.d <= NEAR_RANGE and near < NEAR_KEEP then
			near += 1
			keep[a.model] = true
		else
			table.insert(rest, a.model)
		end
	end
	for _ = 1, math.min(FAR_KEEP, #rest) do
		local i = math.random(#rest)
		keep[rest[i]] = true
		rest[i] = rest[#rest]
		rest[#rest] = nil
	end
	for model in keep do
		Night.slump(model)
	end
	-- Too many were already asleep at desks: thin them out at random.
	for i = #asleepAtDesk, 2, -1 do
		local j = math.random(i)
		asleepAtDesk[i], asleepAtDesk[j] = asleepAtDesk[j], asleepAtDesk[i]
	end
	for i = DESK_SLEEPER_KEEP + 1, #asleepAtDesk do
		Night.sleepers[asleepAtDesk[i]] = nil
	end

	local n = 0
	for _, model in spawned do
		-- props without a Humanoid (sleeping bags) stay with their sleepers
		local stays = Night.sleepers[model] or claimed[model]
		if model.Parent and not stays and model:FindFirstChildOfClass("Humanoid") then
			Night.desks[model] = nil
			deskSleepers[model] = nil
			model:Destroy()
			n += 1
			if n % DESTROY_BATCH == 0 then
				task.wait()
			end
		end
	end
	print(("[Ambient/Night] Blackout: %d hackers gone"):format(n))
end

--- The desk rig nearest a point, within `range`. Prefers one the point has a
--- clear line to (checked on the nearest few; `ignore` is the looker's body).
function Night.nearestDesk(from: Vector3, range: number, ignore: Instance?): Desk?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ignore :: Instance }
	local list: { { desk: Desk, d: number } } = {}
	for model, desk in Night.desks do
		if model.Parent then
			local d = (model:GetPivot().Position - from).Magnitude
			if d <= range then
				table.insert(list, { desk = desk, d = d })
			end
		end
	end
	if #list == 0 then
		return nil
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	for i = 1, math.min(5, #list) do
		local model = list[i].desk.model
		local head = model:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			local hit = workspace:Raycast(from, head.Position - from, params)
			if not hit or hit.Instance:IsDescendantOf(model) then
				return list[i].desk
			end
		end
	end
	return list[1].desk
end

--- Forget everything (the crowd was cleared).
function Night.reset()
	table.clear(Night.desks)
	table.clear(Night.sleepers)
	table.clear(deskSleepers)
	table.clear(claimed)
	for _, p in props do
		if p.Parent then
			p:Destroy()
		end
	end
	table.clear(props)
	Night.fallen = false
end

return Night
