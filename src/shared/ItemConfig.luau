--!strict
--------------------------------------------------------------------------------
-- ItemConfig.luau
-- Every item a player can carry: stack limits, ammo, what using it does and
-- the size of its pickup. Read by the server (InventoryManager, Items/*), the
-- hotbar (InventoryUI) and the venue builder (pickup heights on shelves).
--
-- The night (see docs/revamp-spec.md, Items) starts with empty slots; the
-- `night` block says what spawns around the venue and how the duck flies.
--------------------------------------------------------------------------------

export type ItemDefinition = {
	id: string,
	displayName: string,
	description: string,
	icon: string, -- short text shown in the hotbar slot
	maxStack: number,
	isUsable: boolean,
	isWeapon: boolean,
	ammoCapacity: number?, -- max ammo per stack (nil = not ammo-based)
	sprayCost: number?, -- ammo consumed per use (for spray weapons)
	useEffect: string?, -- spray, refill_stamina, recharge_flashlight, melee, throw
	stunDuration: number?, -- how long NGMIs are stunned
	stunRadius: number?, -- area of effect for stun
	modelColor: Color3, -- colour of the world pickup
	modelSize: Vector3, -- bounding size of the world pickup
}

export type NightSpawn = {
	id: string,
	base: number, -- per floor with one player
	perExtraPlayer: number, -- added per floor for each further player
	first: "supply" | "desk", -- where the first one on a floor goes
}

export type ItemConfigType = {
	items: { [string]: ItemDefinition },
	pickupProximityDistance: number,
	dropOffset: Vector3,
	inventorySlots: number,
	internBonusSlots: number,
	night: {
		spawns: { NightSpawn },
		lightsOutSwap: { [string]: string },
		minSpacing: number,
	},
	duck: {
		speed: number,
		lift: number,
		cooldown: number,
		noiseRadius: number,
		maxFlight: number,
		settle: number,
	},
}

local ItemConfig: ItemConfigType = {
	pickupProximityDistance = 8,
	dropOffset = Vector3.new(0, 1, -3), -- in front of the player
	inventorySlots = 4, -- GameConfig.Player.inventorySlots is the authority
	internBonusSlots = 1, -- Stack "intern"

	night = {
		-- Per floor. Odd ones of a kind go to `first`, even ones to the other
		-- place, so both supply rooms and desks are worth searching.
		spawns = {
			{ id = "deodorant", base = 1, perExtraPlayer = 0.5, first = "supply" },
			{ id = "energy_drink", base = 1, perExtraPlayer = 0.5, first = "desk" },
			{ id = "battery", base = 1, perExtraPlayer = 0.5, first = "supply" },
			{ id = "rubber_duck", base = 1, perExtraPlayer = 0.34, first = "desk" },
		},
		-- Night modifier lights_out: nobody has a flashlight to recharge.
		lightsOutSwap = { battery = "rubber_duck" },
		minSpacing = 5, -- studs between two pickups
	},

	duck = {
		speed = 46, -- studs/s along the look direction
		lift = 14, -- extra upward speed, so a level throw still arcs
		cooldown = 0.9, -- seconds between throws
		noiseRadius = 50, -- studs; the Noise bus radius where it lands
		maxFlight = 4, -- seconds before a duck that never landed squeaks anyway
		settle = 1.1, -- seconds after landing before it can be picked up
	},

	items = {
		deodorant = {
			id = "deodorant",
			displayName = "Deodorant",
			description = "Stuns an NGMI. Ten sprays to a can.",
			icon = "DEO",
			maxStack = 1,
			isUsable = true,
			isWeapon = true,
			ammoCapacity = 100,
			sprayCost = 10,
			useEffect = "spray",
			stunDuration = 2.0,
			stunRadius = 12,
			modelColor = Color3.fromRGB(100, 200, 255),
			modelSize = Vector3.new(1.1, 1.6, 1.1),
		},

		energy_drink = {
			id = "energy_drink",
			displayName = "Energy Drink",
			description = "Refills sprint energy.",
			icon = "NRG",
			maxStack = 3,
			isUsable = true,
			isWeapon = false,
			useEffect = "refill_stamina",
			modelColor = Color3.fromRGB(70, 200, 120),
			modelSize = Vector3.new(0.7, 1.3, 0.7),
		},

		-- Kept for quest rewards and the venue's shelf markers; same effect as
		-- the drink.
		energy_bar = {
			id = "energy_bar",
			displayName = "Energy Bar",
			description = "Refills sprint energy.",
			icon = "BAR",
			maxStack = 3,
			isUsable = true,
			isWeapon = false,
			useEffect = "refill_stamina",
			modelColor = Color3.fromRGB(180, 120, 60),
			modelSize = Vector3.new(1.5, 0.5, 0.8),
		},

		axe_spray = {
			id = "axe_spray",
			displayName = "Axe Body Spray",
			description = "Longer stun, wider cloud. Four sprays to a can.",
			icon = "AXE",
			maxStack = 1,
			isUsable = true,
			isWeapon = true,
			ammoCapacity = 60,
			sprayCost = 15,
			useEffect = "spray",
			stunDuration = 4.0,
			stunRadius = 18,
			modelColor = Color3.fromRGB(30, 30, 30),
			modelSize = Vector3.new(1.2, 2.0, 1.2),
		},

		battery = {
			id = "battery",
			displayName = "Battery",
			description = "Recharges the flashlight to full.",
			icon = "BAT",
			maxStack = 4,
			isUsable = true,
			isWeapon = false,
			useEffect = "recharge_flashlight",
			modelColor = Color3.fromRGB(60, 200, 90),
			modelSize = Vector3.new(0.7, 1.4, 0.7),
		},

		rubber_duck = {
			id = "rubber_duck",
			displayName = "Rubber Duck",
			description = "Throw it. It squeaks where it lands, and The Crunch goes to look.",
			icon = "DUCK",
			maxStack = 2,
			isUsable = true,
			isWeapon = false,
			useEffect = "throw",
			modelColor = Color3.fromRGB(250, 208, 60),
			modelSize = Vector3.new(1.1, 1.0, 1.3),
		},

		plunger = {
			id = "plunger",
			displayName = "Plunger",
			description = "Swings like a sword. Hits the restroom monster hardest while its core is open.",
			icon = "PLG",
			maxStack = 1,
			isUsable = true,
			isWeapon = true,
			useEffect = "melee",
			stunDuration = 1.0,
			stunRadius = 7,
			modelColor = Color3.fromRGB(120, 70, 40),
			modelSize = Vector3.new(0.8, 3.2, 0.8),
		},

		chair_leg = {
			id = "chair_leg",
			displayName = "Chair Leg",
			description = "An improvised club.",
			icon = "LEG",
			maxStack = 1,
			isUsable = true,
			isWeapon = true,
			useEffect = "melee",
			stunDuration = 1.5,
			stunRadius = 6,
			modelColor = Color3.fromRGB(160, 120, 80),
			modelSize = Vector3.new(0.5, 3, 0.5),
		},
	},
}

return ItemConfig
