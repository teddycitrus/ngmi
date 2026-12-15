--!strict
--------------------------------------------------------------------------------
-- Items/Store.luau
-- Every player's slots, and the only code that changes them. Capacity is
-- GameConfig.Player.inventorySlots plus one for the Stack "intern". Each
-- change is sent to the owner on InventoryUpdated as { capacity, slots },
-- where an empty slot is false (a nil would cut the array short in transit).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared:WaitForChild("ItemConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local WorldItems = require(script.Parent:WaitForChild("WorldItems"))
local Plunger = require(script.Parent:WaitForChild("Plunger"))

local InventoryUpdated = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("InventoryUpdated") :: RemoteEvent

local Store = {}

export type Slot = { itemId: string, count: number, ammo: number? }
export type Inventory = { capacity: number, slots: { [number]: Slot } }

Store.MAX_CAPACITY = GameConfig.Player.inventorySlots + ItemConfig.internBonusSlots

local MAX_CAPACITY = Store.MAX_CAPACITY
local inventories: { [Player]: Inventory } = {}

function Store.get(player: Player): Inventory?
	return inventories[player]
end

function Store.all(): { [Player]: Inventory }
	return inventories
end

function Store.forget(player: Player)
	inventories[player] = nil
end

function Store.capacityFor(player: Player): number
	local bonus = if player:GetAttribute("Stack") == "intern" then ItemConfig.internBonusSlots else 0
	return GameConfig.Player.inventorySlots + bonus
end

--- Downed and Turned players keep their hands off items.
function Store.canAct(player: Player): boolean
	return player:GetAttribute("Downed") ~= true and player:GetAttribute("Turned") ~= true
end

function Store.sync(player: Player)
	local inv = inventories[player]
	if not inv then
		return
	end
	local slots: { any } = table.create(inv.capacity, false)
	for i = 1, inv.capacity do
		slots[i] = inv.slots[i] or false
	end
	InventoryUpdated:FireClient(player, { capacity = inv.capacity, slots = slots })
	Plunger.refresh(player)
end

function Store.rootOf(player: Player): BasePart?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- The floor under a point (ignoring characters and pickups), or the point.
function Store.floorBelow(pos: Vector3, player: Player?): Vector3
	local ignore: { Instance } = { WorldItems.folder() }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(pos + Vector3.new(0, 1, 0), Vector3.new(0, -12, 0), params)
	if hit then
		return hit.Position
	end
	local root = player and Store.rootOf(player)
	return if root then root.Position - Vector3.new(0, 2.9, 0) else pos
end

--- Add one item. Stacks when it can; `ammo` overrides a fresh can's charge.
function Store.addItem(player: Player, itemId: string, ammo: number?): boolean
	local inv = inventories[player]
	local def = ItemConfig.items[itemId]
	if not inv or not def then
		return false
	end
	if def.maxStack > 1 then
		for i = 1, inv.capacity do
			local slot = inv.slots[i]
			if slot and slot.itemId == itemId and slot.count < def.maxStack then
				slot.count += 1
				Store.sync(player)
				return true
			end
		end
	end
	for i = 1, inv.capacity do
		if inv.slots[i] == nil then
			inv.slots[i] = { itemId = itemId, count = 1, ammo = ammo or def.ammoCapacity }
			Store.sync(player)
			return true
		end
	end
	return false
end

--- Take one item out of a slot.
function Store.removeOne(player: Player, index: number)
	local inv = inventories[player]
	local slot = inv and inv.slots[index]
	if not (inv and slot) then
		return
	end
	if slot.count > 1 then
		slot.count -= 1
	else
		inv.slots[index] = nil
	end
	Store.sync(player)
end

function Store.hasItem(player: Player, itemId: string): boolean
	local inv = inventories[player]
	if inv then
		for _, slot in inv.slots do
			if slot.itemId == itemId then
				return true
			end
		end
	end
	return false
end
Plunger.has = function(player: Player): boolean
	return Store.hasItem(player, "plunger")
end

--- Put a whole slot on the floor near a point.
function Store.spillSlot(player: Player, index: number, near: Vector3)
	local inv = inventories[player]
	local slot = inv and inv.slots[index]
	if not (inv and slot) then
		return
	end
	inv.slots[index] = nil
	for k = 1, slot.count do
		local a = (index * 1.7 + k) * 1.3
		local floor = Store.floorBelow(near + Vector3.new(math.cos(a), 0, math.sin(a)) * 1.6, player)
		WorldItems.spawn(slot.itemId, WorldItems.rest(floor, slot.itemId), slot.ammo)
	end
end

function Store.spillAll(player: Player)
	local inv = inventories[player]
	local root = Store.rootOf(player)
	if not inv then
		return
	end
	for i = 1, MAX_CAPACITY do
		if root then
			Store.spillSlot(player, i, root.Position)
		else
			inv.slots[i] = nil
		end
	end
	Store.sync(player)
end

function Store.clearInventory(player: Player)
	local inv = inventories[player]
	if inv then
		table.clear(inv.slots)
		Store.sync(player)
	end
end

function Store.initInventory(player: Player)
	if not inventories[player] then
		inventories[player] = { capacity = Store.capacityFor(player), slots = {} }
	end
end

--- The Stack attribute changed (Meta sets it): resize, spilling any overflow.
function Store.refreshCapacity(player: Player)
	local inv = inventories[player]
	if not inv then
		return
	end
	local capacity = Store.capacityFor(player)
	if capacity < inv.capacity then
		local root = Store.rootOf(player)
		for i = capacity + 1, inv.capacity do
			if root then
				Store.spillSlot(player, i, root.Position)
			else
				inv.slots[i] = nil
			end
		end
	end
	inv.capacity = capacity
	Store.sync(player)
end

return Store
