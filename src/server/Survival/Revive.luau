--!strict
--------------------------------------------------------------------------------
-- Survival/Revive.luau
-- The revive ProximityPrompt on a downed player's body: hold E (or the touch
-- caption PromptCaption draws) for reviveSeconds within reviveRange.
-- SurvivalManager decides who may revive; this only builds the prompt and
-- reports holds and completions. The prompt is tagged "RevivePrompt" and
-- carries OwnerUserId so clients can hide it from players who cannot use it.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))

local CFG = NightConfig.Survival

local Revive = {}

function Revive.prompt(
	owner: Player,
	root: BasePart,
	onHold: (reviver: Player, holding: boolean) -> (),
	onDone: (reviver: Player) -> ()
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RevivePrompt"
	prompt.ActionText = "Revive"
	prompt.ObjectText = owner.DisplayName
	prompt.HoldDuration = CFG.reviveSeconds
	prompt.MaxActivationDistance = CFG.reviveRange
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("OwnerUserId", owner.UserId)
	CollectionService:AddTag(prompt, "RevivePrompt")

	prompt.PromptButtonHoldBegan:Connect(function(other: Player)
		onHold(other, true)
	end)
	prompt.PromptButtonHoldEnded:Connect(function(other: Player)
		onHold(other, false)
	end)
	prompt.Triggered:Connect(onDone)

	prompt.Parent = root
	return prompt
end

return Revive
