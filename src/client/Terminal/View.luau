--!strict
--------------------------------------------------------------------------------
-- Terminal/View.luau
-- The commit terminal's panel: the line to type, the next line, a progress bar
-- and the TextBox that takes the keys. It sits at the top of the screen and
-- leaves the rest clear, so the typist can keep watching the room (and the
-- phone keyboard has the bottom half).
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local View = {}

local GREEN = Color3.fromRGB(90, 255, 140)
local PANEL = Color3.fromRGB(8, 13, 10)
local HEX_TYPED = "#5AFF8C"
local HEX_CURSOR = "#FFFFFF"
local HEX_REST = "#7C8088"

export type View = {
	gui: ScreenGui,
	box: TextBox,
	close: TextButton,
	setLine: (text: string, pos: number, nextText: string?) -> (),
	setProgress: (fraction: number) -> (),
	setHeader: (left: string, right: string) -> (),
	setHint: (text: string) -> (),
	setLocked: (locked: boolean) -> (),
	destroy: () -> (),
}

local ESCAPES: { [string]: string } = {
	["<"] = "&lt;",
	[">"] = "&gt;",
	["&"] = "&amp;",
	['"'] = "&quot;",
	["'"] = "&apos;",
}

local function escape(text: string): string
	return (string.gsub(text, "[<>&\"']", ESCAPES))
end

local function colored(text: string, hex: string): string
	if text == "" then
		return ""
	end
	return string.format('<font color="%s">%s</font>', hex, escape(text))
end

function View.create(playerGui: Instance, touch: boolean): View
	local gui = Instance.new("ScreenGui")
	gui.Name = "TerminalUI"
	gui.DisplayOrder = 80
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 84)
	panel.Size = UDim2.new(0.92, 0, 0, 150)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(560, 150)
	limit.Parent = panel
	UITheme.corner(panel, 6)
	local stroke = UITheme.outline(panel, 0.45, GREEN)
	UITheme.padding(panel, 14, 10)

	local left = UITheme.label(panel, {
		size = 12,
		font = UITheme.Font.MonoMedium,
		color = UITheme.Color.Dim,
		shadow = false,
	})
	left.Size = UDim2.new(0.5, 0, 0, 18)

	local right = UITheme.label(panel, {
		size = 12,
		font = UITheme.Font.Mono,
		color = UITheme.Color.Dim,
		alignX = Enum.TextXAlignment.Right,
		shadow = false,
	})
	right.AnchorPoint = Vector2.new(1, 0)
	right.Position = UDim2.new(1, -34, 0, 0)
	right.Size = UDim2.new(0.5, -34, 0, 18)
	right.TextTruncate = Enum.TextTruncate.AtEnd

	local close = UITheme.button(panel, "X", 22)
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, -2)
	close.Size = UDim2.fromOffset(26, 22)
	close.ZIndex = 5

	local line = UITheme.label(panel, {
		size = 22,
		font = UITheme.Font.MonoMedium,
		color = UITheme.Color.Text,
		shadow = false,
	})
	line.Name = "Line"
	line.RichText = true
	line.Position = UDim2.fromOffset(0, 28)
	line.Size = UDim2.new(1, 0, 0, 34)
	line.TextScaled = true
	local lineLimit = Instance.new("UITextSizeConstraint")
	lineLimit.MaxTextSize = 22
	lineLimit.MinTextSize = 9
	lineLimit.Parent = line

	local nextLine = UITheme.label(panel, {
		size = 14,
		font = UITheme.Font.Mono,
		color = UITheme.Color.Faint,
		shadow = false,
	})
	nextLine.Name = "Next"
	nextLine.Position = UDim2.fromOffset(0, 64)
	nextLine.Size = UDim2.new(1, 0, 0, 20)
	nextLine.TextTruncate = Enum.TextTruncate.AtEnd

	-- The box that owns the keyboard. Its own text is hidden: the rich-text
	-- line above shows what has been typed.
	local box = Instance.new("TextBox")
	box.Name = "Input"
	box.Position = UDim2.fromOffset(0, 28)
	box.Size = UDim2.new(1, 0, 0, 56)
	box.BackgroundTransparency = 1
	box.TextTransparency = 1
	box.Text = ""
	box.PlaceholderText = ""
	box.ClearTextOnFocus = false
	box.MultiLine = false
	box.TextEditable = true
	box.FontFace = UITheme.Font.Mono
	box.TextSize = 14
	box.ZIndex = 4
	box.Parent = panel

	local track = Instance.new("Frame")
	track.Name = "Progress"
	track.AnchorPoint = Vector2.new(0, 1)
	track.Position = UDim2.new(0, 0, 1, -22)
	track.Size = UDim2.new(1, 0, 0, 4)
	track.BackgroundColor3 = UITheme.Color.Line
	track.BackgroundTransparency = UITheme.Alpha.Track
	track.BorderSizePixel = 0
	track.Parent = panel
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = GREEN
	fill.BorderSizePixel = 0
	fill.Parent = track

	local hint = UITheme.label(panel, {
		size = 12,
		font = UITheme.Font.Mono,
		color = UITheme.Color.Faint,
		shadow = false,
	})
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0, 1)
	hint.Position = UDim2.fromScale(0, 1)
	hint.Size = UDim2.new(1, 0, 0, 16)

	local baseHint = ""
	local locked = false
	local self = {} :: View
	self.gui = gui
	self.box = box
	self.close = close

	function self.setLine(text: string, pos: number, nextText: string?)
		local typed = string.sub(text, 1, pos)
		local cursor = string.sub(text, pos + 1, pos + 1)
		local rest = string.sub(text, pos + 2)
		local cursorMarkup = ""
		if cursor ~= "" then
			-- A space under the cursor still has to be visible.
			cursorMarkup = "<u>" .. colored(if cursor == " " then "_" else cursor, HEX_CURSOR) .. "</u>"
		end
		line.Text = colored(typed, HEX_TYPED) .. cursorMarkup .. colored(rest, HEX_REST)
		nextLine.Text = nextText or ""
	end

	function self.setProgress(fraction: number)
		fill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
	end

	function self.setHeader(leftText: string, rightText: string)
		left.Text = leftText
		right.Text = rightText
	end

	function self.setHint(text: string)
		baseHint = text
		if not locked then
			hint.Text = text
		end
	end

	function self.setLocked(isLocked: boolean)
		locked = isLocked
		stroke.Color = if isLocked then UITheme.Color.Danger else GREEN
		fill.BackgroundColor3 = if isLocked then UITheme.Color.Danger else GREEN
		hint.Text = if isLocked then "Typo. Input locked." else baseHint
		hint.TextColor3 = if isLocked then UITheme.Color.Danger else UITheme.Color.Faint
	end

	function self.destroy()
		gui:Destroy()
	end

	-- On a phone the close button is the way out; with a keyboard it is a key.
	close.Visible = touch
	if not touch then
		right.Position = UDim2.fromScale(1, 0)
		right.Size = UDim2.new(0.5, 0, 0, 18)
	end
	return self
end

--- A short line of status text where the panel was (commit shipped, power lost).
function View.toast(playerGui: Instance, text: string, color: Color3?)
	local gui = Instance.new("ScreenGui")
	gui.Name = "TerminalToast"
	gui.DisplayOrder = 80
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = playerGui
	local label = UITheme.label(gui, {
		text = text,
		size = 18,
		font = UITheme.Font.MonoMedium,
		color = color or GREEN,
		alignX = Enum.TextXAlignment.Center,
	})
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 96)
	label.Size = UDim2.new(0.9, 0, 0, 26)
	task.delay(1.6, function()
		gui:Destroy()
	end)
end

return View
