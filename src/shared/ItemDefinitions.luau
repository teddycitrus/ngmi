--!strict
--------------------------------------------------------------------------------
-- ItemDefinitions.luau
-- Display registry of items, kept for the scripts that read it (QuestUI shows
-- reward names through `getItem`). Everything is derived from ItemConfig, the
-- one place items are defined, plus the quest-only entries that never sit in
-- the hotbar.
--------------------------------------------------------------------------------

local ItemConfig = require(script.Parent:WaitForChild("ItemConfig"))

export type ItemType = "weapon" | "consumable" | "tool" | "quest"

export type ItemDefinition = {
	id: string,
	name: string,
	description: string,
	itemType: ItemType,
	maxStack: number,
	icon: string,
	ammo: number?,
}

local Items: { [string]: ItemDefinition } = {}

for id, def in ItemConfig.items do
	Items[id] = table.freeze({
		id = id,
		name = def.displayName,
		description = def.description,
		itemType = if def.isWeapon then "weapon" :: ItemType else "consumable" :: ItemType,
		maxStack = def.maxStack,
		icon = def.icon,
		ammo = def.ammoCapacity,
	})
end

-- Quest item of the Chair Hoarder side quest (picked up through
-- InteractionManager, never carried in a slot).
Items.chair = table.freeze({
	id = "chair",
	name = "Chair",
	description = "A folding chair. Someone needs this.",
	itemType = "quest" :: ItemType,
	maxStack = 1,
	icon = "CHAIR",
})

--- The definition for an id, or nil if unknown.
local function getItem(id: string): ItemDefinition?
	return Items[id]
end

return table.freeze({
	Items = table.freeze(Items),
	getItem = getItem,
})
