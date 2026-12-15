--!strict
--------------------------------------------------------------------------------
-- Power/Racks.luau
-- The server racks: the optional "shut Nimbus down" objective. A rack can be
-- repaired while its floor has power; a fixed rack stays fixed for the night.
-- PowerManager decides what a repair means (objective text, securing a floor).
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local Racks = {}

export type Rack = {
	model: Model,
	body: BasePart,
	prompt: ProximityPrompt,
	status: BasePart?,
	floor: number,
	fixed: boolean,
	highlight: Highlight?,
}

local RED = Color3.fromRGB(220, 60, 50) -- down
local AMBER = Color3.fromRGB(230, 180, 40) -- powered, awaiting repair
local GREEN = Color3.fromRGB(60, 210, 90) -- back online

local racks: { Rack } = {}
local conns: { RBXScriptConnection } = {}
local fixedCount = 0

local function floorIndex(y: number): number
	return math.clamp(math.floor(y / 18), 0, 2)
end

local function dropHighlight(rack: Rack)
	if rack.highlight then
		rack.highlight:Destroy()
		rack.highlight = nil
	end
end

function Racks.count(): number
	return #racks
end

function Racks.fixed(): number
	return fixedCount
end

--- True when the floor has racks and every one of them is fixed.
function Racks.floorDone(floor: number): boolean
	local any = false
	for _, rack in racks do
		if rack.floor == floor then
			any = true
			if not rack.fixed then
				return false
			end
		end
	end
	return any
end

--- Forget the previous night and find the racks again, all down and locked.
--- `canRepair(player)` gates the prompt; `onFixed(rack)` runs after a repair.
function Racks.setup(canRepair: (Player) -> boolean, onFixed: (Rack) -> ())
	Racks.teardown()
	table.clear(racks)
	fixedCount = 0
	for _, m in CollectionService:GetTagged(GameConfig.TAGS.SERVER_RACK) do
		local body = if m:IsA("Model") then m.PrimaryPart else nil
		local prompt = body and body:FindFirstChildOfClass("ProximityPrompt")
		if m:IsA("Model") and body and prompt then
			prompt.Enabled = false
			local status = m:FindFirstChild("Status")
			local statusPart = if status and status:IsA("BasePart") then status else nil
			if statusPart then
				statusPart.Color = RED
			end
			local rack: Rack = {
				model = m,
				body = body,
				prompt = prompt,
				status = statusPart,
				floor = floorIndex(body.Position.Y),
				fixed = false,
				highlight = nil,
			}
			table.insert(
				conns,
				prompt.Triggered:Connect(function(player: Player)
					if rack.fixed or not prompt.Enabled or not canRepair(player) then
						return
					end
					rack.fixed = true
					prompt.Enabled = false
					dropHighlight(rack)
					if rack.status then
						rack.status.Color = GREEN
					end
					fixedCount += 1
					onFixed(rack)
				end)
			)
			table.insert(racks, rack)
		end
	end
end

--- The floor has power: its unfixed racks can be repaired and are outlined
--- (cyan, through walls) so players can find them.
function Racks.enableFloor(floor: number)
	for _, rack in racks do
		if rack.floor == floor and not rack.fixed then
			rack.prompt.Enabled = true
			if rack.status then
				rack.status.Color = AMBER
			end
			if not rack.highlight then
				local hl = Instance.new("Highlight")
				hl.Name = "ServerHighlight"
				hl.FillColor = Color3.fromRGB(40, 170, 255)
				hl.OutlineColor = Color3.fromRGB(160, 230, 255)
				hl.FillTransparency = 0.5
				hl.OutlineTransparency = 0
				hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				hl.Adornee = rack.model
				hl.Parent = rack.model
				rack.highlight = hl
			end
		end
	end
end

--- The floor lost power: its unfixed racks go dead again.
function Racks.disableFloor(floor: number)
	for _, rack in racks do
		if rack.floor == floor and not rack.fixed then
			rack.prompt.Enabled = false
			dropHighlight(rack)
			if rack.status then
				rack.status.Color = RED
			end
		end
	end
end

--- End of the night: prompts off, outlines gone, listeners dropped.
function Racks.teardown()
	for _, conn in conns do
		conn:Disconnect()
	end
	table.clear(conns)
	for _, rack in racks do
		rack.prompt.Enabled = false
		dropHighlight(rack)
	end
end

return Racks
