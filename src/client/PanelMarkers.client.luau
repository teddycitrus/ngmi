--!strict
--------------------------------------------------------------------------------
-- PanelMarkers.client.luau
-- Outlines tripped electrical panels through walls, but only the ones on the
-- local player's floor and within MARKER_RANGE studs, so the dark building
-- does not fill with markers. A panel is tripped while its ProximityPrompt is
-- enabled (PowerManager turns the prompt on when it trips, off when fixed).
-- Outline only, no fill: it reads as "the panel is there", not as a box.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local PANEL_TAG = GameConfig.TAGS.ELECTRICAL_PANEL
local FLOOR_HEIGHT = 18 -- matches PowerManager floorIndex
local MARKER_RANGE = 90
local REFRESH_SECONDS = 0.4
local OUTLINE = Color3.fromRGB(255, 190, 110)

local player = Players.LocalPlayer
local markers: { [BasePart]: Highlight } = {}

local function floorOf(y: number): number
	return math.clamp(math.floor(y / FLOOR_HEIGHT), 0, 2)
end

local function isTripped(panel: BasePart): boolean
	local prompt = panel:FindFirstChildOfClass("ProximityPrompt")
	return prompt ~= nil and prompt.Enabled and panel:GetAttribute("IsRepaired") ~= true
end

local function setMarker(panel: BasePart, on: boolean)
	local h = markers[panel]
	if on and not h then
		local hl = Instance.new("Highlight")
		hl.Name = "PanelMarker"
		hl.FillTransparency = 1
		hl.OutlineColor = OUTLINE
		hl.OutlineTransparency = 0.15
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Adornee = panel
		hl.Parent = panel
		markers[panel] = hl
	elseif not on and h then
		h:Destroy()
		markers[panel] = nil
	end
end

local function refresh()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local down = player:GetAttribute("Downed") == true or player:GetAttribute("Turned") == true
	local myFloor = root and floorOf(root.Position.Y)
	for _, inst in CollectionService:GetTagged(PANEL_TAG) do
		if inst:IsA("BasePart") then
			local show = false
			if root and not down and isTripped(inst) then
				local here = inst.Position
				show = floorOf(here.Y) == myFloor and (here - root.Position).Magnitude <= MARKER_RANGE
			end
			setMarker(inst, show)
		end
	end
	for panel in markers do
		if not panel.Parent then
			markers[panel] = nil
		end
	end
end

while true do
	refresh()
	task.wait(REFRESH_SECONDS)
end
