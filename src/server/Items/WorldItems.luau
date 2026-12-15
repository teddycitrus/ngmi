--!strict
--------------------------------------------------------------------------------
-- Items/WorldItems.luau
-- Pickups lying in the world. Each is a small recognisable model whose
-- "ItemPart" carries the ProximityPrompt and the ItemId / InstanceId / Ammo
-- attributes. InventoryManager owns what a pickup does; this module only
-- builds, tracks and removes the models.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ItemConfig"))

local WorldItems = {}

export type Opts = {
	physics: boolean?, -- unanchored, falls and bounces (a thrown duck)
	pickable: boolean?, -- false keeps the prompt off until setPickable
}

-- Set by InventoryManager: a player triggered the prompt of this pickup.
WorldItems.onPickup = nil :: ((player: Player, instanceId: string) -> ())?

local items: { [string]: Model } = {}
local nextId = 0
local folder: Folder? = nil

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- stands a Cylinder on its end

local function getFolder(): Folder
	local f = folder
	if f and f.Parent then
		return f
	end
	local made = Instance.new("Folder")
	made.Name = "WorldItems"
	made.Parent = workspace
	folder = made
	return made
end

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

--- A decorative, non-colliding piece at `offset` from the pickup's centre.
local function accent(
	model: Model,
	origin: CFrame,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = origin * offset
	p.Parent = model
	return p
end

local function can(model: Model, part: Part, at: CFrame, h: number, dia: number, band: Color3, cap: Color3)
	local plastic = Enum.Material.SmoothPlastic
	part.Shape = Enum.PartType.Cylinder
	part.Size = Vector3.new(h, dia, dia)
	part.CFrame = at * UPRIGHT
	accent(
		model,
		at,
		"Band",
		Enum.PartType.Cylinder,
		Vector3.new(h * 0.28, dia * 1.03, dia * 1.03),
		UPRIGHT,
		band,
		plastic
	)
	accent(
		model,
		at,
		"Cap",
		Enum.PartType.Cylinder,
		Vector3.new(0.18, dia * 0.9, dia * 0.9),
		CFrame.new(0, h / 2 + 0.08, 0) * UPRIGHT,
		cap,
		Enum.Material.Metal
	)
end

--- Shape `part` into the item's body and add its accents.
local function style(model: Model, part: Part, itemId: string, at: CFrame)
	local plastic = Enum.Material.SmoothPlastic
	local block, cyl, ball = Enum.PartType.Block, Enum.PartType.Cylinder, Enum.PartType.Ball
	if itemId == "deodorant" or itemId == "axe_spray" then
		local tall = itemId == "axe_spray"
		local h, dia = if tall then 2.0 else 1.6, if tall then 1.2 else 1.0
		can(model, part, at, h, dia, if tall then rgb(180, 30, 30) else rgb(235, 235, 240), rgb(40, 40, 45))
		accent(
			model,
			at,
			"Nozzle",
			block,
			Vector3.new(0.28, 0.28, 0.28),
			CFrame.new(0, h / 2 + 0.3, 0),
			rgb(225, 225, 230),
			plastic
		)
	elseif itemId == "energy_drink" then
		can(model, part, at, 1.3, 0.7, rgb(20, 22, 26), rgb(190, 192, 198))
	elseif itemId == "battery" then
		can(model, part, at, 1.4, 0.7, rgb(28, 28, 30), rgb(180, 180, 185))
	elseif itemId == "rubber_duck" then
		local orange = rgb(240, 130, 40)
		part.Shape = ball
		part.Size = Vector3.new(1, 1, 1)
		part.Position = at.Position
		accent(model, at, "Head", ball, Vector3.new(0.68, 0.68, 0.68), CFrame.new(0, 0.55, -0.28), part.Color, plastic)
		accent(model, at, "Beak", block, Vector3.new(0.34, 0.12, 0.3), CFrame.new(0, 0.5, -0.7), orange, plastic)
		accent(
			model,
			at,
			"Tail",
			block,
			Vector3.new(0.3, 0.2, 0.3),
			CFrame.new(0, 0.2, 0.52) * CFrame.Angles(math.rad(35), 0, 0),
			part.Color,
			plastic
		)
		for _, sx in { -1, 1 } do
			accent(
				model,
				at,
				"Eye",
				ball,
				Vector3.new(0.12, 0.12, 0.12),
				CFrame.new(sx * 0.2, 0.66, -0.55),
				rgb(20, 20, 24),
				plastic
			)
		end
	elseif itemId == "plunger" then
		part.Shape = cyl
		part.Size = Vector3.new(2.6, 0.28, 0.28)
		part.Color = rgb(120, 80, 45)
		part.Material = Enum.Material.Wood
		part.CFrame = at * CFrame.new(0, 0.6, 0) * UPRIGHT
		accent(
			model,
			at,
			"Cup",
			cyl,
			Vector3.new(0.9, 1.5, 1.5),
			CFrame.new(0, -0.7, 0) * UPRIGHT,
			rgb(150, 45, 45),
			plastic
		)
	elseif itemId == "energy_bar" then
		part.Size = Vector3.new(1.6, 0.45, 0.8)
		part.Color = rgb(70, 50, 35)
		accent(model, at, "Wrapper", block, Vector3.new(0.55, 0.5, 0.85), CFrame.new(), rgb(200, 60, 60), plastic)
	elseif itemId == "chair_leg" then
		part.Shape = cyl
		part.Size = Vector3.new(3, 0.4, 0.4)
		part.Material = Enum.Material.Metal
		part.CFrame = at * UPRIGHT
	end
end

--- Where an item's centre sits so that it rests on a surface point.
function WorldItems.rest(surface: Vector3, itemId: string): Vector3
	local def = ItemConfig.items[itemId]
	local half = if def then def.modelSize.Y / 2 else 0.5
	return surface + Vector3.new(0, half, 0)
end

--- Build a pickup with its centre at `position`.
function WorldItems.spawn(itemId: string, position: Vector3, ammo: number?, opts: Opts?): (Model?, string?)
	local def = ItemConfig.items[itemId]
	if not def then
		return nil, nil
	end
	local o: Opts = opts or {}
	nextId += 1
	local instanceId = "item_" .. tostring(nextId)

	local model = Instance.new("Model")
	model.Name = instanceId

	local part = Instance.new("Part")
	part.Name = "ItemPart"
	part.Size = def.modelSize
	part.Color = def.modelColor
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = CFrame.new(position)
	part.Parent = model
	part:SetAttribute("ItemId", itemId)
	part:SetAttribute("InstanceId", instanceId)
	if ammo then
		part:SetAttribute("Ammo", ammo)
	end

	style(model, part, itemId, CFrame.new(position))

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ItemBillboard"
	billboard.Adornee = part
	billboard.Size = UDim2.fromOffset(150, 26)
	billboard.StudsOffset = Vector3.new(0, 1.8, 0)
	billboard.MaxDistance = 18
	billboard.Parent = part
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = def.displayName
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = billboard

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = "Pick up"
	prompt.ObjectText = def.displayName
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = ItemConfig.pickupProximityDistance
	-- The item's own accent parts sit between the camera and the ItemPart, so
	-- a line-of-sight prompt would never show.
	prompt.RequiresLineOfSight = false
	prompt.Enabled = o.pickable ~= false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		local handler = WorldItems.onPickup
		if handler then
			handler(player, instanceId)
		end
	end)

	if o.physics then
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") and child ~= part then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = part
				weld.Part1 = child
				weld.Parent = child
				child.Anchored = false
			end
		end
		part.CustomPhysicalProperties = PhysicalProperties.new(0.4, 0.6, 0.45)
		part.Anchored = false
	end

	model.PrimaryPart = part
	model.Parent = getFolder()
	items[instanceId] = model
	return model, instanceId
end

function WorldItems.get(instanceId: string): Model?
	local model = items[instanceId]
	if model and model.Parent then
		return model
	end
	return nil
end

function WorldItems.setPickable(instanceId: string, on: boolean)
	local model = WorldItems.get(instanceId)
	local part = model and model.PrimaryPart
	local prompt = part and part:FindFirstChild("PickupPrompt")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = on
	end
end

function WorldItems.remove(instanceId: string)
	local model = items[instanceId]
	items[instanceId] = nil
	if model then
		model:Destroy()
	end
end

--- Remove every pickup, or only those of one item.
function WorldItems.clear(itemId: string?)
	for id, model in items do
		local part = model.PrimaryPart
		if not itemId or (part and part:GetAttribute("ItemId") == itemId) then
			items[id] = nil
			model:Destroy()
		end
	end
end

--- Raycast filter list that ignores every pickup.
function WorldItems.folder(): Folder
	return getFolder()
end

return WorldItems
