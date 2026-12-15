--!strict
--------------------------------------------------------------------------------
-- MetaConfig.luau
-- What a player keeps between nights: stacks, swag (hoodies, lanyards,
-- keyboard sound packs), the night ladder and the prices. The server
-- (server/Meta) validates every purchase against this table; the lobby and the
-- results screen read it for names and one-line effects.
--
-- Stack perks are implemented by the systems that own them (they read the
-- player attribute `Stack`); the `effect` text here only describes them.
--------------------------------------------------------------------------------

local MetaConfig = {}

export type Item = {
	id: string,
	name: string,
	price: number,
	effect: string?, -- one line of real information for the picker
	color: Color3?, -- hoodie and lanyard colour
}

export type Kind = "stack" | "hoodie" | "lanyard" | "keyboard"

export type Night = {
	level: number,
	name: string,
	modifier: string,
	effect: string,
}

MetaConfig.STACK_PRICE = 250

-- Revives paid per player per night (each pays NightConfig.Credits.perRevive).
MetaConfig.MAX_PAID_REVIVES = 5

MetaConfig.Stacks = table.freeze({
	{ id = "frontend", name = "Speed Typer", price = 0, effect = "Types code 25% faster" },
	{ id = "intern", name = "Intern", price = 0, effect = "Carries one extra item" },
	{ id = "backend", name = "Fixer", price = 250, effect = "Fixes power panels with a short hold, no puzzle" },
	{ id = "devops", name = "Scout", price = 250, effect = "Sees which floors have power and free computers" },
	{ id = "designer", name = "Sneaky", price = 250, effect = "Running and footsteps make far less noise" },
	{ id = "pm", name = "Leader", price = 250, effect = "Pings show through walls" },
} :: { Item })

-- "none" is the free default in every swag slot except the keyboard, where it
-- is the stock laptop.
MetaConfig.Hoodies = table.freeze({
	{ id = "none", name = "Your own clothes", price = 0 },
	{ id = "charcoal", name = "Charcoal", price = 100, color = Color3.fromRGB(52, 54, 60) },
	{ id = "forest", name = "Forest", price = 100, color = Color3.fromRGB(46, 84, 62) },
	{ id = "navy", name = "Navy", price = 150, color = Color3.fromRGB(34, 52, 96) },
	{ id = "maroon", name = "Maroon", price = 150, color = Color3.fromRGB(110, 34, 44) },
	{ id = "nimbus", name = "Nimbus Blue", price = 200, color = Color3.fromRGB(86, 156, 214) },
	{ id = "gold", name = "Finalist Gold", price = 300, color = Color3.fromRGB(206, 164, 62) },
} :: { Item })

MetaConfig.Lanyards = table.freeze({
	{ id = "none", name = "No lanyard", price = 0 },
	{ id = "hacker", name = "Hacker", price = 80, color = Color3.fromRGB(58, 110, 190) },
	{ id = "mentor", name = "Mentor", price = 80, color = Color3.fromRGB(64, 150, 92) },
	{ id = "organizer", name = "Organizer", price = 80, color = Color3.fromRGB(190, 60, 60) },
	{ id = "sponsor", name = "Sponsor", price = 80, color = Color3.fromRGB(226, 226, 230) },
} :: { Item })

MetaConfig.Keyboards = table.freeze({
	{ id = "laptop", name = "Laptop", price = 0, effect = "Stock laptop keys" },
	{ id = "thock", name = "Thock", price = 200, effect = "Deep linear switches" },
	{ id = "clicky", name = "Clicky", price = 200, effect = "Loud blue switches" },
	{ id = "typewriter", name = "Typewriter", price = 200, effect = "Typebars and a carriage bell" },
} :: { Item })

MetaConfig.Kinds = table.freeze({ "stack", "hoodie", "lanyard", "keyboard" } :: { Kind })

MetaConfig.KindTitle = table.freeze({
	stack = "Role",
	hoodie = "Hoodie",
	lanyard = "Lanyard",
	keyboard = "Keyboard",
})

MetaConfig.Defaults = table.freeze({
	stack = "frontend",
	hoodie = "none",
	lanyard = "none",
	keyboard = "laptop",
})

MetaConfig.MAX_NIGHT = 6
MetaConfig.OVERTIME_LEVEL = 6

MetaConfig.Nights = table.freeze({
	{ level = 1, name = "Crunch", modifier = "", effect = "Code 5 app parts before 6 AM" },
	{ level = 2, name = "Server Crash", modifier = "prod_down", effect = "Code 7 app parts before 6 AM" },
	{ level = 3, name = "Lights Out", modifier = "lights_out", effect = "No flashlights" },
	{ level = 4, name = "Double Storm", modifier = "double_storm", effect = "The power cuts out every half hour" },
	{ level = 5, name = "Everyone's NGMI", modifier = "everyone", effect = "Every monster from midnight, 7 app parts" },
	{ level = 6, name = "Overtime", modifier = "overtime", effect = "No 6 AM. Score is hours survived" },
} :: { Night })

local LISTS: { [string]: { Item } } = {
	stack = MetaConfig.Stacks,
	hoodie = MetaConfig.Hoodies,
	lanyard = MetaConfig.Lanyards,
	keyboard = MetaConfig.Keyboards,
}

--- Every item of a kind, in shop order. Empty for an unknown kind.
function MetaConfig.items(kind: string): { Item }
	return LISTS[kind] or {}
end

function MetaConfig.find(kind: string, id: string): Item?
	for _, item in MetaConfig.items(kind) do
		if item.id == id then
			return item
		end
	end
	return nil
end

function MetaConfig.night(level: number): Night
	return MetaConfig.Nights[math.clamp(math.floor(level), 1, MetaConfig.MAX_NIGHT)]
end

--- Highest ladder level a leader may pick: one past the highest night they
--- have won (Overtime, level 6, opens after winning night 5).
function MetaConfig.maxNightFor(highestNightWon: number): number
	return math.clamp(math.floor(highestNightWon) + 1, 1, MetaConfig.MAX_NIGHT)
end

--- Key of a swag item in a profile's ownedCosmetics set.
function MetaConfig.cosmeticKey(kind: string, id: string): string
	return kind .. "_" .. id
end

return table.freeze(MetaConfig)
