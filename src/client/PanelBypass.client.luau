--!strict
--------------------------------------------------------------------------------
-- PanelBypass.client.luau
-- Backend stack: electrical panels are repaired by holding the prompt for
-- NightConfig.Power.backendRepairSeconds instead of solving the wire puzzle.
-- The hold is set on this client's copy of each panel prompt (prompt
-- properties changed locally stay local); InteractionManager sees the Stack
-- attribute when the prompt completes and skips the puzzle.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)

local PANEL_TAG: string = GameConfig.TAGS.ELECTRICAL_PANEL
local player = Players.LocalPlayer

local function apply(prompt: ProximityPrompt)
	local backend = player:GetAttribute("Stack") == "backend"
	prompt.HoldDuration = if backend then NightConfig.Power.backendRepairSeconds else 0
	prompt.ActionText = if backend then "Bypass" else "Rewire"
end

local function applyAll()
	for _, panel in CollectionService:GetTagged(PANEL_TAG) do
		local prompt = panel:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			apply(prompt)
		end
	end
end

local function watch(panel: Instance)
	local prompt = panel:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		apply(prompt)
	end
	-- InteractionManager adds the prompt a moment after the map is built.
	panel.ChildAdded:Connect(function(child: Instance)
		if child:IsA("ProximityPrompt") then
			apply(child)
		end
	end)
end

for _, panel in CollectionService:GetTagged(PANEL_TAG) do
	watch(panel)
end
CollectionService:GetInstanceAddedSignal(PANEL_TAG):Connect(watch)
player:GetAttributeChangedSignal("Stack"):Connect(applyAll)
