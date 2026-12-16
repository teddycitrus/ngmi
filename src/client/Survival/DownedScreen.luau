--!strict
--------------------------------------------------------------------------------
-- Survival/DownedScreen.luau
-- What a downed player sees: the bleed-out countdown (from the BleedOutAt
-- player attribute, in workspace:GetServerTimeNow() time), one status line
-- (who is reviving, whether help can come, the solo undo), Nimbus's whispered
-- captions, and the UNDO button on touch. Also the short notice when the
-- player turns. Text sits on the scene in the HUD style (Shared.UITheme).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local BLEED_SECONDS: number = NightConfig.Survival.bleedOutSeconds
local BAR_WIDTH = 240
local FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local WHISPER_SECONDS = 4.5

local DownedScreen = {}

--- Set by SurvivalClient: called when the touch UNDO button is pressed.
DownedScreen.onUndo = nil :: (() -> ())?

local gui = Instance.new("ScreenGui")
gui.Name = "DownedScreen"
gui.DisplayOrder = 30
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = playerGui

local tint = Instance.new("Frame")
tint.Name = "Tint"
tint.Size = UDim2.fromScale(1, 1)
tint.BackgroundColor3 = Color3.fromRGB(70, 6, 6)
tint.BackgroundTransparency = 1
tint.BorderSizePixel = 0
tint.Active = false
tint.Parent = gui

local function centered(name: string, y: number, height: number, props: UITheme.LabelProps): TextLabel
	props.alignX = Enum.TextXAlignment.Center
	local label = UITheme.label(gui, props)
	label.Name = name
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, y, 0)
	label.Size = UDim2.new(0.9, 0, 0, height)
	label.Visible = false
	return label
end

local title = centered("Title", 0.3, 26, { size = 24, font = UITheme.Font.Display, color = UITheme.Color.Danger })
local timer = centered("Timer", 0.3, 54, { size = 46, font = UITheme.Font.MonoMedium })
timer.Position = UDim2.new(0.5, 0, 0.3, 30)
local status = centered("Status", 0.3, 22, { size = 16, color = UITheme.Color.Dim })
local STATUS_POS = UDim2.new(0.5, 0, 0.3, 104)
status.Position = STATUS_POS
local whisper = centered("Whisper", 0.72, 24, { size = 19, font = UITheme.Font.Display })
whisper.TextTransparency = 1
-- What downed you and its one rule, so the next encounter can be survived.
local lesson = centered("Lesson", 0.3, 22, { size = 16, color = UITheme.Color.Text })
lesson.Position = UDim2.new(0.5, 0, 0.3, 210)
local LESSONS: { [string]: string } = {
	crunch = "The Crunch is blind but hears everything. Walk, don't run.",
	merge = "Merge Conflicts come in twos. While you watch one, the other sneaks up behind you.",
	loop = "When the hallway lights flicker, the Loop is coming. Get into a room.",
	bloom = "Running and flashlights wake the sleepers. Walk past them with your light off.",
	turned = "That was a teammate. Players who turn hunt everyone else.",
}

local track = Instance.new("Frame")
track.Name = "Track"
track.AnchorPoint = Vector2.new(0.5, 0)
track.Position = UDim2.new(0.5, 0, 0.3, 92)
track.Size = UDim2.fromOffset(BAR_WIDTH, 2)
track.BackgroundColor3 = UITheme.Color.Line
track.BackgroundTransparency = UITheme.Alpha.Track
track.BorderSizePixel = 0
track.Visible = false
track.Parent = gui

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Size = UDim2.fromScale(1, 1)
fill.BackgroundColor3 = UITheme.Color.Danger
fill.BorderSizePixel = 0
fill.Parent = track

local undoButton = UITheme.button(gui, "UNDO", 52)
undoButton.Name = "Undo"
undoButton.AnchorPoint = Vector2.new(0.5, 0)
undoButton.Position = UDim2.new(0.5, 0, 0.3, 140)
undoButton.Size = UDim2.fromOffset(150, 52)
undoButton.TextSize = 16
undoButton.FontFace = UITheme.Font.Bold
undoButton.BackgroundTransparency = 0.8
undoButton:SetAttribute("BaseTransparency", 0.8)
undoButton.Visible = false
undoButton.Activated:Connect(function()
	local callback = DownedScreen.onUndo
	if callback then
		callback()
	end
end)

local isDown = false
local reviverName: string? = nil
local loop: RBXScriptConnection? = nil
local whisperToken = 0
local noticeToken = 0

local function helpCanCome(): boolean
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("Downed") ~= true and other:GetAttribute("Turned") ~= true then
			return true
		end
	end
	return false
end

local function refresh()
	local at = player:GetAttribute("BleedOutAt")
	local left = if type(at) == "number" then math.max(0, at - workspace:GetServerTimeNow()) else 0
	local whole = math.ceil(left)
	timer.Text = string.format("%d:%02d", whole // 60, whole % 60)
	fill.Size = UDim2.fromScale(math.clamp(left / BLEED_SECONDS, 0, 1), 1)

	local undo = player:GetAttribute("UndoLeft")
	local canUndo = type(undo) == "number" and undo > 0
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	undoButton.Visible = canUndo and touch

	if reviverName then
		status.Text = reviverName .. " is reviving you"
	elseif canUndo then
		status.Text = if touch then "Undo once to get back up" else "Press Z to undo"
	elseif helpCanCome() then
		status.Text = "Hold on, help is coming"
	else
		status.Text = "Bleeding out"
	end
end

--- Show or hide the downed screen.
function DownedScreen.setDowned(on: boolean)
	if on == isDown then
		return
	end
	isDown = on
	reviverName = nil
	noticeToken += 1
	title.Text = "DOWNED"
	title.TextColor3 = UITheme.Color.Danger
	title.Visible = on
	timer.Visible = on
	status.Position = STATUS_POS
	status.Visible = on
	track.Visible = on
	undoButton.Visible = false
	local hitBy = player:GetAttribute("HitBy")
	local rule = if on and typeof(hitBy) == "string" then LESSONS[hitBy] else nil
	lesson.Text = rule or ""
	lesson.Visible = rule ~= nil
	TweenService:Create(tint, FADE, { BackgroundTransparency = if on then 0.72 else 1 }):Play()
	if loop then
		loop:Disconnect()
		loop = nil
	end
	if on then
		refresh()
		loop = RunService.RenderStepped:Connect(refresh)
	end
end

--- Name of the teammate holding the revive, or nil when nobody is.
function DownedScreen.setReviver(name: string?)
	reviverName = name
end

--- A whispered caption near the bottom of the screen; fades by itself.
function DownedScreen.whisper(text: string)
	whisperToken += 1
	local token = whisperToken
	whisper.Text = text
	whisper.Visible = true
	TweenService:Create(whisper, FADE, { TextTransparency = 0.1 }):Play()
	task.delay(WHISPER_SECONDS, function()
		if token ~= whisperToken then
			return
		end
		local out = TweenService:Create(whisper, FADE, { TextTransparency = 1 })
		out:Play()
		out.Completed:Wait()
		if token == whisperToken then
			whisper.Visible = false
		end
	end)
end

--- A short notice in the title spot (used when the player turns).
function DownedScreen.notice(heading: string, line: string, seconds: number)
	if isDown then
		return
	end
	noticeToken += 1
	local token = noticeToken
	title.Text = heading
	title.TextColor3 = UITheme.Color.Text
	title.Visible = true
	status.Text = line
	status.Position = UDim2.new(0.5, 0, 0.3, 32)
	status.Visible = line ~= ""
	task.delay(seconds, function()
		if token == noticeToken and not isDown then
			status.Position = STATUS_POS
			title.Visible = false
			status.Visible = false
		end
	end)
end

return DownedScreen
