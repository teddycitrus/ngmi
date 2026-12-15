--!strict
--------------------------------------------------------------------------------
-- Lobby/PanelKit.luau
-- Shared pieces of the lobby's Meta panels (Lobby/MetaBar and the panels it
-- hosts). Unlike the rest of the menu these are not on the scaled 1600x900
-- stage: sizes are real pixels inside scale-sized containers, so a row stays
-- at least 44 px tall on a phone and long lists scroll.
--------------------------------------------------------------------------------

local Parts = require(script.Parent:WaitForChild("Parts"))

local PanelKit = {}

PanelKit.TOUCH = 44 -- smallest height of anything tappable
PanelKit.ROW_GAP = 4

export type Panel = {
	frame: Frame,
	refresh: (state: any?) -> (),
}

--- Context every panel gets from the bar.
export type Context = {
	send: (action: string, payload: { [string]: any }?) -> (),
	toast: (text: string, tone: string?) -> (),
}

--- A vertical scrolling list that fills `parent` (minus `bottom` px).
function PanelKit.scroll(parent: Instance, bottom: number?): ScrollingFrame
	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, 0, 1, -(bottom or 0))
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.ScrollBarImageColor3 = Parts.MUTED
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, PanelKit.ROW_GAP)
	layout.Parent = list
	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = list
	return list
end

--- A faint filled row. Height 0 makes it grow with its content.
function PanelKit.row(parent: Instance, order: number, height: number): Frame
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, 0, 0, height)
	if height == 0 then
		frame.AutomaticSize = Enum.AutomaticSize.Y
	end
	frame.BackgroundColor3 = Parts.INK
	frame.BackgroundTransparency = 0.96
	frame.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame
	frame.Parent = parent
	return frame
end

--- A small caps heading between groups of rows.
function PanelKit.heading(parent: Instance, order: number, text: string): TextLabel
	local label = Parts.text(parent, string.upper(text), 14, Parts.BOLD, Parts.MUTED)
	label.LayoutOrder = order
	label.Size = UDim2.new(1, 0, 0, 26)
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	return label
end

--- One line of text at a pixel position inside a row.
function PanelKit.line(
	parent: Instance,
	text: string,
	size: number,
	x: number,
	y: number,
	rightInset: number,
	color: Color3?,
	font: Font?
): TextLabel
	local label = Parts.text(parent, text, size, font or Parts.LABEL, color or Parts.INK)
	label.Position = UDim2.fromOffset(x, y)
	label.Size = UDim2.new(1, -(x + rightInset), 0, size + 4)
	label.TextTruncate = Enum.TextTruncate.AtEnd
	return label
end

--- A button pinned to the right edge of a row, vertically centred.
function PanelKit.sideButton(row: Instance, text: string, width: number, onClick: () -> ()): Parts.Button
	local button = Parts.button(row, text, PanelKit.TOUCH, false, onClick)
	button.button.AnchorPoint = Vector2.new(1, 0.5)
	button.button.Position = UDim2.new(1, -8, 0.5, 0)
	button.button.Size = UDim2.fromOffset(width, PanelKit.TOUCH)
	button.button.TextSize = 15
	return button
end

return PanelKit
