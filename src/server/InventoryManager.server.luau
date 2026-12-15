--!strict
--------------------------------------------------------------------------------
-- InventoryManager.server.luau
-- Server-authoritative inventory.
--
--   * Per-player slots (GameConfig.Player.inventorySlots, one more for the
--     Stack "intern"); pickup, use and drop are all validated here.
--   * The night loadout: at NIGHT2 every inventory is emptied, the player
--     attribute HasFlashlight says whether the night allows a flashlight
--     (false on the lights_out modifier), and items spawn around the venue
--     (Items/NightSpawns), scaled by player count.
--   * Downed or Turned players (player attributes) can't pick up, use or
--     drop; a player who turns spills what they carried.
--
-- Buses (ServerComm): listens GrantItem (player, itemId, count),
-- PoopMonsterDefeated, PhaseChanged;
-- fires WeaponUsed (player, itemId, kind), ItemPickedUp (player, itemId),
-- Noise (pos, radius, player, "duck").
-- Remotes: InventoryUpdated sends { capacity, slots } where an empty slot is
-- false; ItemFX (Net) tells clients about a duck landing.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared:WaitForChild("ItemConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Net = require(Shared:WaitForChild("Net"))
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))
local Items = script.Parent:WaitForChild("Items")
local WorldItems = require(Items:WaitForChild("WorldItems"))
local NightSpawns = require(Items:WaitForChild("NightSpawns"))
local Duck = require(Items:WaitForChild("Duck"))
local Plunger = require(Items:WaitForChild("Plunger"))
local Store = require(Items:WaitForChild("Store"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local PickupItem = Remotes:WaitForChild("PickupItem") :: RemoteEvent
local UseItem = Remotes:WaitForChild("UseItem") :: RemoteEvent
local DropItem = Remotes:WaitForChild("DropItem") :: RemoteEvent
local DeodorantSpray = Remotes:WaitForChild("DeodorantSpray") :: RemoteEvent
local FlashlightRecharge = Remotes:WaitForChild("FlashlightRecharge") :: RemoteEvent
local EnergyRefilled = Remotes:WaitForChild("EnergyRefilled") :: RemoteEvent
local EquipItem = Remotes:WaitForChild("EquipItem") :: RemoteEvent
local ItemFX = Net.remote("ItemFX")
ItemFX.OnServerEvent:Connect(function() end) -- server to client only

local weaponUsedBus = ServerComm.bus("WeaponUsed")
local itemPickedUpBus = ServerComm.bus("ItemPickedUp")
local noiseBus = ServerComm.bus("Noise")

type Slot = Store.Slot

-- Seconds between accepted uses, per effect. Each use fans out to every
-- client (spray VFX) or spawns a part (duck), so a forged UseItem loop must
-- not repeat faster than a real one. Sprays are also bounded by ammo, throws
-- and consumables by their count.
local USE_COOLDOWN: { [string]: number } = {
	melee = 0.5,
	spray = 0.4,
	throw = ItemConfig.duck.cooldown,
	refill_stamina = 0.3,
	recharge_flashlight = 0.3,
}
local MAX_CAPACITY = Store.MAX_CAPACITY

local lastUse: { [Player]: { [string]: number } } = {}
local nightToken = 0
local nightActive = false
local markersOut = false -- the venue's own shelf items are in the world

--------------------------------------------------------------------------------
-- Use
--------------------------------------------------------------------------------

local function sprayPayload(player: Player, def: ItemConfig.ItemDefinition, melee: boolean): { [string]: any }
	local root = Store.rootOf(player)
	return {
		playerId = player.UserId,
		itemId = def.id,
		stunDuration = def.stunDuration or 2,
		stunRadius = def.stunRadius or 12,
		position = if root then root.Position else Vector3.zero,
		isMelee = if melee then true else nil,
	}
end

local function useSpray(player: Player, index: number, slot: Slot, def: ItemConfig.ItemDefinition)
	local cost = def.sprayCost or 0
	local ammo = slot.ammo or 0
	if cost <= 0 or ammo < cost then
		return
	end
	slot.ammo = ammo - cost
	local inv = Store.get(player)
	if inv and ammo - cost <= 0 then
		inv.slots[index] = nil
	end
	-- Clients draw the cloud and report an NGMI hit; NGMIController and the
	-- restroom monster confirm it against this bus.
	DeodorantSpray:FireAllClients(sprayPayload(player, def, false))
	weaponUsedBus:Fire(player, def.id, "spray")
	Store.sync(player)
end

local function useMelee(player: Player, def: ItemConfig.ItemDefinition)
	DeodorantSpray:FireAllClients(sprayPayload(player, def, true))
	weaponUsedBus:Fire(player, def.id, "melee")
	if def.id == "plunger" then
		Plunger.swing(player)
	end
end

local function useThrow(player: Player, index: number, rawDir: any)
	local root = Store.rootOf(player)
	local dir = Duck.direction(rawDir) or (root and root.CFrame.LookVector)
	if not dir then
		return
	end
	local threw = Duck.throw(player, dir, function(pos: Vector3, part: BasePart)
		ItemFX:FireAllClients({ k = "duck", pos = pos, part = part })
		noiseBus:Fire(pos, ItemConfig.duck.noiseRadius, player, "duck")
	end)
	if threw then
		Store.removeOne(player, index)
	end
end

local function useItem(player: Player, index: number, data: { [any]: any })
	local inv = Store.get(player)
	if not inv or index < 1 or index > inv.capacity or not Store.canAct(player) then
		return
	end
	local slot = inv.slots[index]
	local def = slot and ItemConfig.items[slot.itemId]
	if not (slot and def and def.isUsable and def.useEffect) then
		return
	end
	local effect = def.useEffect
	local now = os.clock()
	local used = lastUse[player]
	if not used then
		used = {}
		lastUse[player] = used
	end
	if now - (used[effect] or -math.huge) < (USE_COOLDOWN[effect] or 0.3) then
		return
	end
	used[effect] = now

	if effect == "spray" then
		useSpray(player, index, slot, def)
	elseif effect == "refill_stamina" then
		-- WalkSpeed and the energy bar live in the client's StaminaController.
		Store.removeOne(player, index)
		EnergyRefilled:FireClient(player)
	elseif effect == "recharge_flashlight" then
		Store.removeOne(player, index)
		FlashlightRecharge:FireClient(player)
	elseif effect == "melee" then
		useMelee(player, def)
	elseif effect == "throw" then
		useThrow(player, index, data.dir)
	end
end

--------------------------------------------------------------------------------
-- Drop and pickup
--------------------------------------------------------------------------------

local function dropItem(player: Player, index: number)
	local inv = Store.get(player)
	local root = Store.rootOf(player)
	if not (inv and root) or index < 1 or index > inv.capacity or not Store.canAct(player) then
		return
	end
	local slot = inv.slots[index]
	if not slot then
		return
	end
	local itemId, ammo = slot.itemId, slot.ammo
	Store.removeOne(player, index)
	local ahead = root.Position + root.CFrame.LookVector * -ItemConfig.dropOffset.Z
	WorldItems.spawn(itemId, WorldItems.rest(Store.floorBelow(ahead, player), itemId), ammo)
end

local function handlePickup(player: Player, instanceId: string)
	local model = WorldItems.get(instanceId)
	local part = model and model.PrimaryPart
	local root = Store.rootOf(player)
	if not (part and root) or not Store.canAct(player) then
		return
	end
	local prompt = part:FindFirstChild("PickupPrompt")
	if not (prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled) then
		return -- a duck still in flight
	end
	local itemId = part:GetAttribute("ItemId")
	if typeof(itemId) ~= "string" then
		return
	end
	if (root.Position - part.Position).Magnitude > ItemConfig.pickupProximityDistance + 2 then
		return
	end
	if itemId == "plunger" and Plunger.isBanished() then
		return
	end
	local ammo = part:GetAttribute("Ammo")
	if not Store.addItem(player, itemId, if typeof(ammo) == "number" then ammo else nil) then
		return -- slots full
	end
	WorldItems.remove(instanceId)
	itemPickedUpBus:Fire(player, itemId)
end
WorldItems.onPickup = handlePickup

--------------------------------------------------------------------------------
-- Remotes and buses
--------------------------------------------------------------------------------

local function slotIndexOf(data: any): number?
	if typeof(data) ~= "table" or typeof(data.slotIndex) ~= "number" then
		return nil
	end
	local n = data.slotIndex :: number
	-- rejects NaN and anything outside the largest hotbar
	if not (n >= 1 and n <= MAX_CAPACITY) then
		return nil
	end
	return math.floor(n)
end

UseItem.OnServerEvent:Connect(function(player: Player, data: any)
	local index = slotIndexOf(data)
	if index then
		useItem(player, index, data)
	end
end)

DropItem.OnServerEvent:Connect(function(player: Player, data: any)
	local index = slotIndexOf(data)
	if index then
		dropItem(player, index)
	end
end)

PickupItem.OnServerEvent:Connect(function(player: Player, data: any)
	if typeof(data) == "table" and typeof(data.instanceId) == "string" then
		handlePickup(player, data.instanceId)
	end
end)

-- Which item the client has selected only decides whether their own plunger
-- shows in their hand.
EquipItem.OnServerEvent:Connect(function(player: Player, data: any)
	local itemId = if typeof(data) == "table" then data.itemId else nil
	Plunger.select(player, if typeof(itemId) == "string" then itemId else nil)
end)

ServerComm.bus("GrantItem").Event:Connect(function(player: any, itemId: any, count: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or typeof(itemId) ~= "string" then
		return
	end
	for _ = 1, math.max(1, if typeof(count) == "number" then count else 1) do
		Store.addItem(player, itemId)
	end
end)

-- The restroom monster died: no plunger stays in the game.
ServerComm.bus("PoopMonsterDefeated").Event:Connect(function()
	if Plunger.isBanished() then
		return
	end
	Plunger.setBanished(true)
	for player, inv in Store.all() do
		for i, slot in inv.slots do
			if slot.itemId == "plunger" then
				inv.slots[i] = nil
			end
		end
		Store.sync(player)
	end
	WorldItems.clear("plunger")
end)

--------------------------------------------------------------------------------
-- Night loadout and item spawns
--------------------------------------------------------------------------------

local function nightModifier(): string
	local night = ReplicatedStorage:FindFirstChild("Night")
	local modifier = night and night:GetAttribute("Modifier")
	return if typeof(modifier) == "string" then modifier else ""
end

local function setFlashlights()
	local allowed = not (nightActive and nightModifier() == "lights_out")
	for _, player in Players:GetPlayers() do
		player:SetAttribute("HasFlashlight", allowed)
	end
end

local function clearWorld()
	WorldItems.clear()
	markersOut = false
end

local function spawnMarkerItems()
	if markersOut then
		return
	end
	for _, placement in NightSpawns.markers() do
		markersOut = true
		if not (placement.itemId == "plunger" and Plunger.isBanished()) then
			WorldItems.spawn(placement.itemId, placement.position)
		end
	end
end

local function startNight()
	nightToken += 1
	local my = nightToken
	nightActive = true
	Plunger.setBanished(false)
	clearWorld()
	for _, player in Players:GetPlayers() do
		Store.clearInventory(player)
	end

	task.spawn(function()
		-- The Director creates ReplicatedStorage.Night at match start; give it
		-- a moment so the modifier is known before anything spawns.
		local waited = task.wait(0.5)
		while not ReplicatedStorage:FindFirstChild("Night") and waited < 3 do
			waited += task.wait(0.25)
		end
		if my ~= nightToken then
			return
		end
		setFlashlights()
		local lightsOut = nightModifier() == "lights_out"
		for _ = 1, 6 do
			local plan = NightSpawns.plan(#Players:GetPlayers(), lightsOut)
			if #plan > 0 then
				for _, placement in plan do
					WorldItems.spawn(placement.itemId, placement.position)
				end
				local plunger = NightSpawns.bossPlunger()
				if plunger then
					WorldItems.spawn("plunger", plunger)
				end
				print("[InventoryManager] Night items spawned:", #plan)
				return
			end
			task.wait(2) -- venue not built yet
			if my ~= nightToken then
				return
			end
		end
		warn("[InventoryManager] No item spots found in the venue; the night has no pickups")
	end)
end

local function onPhase(phase: number)
	if phase == GameConfig.Phase.NIGHT2 then
		startNight()
		return
	end
	local wasNight = nightActive
	nightToken += 1
	nightActive = false
	setFlashlights()
	if phase == GameConfig.Phase.LOBBY then
		-- New match incoming: empty hands, and the venue's own shelf items for
		-- anyone walking it outside a night.
		Plunger.setBanished(false)
		clearWorld()
		for _, player in Players:GetPlayers() do
			Store.clearInventory(player)
		end
		spawnMarkerItems()
	elseif wasNight then
		clearWorld()
	end
end

ServerComm.bus("PhaseChanged").Event:Connect(function(phase: any)
	if typeof(phase) == "number" then
		onPhase(phase)
	end
end)

local function watchNightFolder(child: Instance)
	if child.Name == "Night" then
		child:GetAttributeChangedSignal("Modifier"):Connect(setFlashlights)
		setFlashlights()
	end
end
ReplicatedStorage.ChildAdded:Connect(watchNightFolder)
for _, child in ReplicatedStorage:GetChildren() do
	watchNightFolder(child)
end

--------------------------------------------------------------------------------
-- Player lifecycle
--------------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	Store.initInventory(player)
	player:SetAttribute("HasFlashlight", not (nightActive and nightModifier() == "lights_out"))
	task.delay(1, Store.sync, player) -- once the client's hotbar is listening

	player:GetAttributeChangedSignal("Stack"):Connect(function()
		Store.refreshCapacity(player)
	end)
	player:GetAttributeChangedSignal("Turned"):Connect(function()
		if player:GetAttribute("Turned") == true then
			Store.spillAll(player)
		end
	end)
	player.CharacterAdded:Connect(function(char: Model)
		Plunger.characterAdded(player, char)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	Plunger.forget(player)
	lastUse[player] = nil
	Store.forget(player)
end)

-- Boot: a server that starts mid-night (Studio phase jumps) spawns the night
-- set; otherwise the venue's shelf items go out once the map has built.
task.delay(2, function()
	local phaseValue = ReplicatedStorage:FindFirstChild("CurrentPhase")
	if phaseValue and phaseValue:IsA("IntValue") and phaseValue.Value == GameConfig.Phase.NIGHT2 then
		if not nightActive then
			startNight()
		end
	elseif not nightActive then
		spawnMarkerItems()
	end
end)

print("[InventoryManager] Ready")
