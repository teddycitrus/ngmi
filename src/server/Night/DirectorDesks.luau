--!strict
--------------------------------------------------------------------------------
-- Night/DirectorDesks.luau
-- Every player gets their own PlayerDesk (AssignedDeskId on the player,
-- OwnerUserId on the desk; DeskBeacon and the terminals read both), and the
-- night starts with each player standing at theirs.
--
-- Desks are tagged by the venue builder, which runs asynchronously, so
-- assign() polls briefly until they exist. Once they do it does not yield.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local DirectorDesks = {}

local DESK_TOP_Y = 3.26 -- desk top above the floor (HANDOFF 3.5)
local STAND_BACK = 3.4 -- studs from the desk centre, on the chair side (+Z)
local ROOT_HEIGHT = 3.3 -- HumanoidRootPart above the floor when standing, with a little clearance
local CHARACTER_WAIT = 8

local function idOf(desk: Instance): string
	return (desk:GetAttribute("DeskId") :: string?) or desk.Name
end

local function taggedDesks(): { Instance }
	local desks: { Instance } = {}
	for _ = 1, 50 do
		desks = CollectionService:GetTagged(GameConfig.TAGS.PLAYER_DESK)
		if #desks > 0 then
			break
		end
		task.wait(0.2)
	end
	-- Stable order by DeskId so assignment is deterministic
	table.sort(desks, function(a, b)
		return idOf(a) < idOf(b)
	end)
	return desks
end

--- Players who already hold a desk keep it, newcomers get a free one, and
--- owners who left lose theirs. Safe to run again when someone joins late.
function DirectorDesks.assign(players: { Player })
	local desks = taggedDesks()
	if #desks == 0 then
		warn("[Director] No PlayerDesks found, cannot assign desks")
		return
	end

	local taken: { [Instance]: Player } = {}
	local pending: { Player } = {}
	for _, player in players do
		local current = player:GetAttribute("AssignedDeskId")
		local kept = false
		for _, desk in desks do
			if idOf(desk) == current and not taken[desk] then
				taken[desk] = player
				kept = true
				break
			end
		end
		if not kept then
			table.insert(pending, player)
		end
	end
	for _, player in pending do
		local desk: Instance? = nil
		for _, d in desks do
			if not taken[d] then
				desk = d
				break
			end
		end
		-- More players than desks: share, round robin.
		local index = table.find(players, player) or 1
		local chosen = desk or desks[(index - 1) % #desks + 1]
		taken[chosen] = taken[chosen] or player
		player:SetAttribute("AssignedDeskId", idOf(chosen))
	end
	for _, desk in desks do
		local owner = taken[desk]
		desk:SetAttribute("OwnerUserId", if owner then owner.UserId else nil)
	end
end

local function deskCFrame(desk: Instance): CFrame?
	if desk:IsA("BasePart") then
		return desk.CFrame
	elseif desk:IsA("Model") then
		return desk:GetPivot()
	end
	return nil
end

--- Where a player stands at a desk: on the chair side, facing the monitor.
--- `slot` fans out players who share one desk.
local function standAt(desk: Instance, slot: number): CFrame?
	local cf = deskCFrame(desk)
	if not cf then
		return nil
	end
	local side = if slot == 0 then 0 else (if slot % 2 == 1 then 1 else -1) * math.ceil(slot / 2) * 2.5
	local stand = (cf * CFrame.new(side, 0, STAND_BACK)).Position
	local face = (cf * CFrame.new(side, 0, 0)).Position
	local y = cf.Position.Y - DESK_TOP_Y + ROOT_HEIGHT
	return CFrame.lookAt(Vector3.new(stand.X, y, stand.Z), Vector3.new(face.X, y, face.Z))
end

local function placeOne(player: Player, desks: { Instance }, used: { [Instance]: number })
	local mine = player:GetAttribute("AssignedDeskId")
	for _, desk in desks do
		if idOf(desk) ~= mine then
			continue
		end
		local slot = used[desk] or 0
		used[desk] = slot + 1
		local target = standAt(desk, slot)
		if not target then
			return
		end
		task.spawn(function()
			local character = player.Character
			local deadline = os.clock() + CHARACTER_WAIT
			while not (character and character:FindFirstChild("HumanoidRootPart")) and os.clock() < deadline do
				task.wait(0.2)
				character = player.Character
			end
			-- A downed player who rejoined stays where they fell (Survival).
			if not (character and player.Parent) or player:GetAttribute("Downed") == true then
				return
			end
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.SeatPart then
				humanoid.Sit = false
			end
			local root = character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				root.AssemblyLinearVelocity = Vector3.zero
			end
			character:PivotTo(target)
		end)
		return
	end
end

--- Stand every player at their assigned desk.
function DirectorDesks.place(players: { Player })
	local desks = CollectionService:GetTagged(GameConfig.TAGS.PLAYER_DESK)
	local used: { [Instance]: number } = {}
	for _, player in players do
		if player.Parent then
			placeOne(player, desks, used)
		end
	end
end

return DirectorDesks
