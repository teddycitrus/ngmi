--!strict
--------------------------------------------------------------------------------
-- Cutscene/Sleep.luau
-- The Day 1 to Day 2 sleep scene. No match passes through Day 1 any more; it
-- stays for the admin panel and the later daytime hub. A drowsy monologue
-- while the walk slows and the vision swims, a fade to black (the server
-- flips to DAY2 while it is dark), then the player blinks awake.
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Common = require(script.Parent:WaitForChild("Common"))
local Lids = require(script.Parent:WaitForChild("Lids"))

local Sleep = {}

function Sleep.play()
	local player = Players.LocalPlayer
	local char = player.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	local origWalk = 11
	if humanoid and humanoid.WalkSpeed > 0 then
		origWalk = humanoid.WalkSpeed
	end

	local gui, bg = Common.overlay("SleepCutscene", 600)
	local lids = Lids.new(gui)

	-- the player muttering to themselves: small, low on the screen
	local thought = UITheme.label(gui, {
		size = 18,
		font = UITheme.Font.Regular,
		color = Color3.fromRGB(210, 210, 225),
		alignX = Enum.TextXAlignment.Center,
	})
	thought.AnchorPoint = Vector2.new(0.5, 1)
	thought.Size = UDim2.new(0.6, 0, 0, 48)
	thought.Position = UDim2.fromScale(0.5, 0.92)
	thought.TextYAlignment = Enum.TextYAlignment.Bottom
	thought.TextWrapped = true
	thought.TextTransparency = 1
	thought.ZIndex = 10

	local function showThought(text: string, hold: number)
		thought.Text = text
		TweenService:Create(thought, TweenInfo.new(0.6), { TextTransparency = 0 }):Play()
		task.wait(hold)
		TweenService:Create(thought, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
		task.wait(0.62)
	end

	-- (1) Drowsy, still on their feet. Slow the walk, swim the vision.
	Common.fovPull(54, 6)
	local blur = Instance.new("BlurEffect")
	blur.Name = "SleepBlur"
	blur.Size = 0
	blur.Parent = Lighting
	task.spawn(function()
		if humanoid then
			TweenService
				:Create(
					humanoid,
					TweenInfo.new(4.5, Enum.EasingStyle.Quad),
					{ WalkSpeed = math.max(2, origWalk * 0.3) }
				)
				:Play()
		end
		TweenService:Create(blur, TweenInfo.new(2.6, Enum.EasingStyle.Quad), { Size = 22 }):Play()
		task.wait(2.8)
		TweenService:Create(blur, TweenInfo.new(2.4, Enum.EasingStyle.Quad), { Size = 0 }):Play()
	end)
	showThought("*yawn*... I'm running on fumes. I can barely keep my eyes open.", 3)
	showThought("I'll call it. If I'm up before everyone tomorrow, I can beat the competition.", 3.2)

	-- (2) They drift off: controls off, fade to black. DAY2 begins in the dark.
	Common.disableControls()
	TweenService:Create(blur, TweenInfo.new(1.4), { Size = 0 }):Play()
	Common.fade(bg, 0, 1.5)
	if humanoid then
		humanoid.WalkSpeed = origWalk
	end
	task.wait(2.6)

	-- (3) Morning. Blink awake.
	lids.set(1, 0)
	TweenService:Create(bg, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	task.wait(0.6)
	lids.blinkOpen()

	showThought("Morning already? Right, no time to waste. Let's get to work.", 2.6)

	-- (4) Resume gameplay (now in DAY2).
	if humanoid then
		humanoid.WalkSpeed = origWalk
	end
	blur:Destroy()
	gui:Destroy()
	Common.resetLens()
	Common.enableControls()
end

return Sleep
