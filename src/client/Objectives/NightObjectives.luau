--!strict
--------------------------------------------------------------------------------
-- Objectives/NightObjectives.luau
-- The night's objective list, read straight from replicated state so it is
-- always right, for late joiners too:
--
--   Restore power          workspace FloorPower0/1/2 (shown once a floor is dark)
--   Ship commits n/N       ReplicatedStorage.Night Commits / CommitsNeeded
--   Eat a slice of pizza   bonus, while Night.PizzaOut (9:45 PM to the doze);
--                          ticked by the player attribute AtePizza
--   Get to the demo room   once Night.DemoOpen is set or the project has shipped;
--                          ticked while the local player has InDemoRoom
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ObjectivePlan = require(script.Parent:WaitForChild("ObjectivePlan"))
local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))

type Objective = ObjectivePlan.Objective

local NightObjectives = {}

local FLOORS = 3
local NIGHT_ATTRIBUTES = { "Hour", "Commits", "CommitsNeeded", "DemoOpen", "PizzaOut" }

local player = Players.LocalPlayer

local function nightFolder(): Instance?
	return ReplicatedStorage:FindFirstChild("Night")
end

local function numberAttr(inst: Instance?, name: string, default: number): number
	local value = inst and inst:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function objective(id: string, text: string, completed: boolean, bonus: boolean?): Objective
	return {
		id = id,
		text = text,
		completed = completed,
		dynamicText = nil,
		optional = bonus == true,
		gated = false,
		revealed = true,
		passive = false,
	}
end

--- The objectives to show right now, in order.
function NightObjectives.list(): { Objective }
	local night = nightFolder()
	local out: { Objective } = {}

	-- The evening, before midnight: find the desk, get one commit in.
	if numberAttr(night, "Hour", -1) < 0 and numberAttr(night, "Clock", 0) >= 12 then
		local cap = NightConfig.Evening.commitCap
		local found = player:GetAttribute("FoundDesk") == true
		table.insert(out, objective("evening_desk", "Find your desk", found))
		if found then
			local first = numberAttr(night, "Commits", 0) >= cap
			table.insert(out, objective("evening_commit", "Code the first part of your app", first))
		end
		if night ~= nil and night:GetAttribute("PizzaOut") == true then
			local ate = player:GetAttribute("AtePizza") == true
			table.insert(out, objective("evening_pizza", "Eat some pizza on floor 2", ate, true))
		end
		return out
	end

	local dark = 0
	for floor = 0, FLOORS - 1 do
		if workspace:GetAttribute("FloorPower" .. floor) == false then
			dark += 1
		end
	end
	-- From midnight on the power is part of the night, lit or not.
	if dark > 0 or numberAttr(night, "Hour", -1) >= 0 then
		local text = string.format("Restore power (%d/%d floors)", FLOORS - dark, FLOORS)
		table.insert(out, objective("night_power", text, dark == 0))
	end

	local commits = numberAttr(night, "Commits", 0)
	local needed = numberAttr(night, "CommitsNeeded", 5)
	local shipped = commits >= needed
	table.insert(
		out,
		objective("night_commits", string.format("Code your app %d/%d", math.min(commits, needed), needed), shipped)
	)

	if shipped or (night ~= nil and night:GetAttribute("DemoOpen") == true) then
		local inside = player:GetAttribute("InDemoRoom") == true
		table.insert(out, objective("night_demo", "Get to the demo room", inside))
	end
	return out
end

--- Call `onChange` whenever anything the list is built from changes.
function NightObjectives.watch(onChange: () -> ())
	for floor = 0, FLOORS - 1 do
		workspace:GetAttributeChangedSignal("FloorPower" .. floor):Connect(onChange)
	end
	player:GetAttributeChangedSignal("InDemoRoom"):Connect(onChange)
	player:GetAttributeChangedSignal("FoundDesk"):Connect(onChange)
	player:GetAttributeChangedSignal("AtePizza"):Connect(onChange)
	task.spawn(function()
		-- Created by the server Director at boot; may replicate after this runs.
		local night = ReplicatedStorage:WaitForChild("Night", 120)
		if not night then
			return
		end
		for _, name in NIGHT_ATTRIBUTES do
			night:GetAttributeChangedSignal(name):Connect(onChange)
		end
		onChange()
	end)
end

return NightObjectives
