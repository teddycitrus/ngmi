--!strict
--------------------------------------------------------------------------------
-- Cutscene/Common.luau
-- Pieces every 2D cutscene shares: player controls, the cutscene lens (FOV
-- pulls and a private blur), a full-screen overlay and timed text.
--
-- The blur is private (CutsceneBlur). LightingController owns GameBlur and
-- NGMIClient owns NGMIProximityBlur, so reusing either would fight them.
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local SceneHold = require(script.Parent:WaitForChild("SceneHold"))

local Common = {}

Common.DEFAULT_FOV = 70

function Common.disableControls()
	SceneHold.controls(false)
end

function Common.enableControls()
	SceneHold.controls(true)
end

function Common.getBlur(): BlurEffect
	local existing = Lighting:FindFirstChild("CutsceneBlur")
	if existing and existing:IsA("BlurEffect") then
		return existing
	end
	local b = Instance.new("BlurEffect")
	b.Name = "CutsceneBlur"
	b.Size = 0
	b.Parent = Lighting
	return b
end

--- Lens pull on a Cubic curve, so a pull and a camera move read as one gesture.
function Common.fovPull(targetFov: number, duration: number, direction: Enum.EasingDirection?): Tween
	local info = TweenInfo.new(duration, Enum.EasingStyle.Cubic, direction or Enum.EasingDirection.InOut)
	local tween = TweenService:Create(workspace.CurrentCamera, info, { FieldOfView = targetFov })
	tween:Play()
	return tween
end

--- Motion blur ramp, matched to a move's duration.
function Common.motionBlur(size: number, duration: number): Tween
	local info = TweenInfo.new(duration, Enum.EasingStyle.Cubic, Enum.EasingDirection.InOut)
	local tween = TweenService:Create(Common.getBlur(), info, { Size = size })
	tween:Play()
	return tween
end

--- Put the lens back where gameplay expects it. Call at every scene teardown.
function Common.resetLens()
	local camera = workspace.CurrentCamera
	TweenService:Create(camera, TweenInfo.new(0.4, Enum.EasingStyle.Cubic), { FieldOfView = Common.DEFAULT_FOV }):Play()
	local blur = Lighting:FindFirstChild("CutsceneBlur")
	if blur and blur:IsA("BlurEffect") then
		TweenService:Create(blur, TweenInfo.new(0.4), { Size = 0 }):Play()
	end
end

--- Hand the camera back to the player's character.
function Common.restoreCamera()
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Custom
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

--- A full-screen ScreenGui with one black Background frame, transparent to
--- start with.
function Common.overlay(name: string, displayOrder: number?): (ScreenGui, Frame)
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.DisplayOrder = displayOrder or 500
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local bg = Instance.new("Frame")
	bg.Name = "Background"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	bg.BackgroundTransparency = 1
	bg.BorderSizePixel = 0
	bg.Parent = gui
	return gui, bg
end

function Common.fade(bg: Frame, transparency: number, duration: number)
	TweenService:Create(bg, TweenInfo.new(duration, Enum.EasingStyle.Quad), {
		BackgroundTransparency = transparency,
	}):Play()
	task.wait(duration)
end

--- A centred line that starts invisible. The caller fades and destroys it.
function Common.text(
	parent: Instance,
	text: string,
	size: number,
	color: Color3,
	yScale: number,
	font: Font?
): TextLabel
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Size = UDim2.new(0.8, 0, 0, size * 2 + 12)
	label.Position = UDim2.fromScale(0.5, yScale)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextSize = size
	label.FontFace = font or UITheme.Font.Display
	label.TextColor3 = color
	label.TextTransparency = 1
	label.TextWrapped = true
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Parent = parent
	return label
end

--- Fade a line in, hold it for `duration` seconds in all, then fade it out
--- and remove it. Yields for `duration`.
function Common.showText(
	parent: Instance,
	text: string,
	size: number,
	color: Color3,
	yScale: number,
	duration: number,
	font: Font?
)
	local label = Common.text(parent, text, size, color, yScale, font)
	TweenService:Create(label, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { TextTransparency = 0 }):Play()
	task.wait(duration)
	TweenService:Create(label, TweenInfo.new(0.7, Enum.EasingStyle.Quad), { TextTransparency = 1 }):Play()
	task.delay(0.8, function()
		label:Destroy()
	end)
end

--- Seconds a recorded line runs, or a reading-time estimate for its caption
--- when there is no recording.
function Common.lineSeconds(sound: Sound?, caption: string): number
	if sound then
		local region = sound.PlaybackRegion
		local length = region.Max - region.Min
		if length > 0.2 and length < 60 then
			return length / math.max(0.1, sound.PlaybackSpeed)
		end
	end
	return math.clamp(1.2 + #caption * 0.055, 2.2, 8)
end

return Common
