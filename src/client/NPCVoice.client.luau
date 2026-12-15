--!strict
--------------------------------------------------------------------------------
-- NPCVoice.client.luau
-- Speaks the named NPCs' recorded lines from their heads: the idle barks
-- NPCManager publishes as the "Bark" attribute, and the corruption mutters it
-- writes into each corrupting NPC's MutterBubble. Lines with no recording
-- (or before the audio is uploaded) stay text only.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioPlayer = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Audio"):WaitForChild("Player"))

local player = Players.LocalPlayer

local BARK_RANGE = 35 -- matches PromptCaption's HEAR_RANGE: heard where it is shown
local MUTTER_RANGE = 40

local watched: { [Model]: boolean } = {}

local function speakerOf(model: Model): string?
	local name = model:GetAttribute("SpeakerName")
	return if typeof(name) == "string" then string.lower(name) else nil
end

local function within(model: Model, range: number): boolean
	if workspace.CurrentCamera.CameraType == Enum.CameraType.Scriptable then
		return false -- cutscenes carry their own sound
	end
	if player:GetAttribute("InDialogue") == true then
		return false
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (model:GetPivot().Position - root.Position).Magnitude <= range
end

local function say(model: Model, line: string, range: number)
	local head = model:FindFirstChild("Head")
	AudioPlayer.voice(line, speakerOf(model), {
		parent = if head and head:IsA("BasePart") then head else nil,
		maxDistance = range + 10,
	})
end

local function watchMutter(model: Model, label: TextLabel)
	label:GetPropertyChangedSignal("Text"):Connect(function()
		local line = label.Text
		if line ~= "" and within(model, MUTTER_RANGE) then
			say(model, line, MUTTER_RANGE)
		end
	end)
end

local function watch(inst: Instance)
	if not inst:IsA("Model") or watched[inst] then
		return
	end
	local model = inst :: Model
	watched[model] = true
	model:GetAttributeChangedSignal("Bark"):Connect(function()
		local line = model:GetAttribute("Bark")
		if typeof(line) == "string" and within(model, BARK_RANGE) then
			say(model, line, BARK_RANGE)
		end
	end)
	model.DescendantAdded:Connect(function(d: Instance)
		if d:IsA("TextLabel") and d.Name == "MutterText" then
			watchMutter(model, d)
		end
	end)
	local existing = model:FindFirstChild("MutterText", true)
	if existing and existing:IsA("TextLabel") then
		watchMutter(model, existing)
	end
	model.Destroying:Connect(function()
		watched[model] = nil
	end)
end

for _, m in CollectionService:GetTagged("NPC") do
	watch(m)
end
CollectionService:GetInstanceAddedSignal("NPC"):Connect(watch)
