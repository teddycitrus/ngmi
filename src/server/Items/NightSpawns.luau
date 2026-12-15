--!strict
--------------------------------------------------------------------------------
-- Items/NightSpawns.luau
-- Where the night's items go. Reads the venue (never edits it):
--   * supply rooms: the ItemSpawn markers Venue/Rooms/Service rests on the
--     shelf boards,
--   * desks: the top of every Workstation (found through its tagged Seat or
--     its PlayerDesk top).
-- `plan` returns a list of item ids and centre positions for one night, a few
-- per floor, scaled by the number of players.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared:WaitForChild("ItemConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Layout = require(script.Parent.Parent:WaitForChild("Venue"):WaitForChild("Layout"))

local NightSpawns = {}

export type Placement = { itemId: string, position: Vector3 }
type Pools = { supply: { Vector3 }, desk: { Vector3 } }

local rng = Random.new()

local function levelOf(y: number): number
	return math.clamp(math.floor((y + 2) / Layout.LEVEL_H), 0, Layout.FLOORS - 1)
end

local function halfHeight(itemId: string): number
	local def = ItemConfig.items[itemId]
	return if def then def.modelSize.Y / 2 else 0.5
end

local function shuffle(list: { Vector3 })
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

--- Surface points (where an item's underside rests) per floor.
local function collect(): { [number]: Pools }
	local floors: { [number]: Pools } = {}
	for level = 0, Layout.FLOORS - 1 do
		floors[level] = { supply = {}, desk = {} }
	end

	-- Shelf markers. Each was placed at board top + half the height of the
	-- item the venue meant for it; plunger markers are on restroom floors.
	for _, inst in CollectionService:GetTagged(GameConfig.TAGS.ITEM_SPAWN) do
		if inst:IsA("BasePart") and string.sub(inst.Name, 1, 10) == "ItemSpawn_" then
			local id = inst:GetAttribute("ItemId")
			if typeof(id) == "string" and id ~= "plunger" then
				local p = inst.Position - Vector3.new(0, halfHeight(id), 0)
				table.insert(floors[levelOf(p.Y)].supply, p)
			end
		end
	end

	-- Desk tops: the clear corner over the drawer pedestal.
	local seen: { [Instance]: boolean } = {}
	local function addDesk(desk: Instance?)
		if desk and desk:IsA("BasePart") and not seen[desk] then
			seen[desk] = true
			local p = (desk.CFrame * CFrame.new(desk.Size.X * 0.4, desk.Size.Y / 2, -desk.Size.Z * 0.18)).Position
			table.insert(floors[levelOf(p.Y)].desk, p)
		end
	end
	for _, seat in CollectionService:GetTagged(GameConfig.TAGS.DESK_SEAT) do
		local station = seat.Parent
		addDesk(station and station:FindFirstChild("Desk"))
	end
	for _, top in CollectionService:GetTagged(GameConfig.TAGS.PLAYER_DESK) do
		addDesk(top)
	end

	for _, pools in floors do
		shuffle(pools.supply)
		shuffle(pools.desk)
	end
	return floors
end

--- Take the next point of a pool that keeps its distance from those used.
local function take(pool: { Vector3 }, used: { Vector3 }): Vector3?
	local spacing = ItemConfig.night.minSpacing
	for i = #pool, 1, -1 do
		local p = pool[i]
		local clear = true
		for _, u in used do
			if (u - p).Magnitude < spacing then
				clear = false
				break
			end
		end
		table.remove(pool, i)
		if clear then
			return p
		end
	end
	return nil
end

--- The items for one night. Empty when the venue has no spots yet.
function NightSpawns.plan(playerCount: number, lightsOut: boolean): { Placement }
	local out: { Placement } = {}
	local floors = collect()
	local extra = math.max(0, playerCount - 1)
	for level = 0, Layout.FLOORS - 1 do
		local pools = floors[level]
		local used: { Vector3 } = {}
		for _, entry in ItemConfig.night.spawns do
			local itemId = entry.id
			if lightsOut then
				itemId = ItemConfig.night.lightsOutSwap[itemId] or itemId
			end
			local count = entry.base + math.floor(extra * entry.perExtraPlayer + 0.5)
			for k = 1, count do
				local supplyFirst = (entry.first == "supply") == (k % 2 == 1)
				local a = if supplyFirst then pools.supply else pools.desk
				local b = if supplyFirst then pools.desk else pools.supply
				local surface = take(a, used) or take(b, used)
				if surface then
					table.insert(used, surface)
					table.insert(out, { itemId = itemId, position = surface + Vector3.new(0, halfHeight(itemId), 0) })
				end
			end
		end
	end
	return out
end

--- The restroom plunger marker nearest the boss, if the venue has both.
function NightSpawns.bossPlunger(): Vector3?
	local boss: BasePart? = nil
	for _, inst in CollectionService:GetTagged(GameConfig.TAGS.POOP_MONSTER_SPAWN) do
		if inst:IsA("BasePart") then
			boss = inst
			break
		end
	end
	if not boss then
		return nil
	end
	local best: Vector3? = nil
	local bestDist = 60
	for _, inst in CollectionService:GetTagged(GameConfig.TAGS.ITEM_SPAWN) do
		if inst:IsA("BasePart") and inst:GetAttribute("ItemId") == "plunger" and inst.Name == "ItemSpawn_plunger" then
			local d = (inst.Position - boss.Position).Magnitude
			if d < bestDist then
				best, bestDist = inst.Position, d
			end
		end
	end
	return best
end

--- Every venue marker with its intended item (the pre-night layout).
function NightSpawns.markers(): { Placement }
	local out: { Placement } = {}
	for _, inst in CollectionService:GetTagged(GameConfig.TAGS.ITEM_SPAWN) do
		if inst:IsA("BasePart") and string.sub(inst.Name, 1, 10) == "ItemSpawn_" then
			local id = inst:GetAttribute("ItemId")
			if typeof(id) == "string" and ItemConfig.items[id] then
				table.insert(out, { itemId = id, position = inst.Position })
			end
		end
	end
	return out
end

return NightSpawns
