--!strict
--------------------------------------------------------------------------------
-- Night/DirectorPizza.luau
-- The evening's bonus: Sarah announces pizza on the second floor at 9:45 PM
-- (NightCinematics). From then until the doze, every open pizza box on that
-- floor carries an "Eat a slice" prompt. One slice each: eating sets the
-- player attribute AtePizza, and StaminaController drains sprint energy slower
-- for the rest of the night.
--
--   Night.PizzaOut   true while the slices are out (the bonus objective shows)
--   Player.AtePizza  this player has had their slice tonight
--   tag BonusTarget  on each box's pizza while out, with BonusLabel and
--                    BonusDoneAttribute, for the client's BonusBeacon
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local State = require(script.Parent:WaitForChild("DirectorState"))
local Layout = require(script.Parent.Parent:WaitForChild("Venue"):WaitForChild("Layout"))

local PIZZA = NightConfig.Pizza

local DirectorPizza = {}

local out = false
local closed = false
local prompts: { ProximityPrompt } = {}
local BONUS_TAG = "BonusTarget"

--- Every open pizza box on the pizza floor.
local function boxes(): { Model }
	local map = workspace:FindFirstChild("Map")
	if not map then
		return {}
	end
	local lo = Layout.floorY(PIZZA.floor)
	local hi = lo + Layout.LEVEL_H
	local found: { Model } = {}
	for _, inst in map:GetDescendants() do
		if inst.Name == "PizzaOpen" and inst:IsA("Model") then
			local y = inst:GetPivot().Position.Y
			if y >= lo and y < hi then
				table.insert(found, inst)
			end
		end
	end
	return found
end

local function eat(player: Player)
	if not out or player:GetAttribute("AtePizza") == true then
		return
	end
	player:SetAttribute("AtePizza", true)
end

local function open()
	out = true
	State.set("PizzaOut", true)
	for _, box in boxes() do
		local part = box:FindFirstChild("Pizza") or box.PrimaryPart or box:FindFirstChildWhichIsA("BasePart")
		if not part or not part:IsA("BasePart") then
			continue
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PizzaPrompt"
		prompt.ActionText = "Eat a slice"
		prompt.ObjectText = "Pizza"
		prompt.HoldDuration = 0.6
		prompt.MaxActivationDistance = 9
		prompt.RequiresLineOfSight = false
		prompt.Triggered:Connect(eat)
		prompt.Parent = part
		table.insert(prompts, prompt)
		part:SetAttribute("BonusLabel", "PIZZA")
		part:SetAttribute("BonusDoneAttribute", "AtePizza")
		CollectionService:AddTag(part, BONUS_TAG)
	end
	print(string.format("[Pizza] out on floor %d: %d boxes", PIZZA.floor + 1, #prompts))
end

local function close()
	out = false
	State.set("PizzaOut", false)
	for _, prompt in prompts do
		local part = prompt.Parent
		if part then
			CollectionService:RemoveTag(part, BONUS_TAG)
		end
		prompt:Destroy()
	end
	table.clear(prompts)
end

function DirectorPizza.reset()
	close()
	closed = false
	for _, player in Players:GetPlayers() do
		player:SetAttribute("AtePizza", nil)
	end
end

function DirectorPizza.step(clock: number)
	if not out and not closed and clock >= PIZZA.outHour and clock < PIZZA.goneHour then
		open()
	elseif out and clock >= PIZZA.goneHour then
		close()
		closed = true
	end
end

return DirectorPizza
