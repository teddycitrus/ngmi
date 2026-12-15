--!strict
--------------------------------------------------------------------------------
-- PowerStatusHUD.client.luau
-- DevOps stack: a small panel listing each floor's power and how many of its
-- terminals are free or in use. Reads only replicated state: workspace
-- FloorPower<n> (PowerManager) and TerminalsTotal<n> / TerminalsBusy<n>
-- (TerminalManager, present only during the night).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local FLOORS = { 2, 1, 0 } -- top floor first, like the building
local ROW_HEIGHT = 18
local WIDTH = 190

local gui = Instance.new("ScreenGui")
gui.Name = "PowerStatusHUD"
gui.DisplayOrder = 5
gui.ResetOnSpawn = false
gui.Enabled = false
gui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, UITheme.Margin, 0.5, 0)
panel.Size = UDim2.fromOffset(WIDTH, #FLOORS * ROW_HEIGHT + 12)
panel.BackgroundColor3 = UITheme.Color.Surface
panel.BackgroundTransparency = UITheme.Alpha.Surface
panel.BorderSizePixel = 0
panel.Parent = gui
UITheme.corner(panel, 4)
UITheme.outline(panel)
UITheme.padding(panel, 8, 6)

type Row = { power: TextLabel, terminals: TextLabel }
local rows: { [number]: Row } = {}

for i, floor in FLOORS do
	local y = (i - 1) * ROW_HEIGHT
	local name = UITheme.label(panel, {
		text = "F" .. (floor + 1),
		size = 12,
		font = UITheme.Font.MonoMedium,
		color = UITheme.Color.Dim,
		shadow = false,
	})
	name.Position = UDim2.fromOffset(0, y)
	name.Size = UDim2.fromOffset(24, ROW_HEIGHT)

	local power = UITheme.label(panel, { size = 12, font = UITheme.Font.MonoMedium, shadow = false })
	power.Position = UDim2.fromOffset(28, y)
	power.Size = UDim2.fromOffset(30, ROW_HEIGHT)

	local terminals = UITheme.label(panel, {
		size = 12,
		font = UITheme.Font.Mono,
		color = UITheme.Color.Text,
		alignX = Enum.TextXAlignment.Right,
		shadow = false,
	})
	terminals.Position = UDim2.fromOffset(60, y)
	terminals.Size = UDim2.new(1, -60, 0, ROW_HEIGHT)

	rows[floor] = { power = power, terminals = terminals }
end

local function refresh()
	local night = false
	for _, floor in FLOORS do
		local total = workspace:GetAttribute("TerminalsTotal" .. floor)
		local busy = workspace:GetAttribute("TerminalsBusy" .. floor)
		local on = workspace:GetAttribute("FloorPower" .. floor) ~= false
		local row = rows[floor]
		row.power.Text = if on then "ON" else "OFF"
		row.power.TextColor3 = if on then UITheme.Color.Good else UITheme.Color.Danger
		if typeof(total) == "number" then
			night = true
			local used = if typeof(busy) == "number" then busy else 0
			row.terminals.Text = if on
				then string.format("%d free, %d in use", math.max(0, total - used), used)
				else string.format("%d offline", total)
			row.terminals.TextColor3 = if on then UITheme.Color.Text else UITheme.Color.Faint
		else
			row.terminals.Text = ""
		end
	end
	gui.Enabled = night
		and player:GetAttribute("Stack") == "devops"
		and player:GetAttribute("Downed") ~= true
		and player:GetAttribute("Turned") ~= true
end

for _, floor in FLOORS do
	for _, name in { "FloorPower", "TerminalsTotal", "TerminalsBusy" } do
		workspace:GetAttributeChangedSignal(name .. floor):Connect(refresh)
	end
end
for _, name in { "Stack", "Downed", "Turned" } do
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
refresh()
