--!strict
--------------------------------------------------------------------------------
-- Meta/LorePickups.luau
-- Three lore pickups per night: phones left face up on desks and shelves, one
-- per floor where the venue allows it. Entries nobody in the match has found
-- come first.
--
-- Reading one (ProximityPrompt, server side) removes it, saves the entry for
-- the reader and every human within earshot, fires Stat(player, "lore", 1)
-- for each of them and tells their clients on the LoreFound remote:
--   { id, new, reader }   reader = this client opened it (show the reader UI)
--
-- Each phone is two parts and one small light, well inside the light budget.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local LoreConfig = require(Shared:WaitForChild("LoreConfig"))
local Net = require(Shared:WaitForChild("Net"))

local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))
local Profile = require(script.Parent:WaitForChild("Profile"))

local PICKUPS_PER_NIGHT = 3
local SHARE_RANGE = 25 -- studs; teammates this close to the reader get it too
local LEVEL_HEIGHT = 18 -- floor to floor (Venue/Layout.LEVEL_H)
local PROFILE_WAIT = 6
local FOLDER_NAME = "LorePickups"
local PHONE_SIZE = Vector3.new(0.45, 0.06, 0.9)

local LorePickups = {}

local rng = Random.new()
local generation = 0

local function shuffle<T>(list: { T })
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

local function clear()
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if folder then
		folder:Destroy()
	end
end

--- Places a phone can lie: desk tops (not the players' own desks) and the two
--- lower boards of storage shelves. Each is the CFrame of the phone's centre.
local function findSpots(): { CFrame }
	local spots: { CFrame } = {}
	local map = workspace:FindFirstChild("Map")
	if not map then
		return spots
	end
	local lift = PHONE_SIZE.Y / 2 + 0.01
	for _, inst in map:GetDescendants() do
		if not inst:IsA("Model") then
			continue
		end
		-- Terminal desks (tagged by TerminalManager at night start) keep their
		-- one prompt; a phone there would steal the Commit key.
		if inst.Name == "Workstation" and not CollectionService:HasTag(inst, "Terminal") then
			local desk = inst:FindFirstChild("Desk")
			if desk and desk:IsA("BasePart") and desk:GetAttribute("DeskId") == nil then
				local x = (if rng:NextNumber() < 0.5 then -1 else 1) * (desk.Size.X / 2 - 0.7)
				table.insert(
					spots,
					desk.CFrame
						* CFrame.new(x, desk.Size.Y / 2 + lift, desk.Size.Z / 2 - 0.7)
						* CFrame.Angles(0, rng:NextNumber(-0.6, 0.6), 0)
				)
			end
		elseif inst.Name == "Shelf" then
			local boards: { BasePart } = {}
			for _, child in inst:GetChildren() do
				if child.Name == "Shelf" and child:IsA("BasePart") then
					table.insert(boards, child)
				end
			end
			table.sort(boards, function(a, b)
				return a.Position.Y < b.Position.Y
			end)
			-- the second board is at hand height; the top one is out of sight
			local board = boards[2] or boards[1]
			if board then
				local x = rng:NextNumber(-board.Size.X / 2 + 1, board.Size.X / 2 - 1)
				table.insert(
					spots,
					board.CFrame
						* CFrame.new(x, board.Size.Y / 2 + lift, 0)
						* CFrame.Angles(0, rng:NextNumber(-0.6, 0.6), 0)
				)
			end
		end
	end
	return spots
end

--- Up to `count` spots, on different floors while there are floors left.
local function pickSpots(count: number): { CFrame }
	local byFloor: { [number]: { CFrame } } = {}
	local floors: { number } = {}
	for _, spot in findSpots() do
		local floor = math.floor(spot.Position.Y / LEVEL_HEIGHT)
		if not byFloor[floor] then
			byFloor[floor] = {}
			table.insert(floors, floor)
		end
		table.insert(byFloor[floor], spot)
	end
	for _, list in byFloor do
		shuffle(list)
	end
	shuffle(floors)
	local chosen: { CFrame } = {}
	local progressed = true
	while #chosen < count and progressed do
		progressed = false
		for _, floor in floors do
			local spot = table.remove(byFloor[floor])
			if spot and #chosen < count then
				table.insert(chosen, spot)
				progressed = true
			end
		end
	end
	return chosen
end

--- Entries for tonight: ones no player here has found first, then any others.
local function pickEntries(count: number): { LoreConfig.Entry }
	local fresh: { LoreConfig.Entry } = {}
	local known: { LoreConfig.Entry } = {}
	for _, entry in LoreConfig.Entries do
		local found = false
		for _, player in Players:GetPlayers() do
			local data = Profile.get(player)
			if data and data.loreFound[entry.id] then
				found = true
				break
			end
		end
		table.insert(if found then known else fresh, entry)
	end
	shuffle(fresh)
	shuffle(known)
	local chosen: { LoreConfig.Entry } = {}
	for _, list in { fresh, known } do
		for _, entry in list do
			if #chosen < count then
				table.insert(chosen, entry)
			end
		end
	end
	return chosen
end

local function isHuman(player: Player): boolean
	return player:GetAttribute("Turned") ~= true
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function onRead(reader: Player, entry: LoreConfig.Entry, phone: BasePart)
	if phone.Parent == nil or not isHuman(reader) or reader:GetAttribute("Downed") == true then
		return
	end
	local at = phone.Position
	phone:Destroy()
	local remote = Net.remote("LoreFound")
	local stat = ServerComm.bus("Stat")
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		local near = root ~= nil and (root.Position - at).Magnitude <= SHARE_RANGE
		if player == reader or (near and isHuman(player)) then
			local data = Profile.get(player)
			local isNew = data ~= nil and not data.loreFound[entry.id]
			Profile.update(player, function(d)
				d.loreFound[entry.id] = true
			end)
			remote:FireClient(player, { id = entry.id, new = isNew, reader = player == reader })
			stat:Fire(player, "lore", 1)
		end
	end
end

local function spawnPhone(folder: Instance, entry: LoreConfig.Entry, at: CFrame)
	local phone = Instance.new("Part")
	phone.Name = "LorePhone"
	phone.Size = PHONE_SIZE
	phone.Color = Color3.fromRGB(22, 22, 26)
	phone.Material = Enum.Material.SmoothPlastic
	phone.Anchored = true
	phone.CanCollide = false
	phone.CastShadow = false
	phone.CFrame = at

	local screen = Instance.new("Part")
	screen.Name = "Screen"
	screen.Size = Vector3.new(PHONE_SIZE.X - 0.07, 0.02, PHONE_SIZE.Z - 0.1)
	screen.Color = Color3.fromRGB(150, 190, 235)
	screen.Material = Enum.Material.Neon
	screen.Anchored = true
	screen.CanCollide = false
	screen.CanQuery = false
	screen.CastShadow = false
	screen.CFrame = at * CFrame.new(0, PHONE_SIZE.Y / 2, 0)
	screen.Parent = phone

	local glow = Instance.new("PointLight")
	glow.Color = screen.Color
	glow.Brightness = 0.6
	glow.Range = 5
	glow.Shadows = false
	glow.Parent = screen

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Read"
	prompt.ObjectText = string.lower(LoreConfig.KindLabel[entry.kind] or "message")
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Triggered:Connect(function(player: Player)
		onRead(player, entry, phone)
	end)
	prompt.Parent = phone

	phone.Parent = folder
end

local function place()
	generation += 1
	local mine = generation
	clear()
	-- pick from what the players have found, so wait for their profiles
	local deadline = os.clock() + PROFILE_WAIT
	for _, player in Players:GetPlayers() do
		Profile.waitLoaded(player, math.max(0, deadline - os.clock()))
	end
	-- let TerminalManager tag this night's terminals first
	task.wait(1)
	if mine ~= generation then
		return
	end
	local entries = pickEntries(PICKUPS_PER_NIGHT)
	local spots = pickSpots(#entries)
	if #spots == 0 then
		warn("[Meta] No desks or shelves found for lore pickups")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for i, spot in spots do
		spawnPhone(folder, entries[i], spot)
	end
	folder.Parent = workspace
end

function LorePickups.start()
	-- nothing a client sends here is acted on; the listener drains the queue
	Net.remote("LoreFound").OnServerEvent:Connect(function() end)

	ServerComm.bus("PhaseChanged").Event:Connect(function(phase: any)
		if phase == GameConfig.Phase.NIGHT2 then
			task.spawn(place)
		else
			generation += 1
			clear()
		end
	end)
end

return LorePickups
