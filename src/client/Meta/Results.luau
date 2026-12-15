--!strict
--------------------------------------------------------------------------------
-- Meta/Results.luau
-- The results screen after a night: which night it was, how it ended, the
-- credits breakdown line by line, the total, the new balance and a button
-- back to the lobby. MetaClient shows it once the ending has finished.
--
-- Laid out by scale with fixed row heights, so it fits a phone in landscape:
-- the breakdown scrolls when the screen is short, the button is always on
-- screen and 48 px tall.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local ProfileClient = require(script.Parent:WaitForChild("ProfileClient"))

local C = UITheme.Color
local F = UITheme.Font

local HEADER_H = 64
local FOOTER_H = 132
local LINE_H = 30
local BUTTON_H = 48

export type Payload = {
	outcome: string,
	level: number,
	nightName: string,
	hours: number,
	madeIt: boolean,
	lines: { { label: string, count: number?, amount: number } },
	total: number,
	balance: number,
	unlocked: number?,
}

export type Screen = { destroy: () -> () }

local Results = {}

local function outcomeText(payload: Payload): (string, Color3)
	if payload.level == MetaConfig.OVERTIME_LEVEL then
		return "Survived " .. ProfileClient.formatHours(payload.hours), C.Text
	elseif payload.outcome == "true" then
		return if payload.madeIt then "Nimbus shut down" else "Nimbus shut down without you", C.Good
	elseif payload.outcome == "won" then
		return if payload.madeIt then "App finished" else "The team finished without you",
			if payload.madeIt then C.Good else C.Warn
	end
	return "App not finished", C.Danger
end

local function row(parent: Instance, order: number, left: string, right: string, color: Color3, bold: boolean?): Frame
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, 0, 0, LINE_H)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local name = UITheme.label(
		frame,
		{ text = left, size = 18, font = if bold then F.Bold else F.Regular, color = color, shadow = false }
	)
	name.Size = UDim2.new(1, -110, 1, 0)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	local value = UITheme.label(frame, {
		text = right,
		size = 18,
		font = F.MonoMedium,
		color = color,
		alignX = Enum.TextXAlignment.Right,
		shadow = false,
	})
	value.AnchorPoint = Vector2.new(1, 0)
	value.Position = UDim2.fromScale(1, 0)
	value.Size = UDim2.new(0, 110, 1, 0)
	return frame
end

--- Build the screen under `playerGui`. `onBack` runs each time the button is
--- pressed (the button re-arms after a few seconds in case the trip fails).
function Results.show(playerGui: Instance, payload: Payload, onBack: () -> ()): Screen
	local gui = Instance.new("ScreenGui")
	gui.Name = "MetaResults"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 200
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- cutscenes and the lobby menu switch other ScreenGuis off; not this one
	gui:SetAttribute("CutsceneExempt", true)

	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = C.Surface
	shade.BackgroundTransparency = 0
	shade.BorderSizePixel = 0
	shade.Active = true -- swallow clicks meant for whatever is underneath
	shade.Parent = gui

	local column = Instance.new("Frame")
	column.AnchorPoint = Vector2.new(0.5, 0.5)
	column.Position = UDim2.fromScale(0.5, 0.5)
	column.Size = UDim2.fromScale(0.9, 0.92)
	column.BackgroundTransparency = 1
	column.Parent = shade
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(520, 620)
	limit.Parent = column

	-- Header: the night and how it ended
	local night = UITheme.label(column, {
		text = string.format("NIGHT %d  /  %s", payload.level, string.upper(payload.nightName)),
		size = 16,
		font = F.Bold,
		color = C.Dim,
		shadow = false,
	})
	night.Size = UDim2.new(1, 0, 0, 20)
	local outcome, outcomeColor = outcomeText(payload)
	local heading =
		UITheme.label(column, { text = outcome, size = 30, font = F.Bold, color = outcomeColor, shadow = false })
	heading.Position = UDim2.fromOffset(0, 22)
	heading.Size = UDim2.new(1, 0, 0, 36)
	heading.TextTruncate = Enum.TextTruncate.AtEnd

	-- Breakdown
	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(0, HEADER_H)
	list.Size = UDim2.new(1, 0, 1, -(HEADER_H + FOOTER_H))
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 3
	list.ScrollBarImageColor3 = C.Dim
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Parent = column
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local listPad = Instance.new("UIPadding")
	listPad.PaddingRight = UDim.new(0, 8)
	listPad.Parent = list

	for i, line in payload.lines do
		local label = line.label
		if line.count and line.count > 1 then
			label = string.format("%s  x%d", label, line.count)
		end
		row(list, i, label, "+" .. ProfileClient.formatNumber(line.amount), C.Text)
	end
	if #payload.lines == 0 then
		row(list, 1, "Nothing earned this night", "+0", C.Dim)
	end

	-- Footer: total, balance, what opened up, the way home
	local footer = Instance.new("Frame")
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, FOOTER_H)
	footer.BackgroundTransparency = 1
	footer.Parent = column

	local rule = Instance.new("Frame")
	rule.Size = UDim2.new(1, 0, 0, 1)
	rule.BackgroundColor3 = C.Line
	rule.BackgroundTransparency = 0.7
	rule.BorderSizePixel = 0
	rule.Parent = footer

	local total = row(footer, 1, "CREDITS EARNED", "+" .. ProfileClient.formatNumber(payload.total), C.Text, true)
	total.Position = UDim2.fromOffset(0, 6)
	local balance = row(footer, 2, "Balance", ProfileClient.formatNumber(payload.balance), C.Dim)
	balance.Position = UDim2.fromOffset(0, 6 + LINE_H - 4)

	local unlocked = payload.unlocked
	if unlocked then
		local opened = UITheme.label(footer, {
			text = string.format("Unlocked night %d: %s", unlocked, MetaConfig.night(unlocked).name),
			size = 16,
			font = F.Medium,
			color = C.Good,
			shadow = false,
		})
		opened.Position = UDim2.fromOffset(0, 6 + 2 * LINE_H - 6)
		opened.Size = UDim2.new(1, 0, 0, 20)
	end

	local back = Instance.new("TextButton")
	back.AnchorPoint = Vector2.new(0, 1)
	back.Position = UDim2.fromScale(0, 1)
	back.Size = UDim2.new(1, 0, 0, BUTTON_H)
	back.AutoButtonColor = false
	back.BackgroundColor3 = C.Text
	back.BorderSizePixel = 0
	back.Text = "BACK TO LOBBY"
	back.TextSize = 18
	back.FontFace = F.Bold
	back.TextColor3 = C.Surface
	UITheme.corner(back, 6)
	back.Parent = footer

	local armed = true
	back.Activated:Connect(function()
		if not armed then
			return
		end
		armed = false
		back.Text = "HEADING BACK"
		back.BackgroundTransparency = 0.5
		onBack()
		task.delay(4, function()
			if gui.Parent then
				armed = true
				back.Text = "BACK TO LOBBY"
				back.BackgroundTransparency = 0
			end
		end)
	end)

	gui.Parent = playerGui

	return {
		destroy = function()
			gui:Destroy()
		end,
	}
end

return Results
