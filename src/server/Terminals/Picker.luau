--!strict
--------------------------------------------------------------------------------
-- Terminals/Picker.luau
-- Chooses the night's terminals from the venue's real Workstation models
-- (contract: "Desk" top, optional "Seat" typist marker, optional "Monitor"
-- model with a "Screen") and dresses each with a prompt anchor and a status
-- bar. The cue is Neon parts only: no lights, no SurfaceGuis.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")

local Picker = {}

Picker.TAG = "Terminal"

export type Station = {
	id: string,
	floor: number,
	model: Model,
	desk: BasePart,
	anchor: BasePart,
	bar: BasePart,
	prompt: ProximityPrompt,
	screen: BasePart?,
	screenColor: Color3?,
}

export type Cue = "free" | "busy" | "off"

local CUE_COLOR: { [Cue]: Color3 } = {
	free = Color3.fromRGB(90, 255, 140),
	busy = Color3.fromRGB(255, 190, 70),
	off = Color3.fromRGB(46, 30, 30),
}
local SCREEN_COLOR: { [Cue]: Color3 } = {
	free = Color3.fromRGB(40, 150, 80),
	busy = Color3.fromRGB(60, 190, 100),
	off = Color3.fromRGB(14, 16, 18),
}

local function floorIndex(y: number): number
	return math.clamp(math.floor(y / 18), 0, 2)
end

type Candidate = { model: Model, desk: BasePart, score: number }

local function shuffle<T>(list: { T }, rng: Random)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

--- Every usable workstation, grouped by floor and then by room (the parent).
local function gather(): { [number]: { [Instance]: { Candidate } } }
	local byFloor: { [number]: { [Instance]: { Candidate } } } = { [0] = {}, [1] = {}, [2] = {} }
	local root = workspace:FindFirstChild("Map") or workspace
	for _, d in root:GetDescendants() do
		if d:IsA("Model") and d.Name == "Workstation" and d.Parent then
			local desk = d:FindFirstChild("Desk")
			if desk and desk:IsA("BasePart") then
				-- An empty seat means no ambient typist is in the way, and a
				-- monitor gives the terminal a screen to light.
				local score = 0
				if d:FindFirstChild("Monitor") then
					score += 2
				end
				if not d:FindFirstChild("Seat") then
					score += 1
				end
				local rooms = byFloor[floorIndex(desk.Position.Y)]
				local room = d.Parent
				local list = rooms[room]
				if not list then
					list = {}
					rooms[room] = list
				end
				table.insert(list, { model = d, desk = desk, score = score })
			end
		end
	end
	return byFloor
end

--- Up to `perFloor` workstations on each floor, one per room before any room
--- gets a second.
function Picker.choose(perFloor: number, rng: Random): { { model: Model, desk: BasePart, floor: number } }
	local out = {}
	for floor, rooms in gather() do
		local order: { { Candidate } } = {}
		for _, list in rooms do
			shuffle(list, rng)
			table.sort(list, function(a, b)
				return a.score > b.score
			end)
			table.insert(order, list)
		end
		shuffle(order, rng)
		local taken = 0
		local round = 1
		while taken < perFloor do
			local any = false
			for _, list in order do
				local c = list[round]
				if c and taken < perFloor then
					any = true
					taken += 1
					table.insert(out, { model = c.model, desk = c.desk, floor = floor })
				end
			end
			if not any then
				break
			end
			round += 1
		end
	end
	return out
end

local function neon(name: string, size: Vector3, cf: CFrame, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	return p
end

--- Tag a workstation as a terminal and add its prompt anchor and status bar.
function Picker.dress(model: Model, desk: BasePart, floor: number, id: string): Station
	-- Seat side of the desk, a little above the top, so the prompt shows to
	-- someone standing where the typist would sit.
	local anchor = neon("TerminalAnchor", Vector3.new(0.4, 0.4, 0.4), desk.CFrame * CFrame.new(0, 0.7, 0.9), model)
	anchor.Transparency = 1
	-- A strip above the monitor bezel: readable across a dark room.
	local bar = neon("TerminalBar", Vector3.new(3.2, 0.14, 0.14), desk.CFrame * CFrame.new(0, 2.5, -1.02), model)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TerminalPrompt"
	prompt.ActionText = "Commit"
	prompt.ObjectText = "Terminal"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = anchor

	local screen: BasePart? = nil
	local monitor = model:FindFirstChild("Monitor")
	local found = monitor and monitor:FindFirstChild("Screen")
	if found and found:IsA("BasePart") then
		screen = found
	end

	model:SetAttribute("Floor", floor)
	model:SetAttribute("TerminalId", id)
	model:SetAttribute("InUse", false)
	CollectionService:AddTag(model, Picker.TAG)

	return {
		id = id,
		floor = floor,
		model = model,
		desk = desk,
		anchor = anchor,
		bar = bar,
		prompt = prompt,
		screen = screen,
		screenColor = if screen then screen.Color else nil,
	}
end

function Picker.setCue(station: Station, cue: Cue)
	station.bar.Color = CUE_COLOR[cue]
	station.bar.Material = if cue == "off" then Enum.Material.SmoothPlastic else Enum.Material.Neon
	local screen = station.screen
	if screen and screen.Parent then
		screen.Color = SCREEN_COLOR[cue]
	end
end

--- Put the workstation back the way the venue built it.
function Picker.strip(station: Station)
	station.anchor:Destroy()
	station.bar:Destroy()
	local screen = station.screen
	if screen and screen.Parent and station.screenColor then
		screen.Color = station.screenColor
	end
	local model = station.model
	if model.Parent then
		CollectionService:RemoveTag(model, Picker.TAG)
		model:SetAttribute("Floor", nil)
		model:SetAttribute("TerminalId", nil)
		model:SetAttribute("InUse", nil)
	end
end

return Picker
